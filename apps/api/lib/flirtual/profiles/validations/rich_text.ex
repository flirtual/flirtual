defmodule Flirtual.Profiles.Validations.RichText do
  @moduledoc """
  An HTML attribute parses, and its content is between `min` and `max` characters long, counted
  as the editor counts it: visible text in codepoints plus one for each rendered line, after
  blank lines collapse (`contentLength()` and `collapseBlankLines()` in the frontend's
  `html.ts`).
  """
  use Ash.Resource.Validation

  alias Flirtual.Errors.InvalidInput

  @impl true
  def init(options), do: {:ok, Keyword.put_new(options, :min, 0)}

  @impl true
  def validate(changeset, options, _context) do
    field = options[:field]

    with true <- Ash.Changeset.changing_attribute?(changeset, field),
         value when is_binary(value) <- Ash.Changeset.get_attribute(changeset, field) do
      case Floki.parse_fragment(value) do
        {:error, _} ->
          refuse(field, "#{field}_invalid")

        {:ok, _} ->
          length = content_length(value)

          cond do
            length < options[:min] ->
              refuse(field, "#{field}_too_short")

            options[:max] && length > options[:max] ->
              refuse(field, "#{field}_too_long")

            true ->
              :ok
          end
      end
    else
      _ -> :ok
    end
  end

  defp refuse(field, code), do: {:error, InvalidInput.exception(field: field, code: code)}

  @impl true
  def describe(options),
    do: [message: "#{options[:field]} must be HTML of %{min} to %{max} characters", vars: options]

  defp content_length(value) do
    case value |> collapse_blank_lines() |> Floki.parse_fragment() do
      {:ok, fragment} ->
        text_length =
          fragment
          |> Floki.filter_out("br, hr")
          |> Floki.text()
          |> String.codepoints()
          |> length()

        line_count =
          fragment
          |> Floki.find("p, h1, h2, h3, h4, h5, h6, blockquote, li, pre")
          |> length()

        text_length + line_count

      {:error, _} ->
        0
    end
  end

  defp collapse_blank_lines(value) do
    empty = ~S"(?:<p>(?:<br\s?/?>)+</p>)"

    value
    |> then(&Regex.replace(~r/^#{empty}+/, &1, ""))
    |> then(&Regex.replace(~r/#{empty}+$/, &1, ""))
    |> then(&Regex.replace(~r/(#{empty}{2})#{empty}+/, &1, "\\1"))
  end
end
