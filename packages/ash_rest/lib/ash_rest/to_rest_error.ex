defprotocol AshRest.ToRestError do
  @moduledoc """
  How an error is shown to a REST client.

  Only errors that implement this protocol reach the client as themselves. Any other error is
  answered with a generic code and an id, and logged under that id. An exception's message,
  which may hold a query, a value or a stack, is never sent.

  Derive it for an error whose status and code don't vary, before `use Splode.Error` (or
  `defstruct`):

      defmodule MyApp.Errors.SlotTaken do
        @derive {AshRest.ToRestError, status: 409, code: "slot_taken", fields: [:starts_at]}
        use Splode.Error, class: :invalid

        def message(_), do: "The slot is taken"
      end

  Implement it for one that answers differently by its contents:

      defimpl AshRest.ToRestError, for: MyApp.Errors.Refused do
        def to_rest_error(error) do
          %AshRest.Error{status: 409, code: to_string(error.reason)}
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
        def to_rest_error(_error) do
          %AshRest.Error{
            status: unquote(status),
            code: unquote(code),
            fields: unquote(fields)
          }
        end
      end
    end
  end
end
