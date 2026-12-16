defmodule Flirtual.Chat.Render do
  @moduledoc """
  Messages as the channel sends them. Text is masked for the people in a conversation and sent
  as stored to an observing admin; `links` are the UTF-16 positions of the links clients may
  link, the only ones they do.
  """
  alias Flirtual.Chat.{Links, Message}

  def message(message, options \\ [])

  def message(%Message{deleted_at: deleted_at} = message, _) when not is_nil(deleted_at),
    do: %{id: message.id, seq: message.seq, version: message.version, deleted: true}

  def message(%Message{} = message, options) do
    {text, links} = Links.render(message.text, options)

    %{
      id: message.id,
      seq: message.seq,
      version: message.version,
      system: message.system,
      kind: message.kind,
      sender_id: message.sender_id,
      client_id: message.client_id,
      text: text,
      links: links,
      reply_to: reply(message.reply_to, options),
      gif:
        if(message.gif_width && message.gif_height,
          do: %{width: message.gif_width, height: message.gif_height}
        ),
      reactions: reactions(message.reactions),
      edited_at: message.edited_at,
      created_at: message.created_at
    }
  end

  defp reply(%Message{deleted_at: nil} = message, options) do
    {text, links} = Links.render(message.text, options)
    %{id: message.id, seq: message.seq, sender_id: message.sender_id, text: text, links: links}
  end

  defp reply(_, _), do: nil

  defp reactions(reactions) when is_list(reactions) do
    reactions
    |> Enum.reduce([], fn reaction, groups ->
      case List.keyfind(groups, reaction.emoji, 0) do
        nil ->
          groups ++ [{reaction.emoji, [reaction.user_id]}]

        {emoji, user_ids} ->
          List.keyreplace(groups, emoji, 0, {emoji, user_ids ++ [reaction.user_id]})
      end
    end)
    |> Enum.map(fn {emoji, user_ids} -> %{emoji: emoji, user_ids: user_ids} end)
  end

  defp reactions(_), do: []
end
