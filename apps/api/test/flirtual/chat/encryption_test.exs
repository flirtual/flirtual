defmodule Flirtual.Chat.EncryptionTest do
  use Flirtual.ChatCase, async: false

  import Ecto.Query

  alias Flirtual.{Chat, Connections, Repo}
  alias Flirtual.Chat.Message
  alias Flirtual.Connections.Connection

  @rotated "local_rotated_LdF8vdH5p789fUGnKOPrIdAHK2nS2hJ8UpO8q9"

  setup do
    original = Application.fetch_env!(:flirtual, Flirtual.Vault)[:keys]
    on_exit(fn -> put_keys(original) end)
    %{keys: original}
  end

  defp put_keys(keys), do: Application.put_env(:flirtual, Flirtual.Vault, keys: keys)

  defp raw(id) do
    Repo.one!(
      from(message in "messages",
        where: message.id == type(^Flirtual.LegacyShortUUID.decode!(id), Ecto.UUID),
        select: message.encrypted_text
      )
    )
  end

  defp history, do: Chat.list_messages!(@conversation, %{}, authorize?: false).messages

  test "a message's text is stored encrypted: else it's readable in a dump", %{sender: sender} do
    {:ok, message} = send_message(sender, @conversation, %{text: "a secret"})

    encrypted = raw(message.id)
    refute encrypted =~ "a secret"
    assert [%Message{text: "a secret"}] = history()
  end

  test "an edit and a tombstone are stored encrypted too", %{sender: sender} do
    {:ok, message} = send_message(sender, @conversation, %{text: "first"})
    {:ok, _} = Chat.edit_message(@conversation, message.id, "second", actor: sender)

    encrypted = raw(message.id)
    refute encrypted =~ "second"
    assert [%Message{text: "second"}] = history()

    {:ok, _} = Chat.delete_message(@conversation, message.id, actor: sender)
    deleted = raw(message.id)
    assert deleted != encrypted
  end

  defp uuid(id), do: Flirtual.LegacyShortUUID.decode!(id)

  defp link(user, token) do
    {:ok, :linked} =
      Connections.link_connection(
        :discord,
        %{uid: "encryption", display_name: "encryption", access_token: token},
        actor: user
      )

    Connection
    |> Ash.Query.for_read(:by_account, %{type: :discord, uid: "encryption"})
    |> Ash.Query.load([:access_token])
    |> Ash.read_one!(authorize?: false)
  end

  test "text from before and after a key rotation reads together until the old key is dropped",
       %{sender: sender, keys: keys} do
    {:ok, _} = send_message(sender, @conversation, %{text: "before rotation"})

    put_keys(keys ++ [@rotated])
    {:ok, _} = send_message(sender, @conversation, %{text: "while deploying"})

    put_keys([@rotated | keys])
    {:ok, _} = send_message(sender, @conversation, %{text: "after rotation"})

    assert ["before rotation", "while deploying", "after rotation"] =
             Enum.map(history(), & &1.text)

    put_keys([@rotated])
    assert_raise Ash.Error.Unknown, &history/0
  end

  test "a token copied into a message doesn't decrypt: else a database write reads it back",
       %{sender: sender} do
    {:ok, message} = send_message(sender, @conversation, %{text: "placeholder"})
    token = "a token" |> :erlang.term_to_binary() |> Flirtual.Vault.Connections.encrypt!()

    from(row in "messages",
      where: row.id == type(^Flirtual.LegacyShortUUID.decode!(message.id), Ecto.UUID)
    )
    |> Repo.update_all(set: [encrypted_text: Base.encode64(token)])

    assert_raise Ash.Error.Unknown, &history/0
  end

  test "a message copied into a token doesn't decrypt: else a database write reads it back",
       %{sender: sender} do
    {:ok, message} = send_message(sender, @conversation, %{text: "a message"})
    connection = link(sender, "placeholder")
    encrypted = raw(message.id)

    from(row in "connections", where: row.id == type(^uuid(connection.id), Ecto.UUID))
    |> Repo.update_all(set: [encrypted_access_token: encrypted])

    assert_raise Ash.Error.Unknown, fn ->
      Ash.load!(connection, [:access_token], reuse_values?: false, authorize?: false)
    end
  end
end
