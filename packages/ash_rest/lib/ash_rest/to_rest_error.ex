defprotocol AshRest.ToRestError do
  @moduledoc """
  How an error is shown to a REST client.

  Only errors that implement this protocol reach the client in their own words. Any other
  error is answered with a generic message and an id, and logged under that id, so an
  exception's message, which may hold a query, a value or a stack, is never sent by accident.

  Derive it for an error whose status and code don't vary, before `use Splode.Error` (or
  `defstruct`). The message is the error's own, without the bread crumbs Splode puts in front
  of it, which name the resources and actions it passed through:

      defmodule MyApp.Errors.SlotTaken do
        @derive {AshRest.ToRestError, status: 409, code: "slot_taken", fields: [:starts_at]}
        use Splode.Error, class: :invalid

        def message(_), do: "That slot is taken"
      end

  Implement it for one that answers differently by its contents, taking the message from
  `AshRest.Error.message/1`:

      defimpl AshRest.ToRestError, for: MyApp.Errors.Refused do
        def to_rest_error(error) do
          %AshRest.Error{status: 409, code: to_string(error.reason), message: AshRest.Error.message(error)}
        end
      end
  """

  @doc "The error, or errors, to send for this one."
  @spec to_rest_error(t()) :: AshRest.Error.t() | [AshRest.Error.t()]
  def to_rest_error(error)

  @doc false
  defmacro __deriving__(module, options) do
    status = Keyword.fetch!(options, :status)
    code = Keyword.fetch!(options, :code)
    fields = Keyword.get(options, :fields, [])

    unless is_integer(status) and is_binary(code) and is_list(fields) do
      raise ArgumentError,
            "deriving AshRest.ToRestError takes status: an integer, code: a string and " <>
              "fields: a list, got: #{inspect(options)}"
    end

    quote do
      defimpl AshRest.ToRestError, for: unquote(module) do
        def to_rest_error(error) do
          %AshRest.Error{
            status: unquote(status),
            code: unquote(code),
            message: AshRest.Error.message(error),
            fields: unquote(fields)
          }
        end
      end
    end
  end
end
