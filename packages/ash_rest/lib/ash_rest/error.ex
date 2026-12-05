defmodule AshRest.Error do
  @moduledoc """
  Errors as REST answers them: a status and `{"errors": [...]}`, each error a `code` (the
  error's name, snake_cased), a `message`, and the `fields` it concerns, if any.

  Invalid input is 400, a forbidden action 403, a missing or unreadable record 404. Anything
  else is a 500 whose detail is logged and never sent.
  """

  require Logger

  @type t :: %{code: String.t(), message: String.t(), fields: [String.t()]}

  @doc "The status and body for an error a route ran into."
  @spec response(term()) :: {Plug.Conn.status(), %{errors: [t()]}}
  def response({:invalid_include, path}) do
    {400, body("invalid_include", "#{path} can't be included", ["include"])}
  end

  def response({:invalid_page, message}),
    do: {400, body("invalid_page", message, ["limit", "offset"])}

  def response(:not_found), do: {404, body("not_found", "Not found", [])}

  def response(error) do
    case Ash.Error.to_error_class(error) do
      %Ash.Error.Invalid{errors: errors} ->
        {400, %{errors: Enum.map(errors, &describe/1)}}

      %Ash.Error.Forbidden{} ->
        {403, body("forbidden", "Forbidden", [])}

      other ->
        Logger.error("AshRest route failed: " <> Exception.message(other))
        {500, body("internal_error", "Internal server error", [])}
    end
  end

  defp describe(error) do
    %{
      code: error.__struct__ |> Module.split() |> List.last() |> Macro.underscore(),
      message: Exception.message(error),
      fields: error |> fields() |> Enum.map(&to_string/1)
    }
  end

  defp fields(%{fields: fields}) when is_list(fields), do: fields
  defp fields(%{field: field}) when not is_nil(field), do: [field]
  defp fields(_), do: []

  defp body(code, message, fields),
    do: %{errors: [%{code: code, message: message, fields: fields}]}
end
