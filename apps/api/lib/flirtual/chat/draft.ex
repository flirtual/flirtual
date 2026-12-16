defmodule Flirtual.Chat.Draft do
  @moduledoc "A message as sent, parsed once into what is stored, or the reason it can't be."
  alias Flirtual.Chat.Writer

  @max_text_length 10_000
  @max_gif_size 10_000
  @gif_preview ~r/\Ahttps:\/\/static\d*\.klipy\.com\/\S+\.gif\z/

  defstruct [:text, :client_id, :gif_width, :gif_height, :gif_preview]

  @doc "Parses a message's `text`, `client_id` and `gif`."
  def parse(arguments) do
    with {:ok, text} <- text(arguments[:text]),
         {:ok, client_id} <- client_id(arguments[:client_id]) do
      {width, height} = gif_size(arguments[:gif])

      {:ok,
       %__MODULE__{
         text: text,
         client_id: client_id,
         gif_width: width,
         gif_height: height,
         gif_preview: gif_preview(arguments[:gif])
       }}
    end
  end

  @doc "Normalizes a message's text: line endings, surrounding space, its length."
  def text(text) when is_binary(text) do
    text = text |> String.replace("\r\n", "\n") |> String.trim()

    cond do
      not String.valid?(text) -> Writer.error(:invalid_message)
      text == "" -> Writer.error(:empty_message)
      String.length(text) > @max_text_length -> Writer.error(:message_too_long)
      true -> {:ok, text}
    end
  end

  def text(_), do: Writer.error(:empty_message)

  defp client_id(nil), do: {:ok, nil}

  defp client_id(client_id) do
    case Ecto.UUID.cast(client_id) do
      {:ok, client_id} -> {:ok, client_id}
      :error -> Writer.error(:invalid_client_id)
    end
  end

  defp gif_size(%{"width" => width, "height" => height})
       when is_integer(width) and is_integer(height) and width > 0 and height > 0 and
              width <= @max_gif_size and height <= @max_gif_size,
       do: {width, height}

  defp gif_size(_), do: {nil, nil}

  # The small GIF Klipy gives for iOS notifications, which can't show the WebP the message holds.
  # It only rides in the push job.
  defp gif_preview(%{"preview" => preview})
       when is_binary(preview) and byte_size(preview) <= 500 do
    if String.match?(preview, @gif_preview), do: preview
  end

  defp gif_preview(_), do: nil
end
