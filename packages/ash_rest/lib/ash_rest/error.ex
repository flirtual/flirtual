defmodule AshRest.Error do
  @moduledoc """
  An error as a REST client sees it, and the answer a route sends for the errors it ran into:
  `{"errors": [...]}`, each with a `code`, a `message` and the `fields` it concerns.

  Errors are shown through `AshRest.ToRestError`. Ash's class errors (`Ash.Error.Invalid` and
  the rest) are unwrapped into the errors they hold. An error without an implementation is
  answered with a generic message carrying an id, and logged under that id. The status is the
  highest of the errors' statuses.
  """

  require Logger

  @enforce_keys [:status, :code, :message]
  defstruct [:status, :code, :message, :id, fields: []]

  @type t :: %__MODULE__{
          status: Plug.Conn.status(),
          code: String.t(),
          message: String.t(),
          id: String.t() | nil,
          fields: [atom() | String.t()]
        }

  @doc "Refused for want of an actor: someone has to sign in first."
  @spec unauthenticated() :: t()
  def unauthenticated,
    do: %__MODULE__{status: 401, code: "unauthenticated", message: "Sign in first"}

  @doc "No record the actor may read is there."
  @spec not_found() :: t()
  def not_found, do: %__MODULE__{status: 404, code: "not_found", message: "Not found"}

  @doc """
  An exception's message as a client may read it: without the bread crumbs Splode puts in
  front of it, which name the resources and actions the error passed through.
  """
  @spec message(Exception.t()) :: String.t()
  def message(%{bread_crumbs: [_ | _]} = error), do: message(%{error | bread_crumbs: []})
  def message(error), do: Exception.message(error)

  @doc "The status and body for an error, or errors, a route ran into."
  @spec response(term()) :: {Plug.Conn.status(), %{errors: [map()]}}
  def response(error) do
    errors = to_rest_errors(error)
    status = errors |> Enum.map(& &1.status) |> Enum.max()
    {status, %{errors: Enum.map(errors, &body/1)}}
  end

  @doc "The errors to send for an error, unwrapping Ash's class errors."
  @spec to_rest_errors(term()) :: [t()]
  def to_rest_errors(errors) when is_list(errors), do: Enum.flat_map(errors, &to_rest_errors/1)

  def to_rest_errors(%class{errors: [_ | _] = errors})
      when class in [
             Ash.Error.Forbidden,
             Ash.Error.Framework,
             Ash.Error.Invalid,
             Ash.Error.Unknown
           ],
      do: to_rest_errors(errors)

  def to_rest_errors(%Reactor.Error.Invalid.RunStepError{error: error}),
    do: error |> Ash.Error.to_error_class() |> to_rest_errors()

  def to_rest_errors(%__MODULE__{} = error), do: [error]

  def to_rest_errors(error) do
    if AshRest.ToRestError.impl_for(error) do
      error |> AshRest.ToRestError.to_rest_error() |> List.wrap()
    else
      [unexposed(error)]
    end
  end

  @doc """
  Fills `%{key}` placeholders in an error's message template from its `vars`, as Splode does
  when it renders a message. Splode documents `vars` as safe to show.
  """
  @spec interpolate(String.t(), keyword() | map()) :: String.t()
  def interpolate(message, vars) do
    Enum.reduce(vars || [], message, fn {key, value}, message ->
      String.replace(message, "%{#{key}}", inspect(value))
    end)
  end

  defp unexposed(error) do
    id = Ash.UUID.generate()
    class = error |> Ash.Error.to_error_class() |> Map.get(:class)

    Logger.error(
      "AshRest error #{id} has no AshRest.ToRestError implementation:\n\n" <>
        Exception.format(:error, error, stacktrace(error))
    )

    case class do
      :forbidden ->
        %__MODULE__{status: 403, code: "forbidden", message: "Forbidden", id: id}

      :invalid ->
        %__MODULE__{
          status: 400,
          code: "invalid",
          message: "Invalid request (error #{id})",
          id: id
        }

      _ ->
        %__MODULE__{
          status: 500,
          code: "internal_error",
          message: "Something went wrong (error #{id})",
          id: id
        }
    end
  end

  defp stacktrace(%{stacktrace: %{stacktrace: stacktrace}}) when is_list(stacktrace),
    do: stacktrace

  defp stacktrace(_), do: []

  defp body(%__MODULE__{} = error) do
    %{code: error.code, message: error.message, fields: Enum.map(error.fields, &to_string/1)}
    |> then(&if error.id, do: Map.put(&1, :id, error.id), else: &1)
  end
end
