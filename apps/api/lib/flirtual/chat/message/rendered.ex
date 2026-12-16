defmodule Flirtual.Chat.Message.Rendered do
  @moduledoc "A message's text as `Flirtual.Chat.Links` renders it: masked, with its links."
  use Ash.Resource.Calculation

  alias Flirtual.Chat.Links

  @impl true
  def load(_, _, _), do: [:text, :deleted_at]

  @impl true
  def calculate(messages, options, _context) do
    Enum.map(messages, fn
      %{deleted_at: nil, text: text} ->
        {masked, links} = Links.render(text)
        if options[:part] == :text, do: masked, else: links

      _ ->
        nil
    end)
  end
end
