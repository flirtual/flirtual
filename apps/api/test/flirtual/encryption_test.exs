defmodule Flirtual.EncryptionTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Ecto.Query
  import ExUnit.CaptureLog

  alias Flirtual.{Chat, Connection, Encrypted, Repo, User, Users}
  alias Flirtual.Chat.Message
  alias Flirtual.ObanWorkers.{Reencrypt, RevokeConnection}

  @conversation "encryptiontest"
  @rotated "local_rotated_LdF8vdH5p789fUGnKOPrIdAHK2nS2hJ8UpO8q9"
  @text "messages.text"

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    original = Application.fetch_env!(:flirtual, Encrypted)[:keys]
    on_exit(fn -> put_keys(original) end)

    [sender, recipient] =
      for name <- ["sender", "recipient"] do
        user =
          Repo.insert!(%User{
            email: "#{name}@encryption.test",
            slug: "encryptiontest#{name}",
            status: :visible,
            password_hash: "x"
          })

        Repo.insert_all(Flirtual.User.Profile, [
          %{user_id: user.id, updated_at: DateTime.truncate(DateTime.utc_now(), :second)}
        ])

        Users.get(user.id, [])
      end

    {:ok, _} =
      Chat.open_conversation([sender.id, recipient.id], :love,
        id: @conversation,
        match_message: false
      )

    %{sender: sender, keys: original}
  end

  defp send_message(sender, text) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      Chat.send_message(sender, @conversation, %{
        "text" => text,
        "client_id" => Ecto.UUID.generate()
      })
    end)
  end

  defp stored(schema, field, id) do
    schema
    |> where(id: ^id)
    |> select([row], fragment("?", field(row, ^field)))
    |> Repo.one!()
  end

  defp store_plaintext(schema, field, id, value) do
    schema
    |> where(id: ^id)
    |> update([row], set: [{^field, fragment("convert_to(?, 'UTF8')", ^value)}])
    |> Repo.update_all([])
  end

  defp put_keys(keys), do: Application.put_env(:flirtual, Encrypted, keys: keys)

  defp connection(user_id) do
    Repo.insert!(%Connection{
      user_id: user_id,
      type: :discord,
      uid: "encryptiontest",
      display_name: "encryptiontest",
      access_token: "secret access",
      refresh_token: "secret refresh"
    })
  end

  test "message text is stored encrypted", %{sender: sender} do
    {:ok, message} = send_message(sender, "a secret")
    raw = stored(Message, :text, message.id)

    refute raw =~ "a secret"
    assert String.starts_with?(raw, Encrypted.prefix(@text))
    assert Repo.get(Message, message.id).text == "a secret"
  end

  test "edits and tombstones are stored encrypted", %{sender: sender} do
    {:ok, message} = send_message(sender, "first")
    {:ok, _} = Chat.edit_message(sender, @conversation, message.id, "second")

    refute stored(Message, :text, message.id) =~ "second"
    assert Repo.get(Message, message.id).text == "second"

    {:ok, _} = Chat.delete_message(sender, @conversation, message.id)
    assert String.starts_with?(stored(Message, :text, message.id), Encrypted.prefix(@text))
    assert Repo.get(Message, message.id).text == ""
  end

  test "connection tokens are stored encrypted", %{sender: sender} do
    connection = connection(sender.id)

    refute stored(Connection, :access_token, connection.id) =~ "secret access"
    refute stored(Connection, :refresh_token, connection.id) =~ "secret refresh"

    assert %Connection{access_token: "secret access", refresh_token: "secret refresh"} =
             Repo.get(Connection, connection.id)
  end

  test "plaintext from before encryption still loads and is encrypted by the backfill",
       %{sender: sender} do
    {:ok, message} = send_message(sender, "placeholder")
    connection = connection(sender.id)

    store_plaintext(Message, :text, message.id, "written before")
    store_plaintext(Connection, :access_token, connection.id, "old access")

    assert Repo.get(Message, message.id).text == "written before"
    assert Repo.get(Connection, connection.id).access_token == "old access"

    assert :ok = Reencrypt.perform(%Oban.Job{})

    assert String.starts_with?(stored(Message, :text, message.id), Encrypted.prefix(@text))
    assert String.starts_with?(
             stored(Connection, :access_token, connection.id),
             Encrypted.prefix("connections.access_token")
           )

    assert Repo.get(Message, message.id).text == "written before"

    assert %Connection{access_token: "old access", refresh_token: "secret refresh"} =
             Repo.get(Connection, connection.id)
  end

  test "rotating the key keeps old values readable until the backfill re-encrypts them",
       %{sender: sender, keys: keys} do
    {:ok, message} = send_message(sender, "before rotation")
    old_prefix = Encrypted.prefix(@text)

    put_keys([@rotated | keys])

    assert Encrypted.prefix(@text) != old_prefix
    assert String.starts_with?(stored(Message, :text, message.id), old_prefix)
    assert Repo.get(Message, message.id).text == "before rotation"

    assert :ok = Reencrypt.perform(%Oban.Job{})

    assert String.starts_with?(stored(Message, :text, message.id), Encrypted.prefix(@text))

    put_keys([@rotated])
    assert Repo.get(Message, message.id).text == "before rotation"
  end

  test "a tampered value fails to load", %{sender: sender} do
    {:ok, message} = send_message(sender, "intact")
    raw = stored(Message, :text, message.id)
    <<head::binary-size(byte_size(raw) - 1), last>> = raw

    assert Encrypted.load(raw, @text) == {:ok, "intact"}
    assert Encrypted.load(head <> <<Bitwise.bxor(last, 1)>>, @text) == :error
  end

  test "a value under a key that isn't configured raises instead of loading as text",
       %{sender: sender, keys: keys} do
    put_keys([@rotated])
    {:ok, message} = send_message(sender, "under a dropped key")
    put_keys(keys)

    assert_raise ArgumentError, fn -> Repo.get(Message, message.id) end
  end

  test "a value copied from another column doesn't decrypt", %{sender: sender} do
    {:ok, message} = send_message(sender, "placeholder")
    connection = connection(sender.id)

    raw = stored(Connection, :access_token, connection.id)

    Message
    |> where(id: ^message.id)
    |> update(set: [text: fragment("?::bytea", ^raw)])
    |> Repo.update_all([])

    assert_raise ArgumentError, fn -> Repo.get(Message, message.id) end
  end

  test "the backfill skips a value it can't decrypt and carries on",
       %{sender: sender, keys: keys} do
    put_keys([@rotated])
    {:ok, lost} = send_message(sender, "under a dropped key")
    put_keys(keys)
    {:ok, legacy} = send_message(sender, "placeholder")
    store_plaintext(Message, :text, legacy.id, "written before")
    raw = stored(Message, :text, lost.id)

    assert capture_log(fn -> assert :ok = Reencrypt.perform(%Oban.Job{}) end) =~
             "can't decrypt"

    assert stored(Message, :text, lost.id) == raw
    assert Repo.get(Message, legacy.id).text == "written before"
    assert String.starts_with?(stored(Message, :text, legacy.id), Encrypted.prefix(@text))
  end

  test "the backfill pages through more than one batch", %{sender: sender} do
    now = DateTime.utc_now()

    Repo.insert_all(
      Message,
      for seq <- 1..1_001 do
        %{
          id: Flirtual.LegacyShortUUID.autogenerate(),
          conversation_id: @conversation,
          sender_id: sender.id,
          seq: seq + 1_000,
          version: seq + 1_000,
          text: "x",
          created_at: now
        }
      end
    )

    Message
    |> where(conversation_id: ^@conversation)
    |> update([row], set: [text: fragment("convert_to('legacy ' || ?::text, 'UTF8')", row.seq)])
    |> Repo.update_all([])

    assert :ok = Reencrypt.perform(%Oban.Job{})

    prefix = Encrypted.prefix(@text)

    assert Message
           |> where(conversation_id: ^@conversation)
           |> where([row], fragment("substring(? from 1 for ?) <> ?", row.text, ^byte_size(prefix), ^prefix))
           |> Repo.aggregate(:count) == 0

    assert Message
           |> where(conversation_id: ^@conversation)
           |> Repo.all()
           |> Enum.all?(&(&1.text == "legacy #{&1.seq}"))
  end

  test "the backfill leaves a value that changed after it was read", %{sender: sender} do
    {:ok, message} = send_message(sender, "placeholder")
    store_plaintext(Message, :text, message.id, "read by the backfill")
    read = stored(Message, :text, message.id)

    {:ok, _} = Chat.edit_message(sender, @conversation, message.id, "edited meanwhile")

    assert Reencrypt.reencrypt(Message, :text, message.id, read) == 0
    assert Repo.get(Message, message.id).text == "edited meanwhile"
  end

  test "revoking a connection enqueues its tokens encrypted", %{sender: sender} do
    connection(sender.id)

    Oban.Testing.with_testing_mode(:manual, fn ->
      :ok = Connection.delete(sender.id, :discord)

      assert [%Oban.Job{args: %{"tokens" => tokens} = args}] =
               all_enqueued(worker: RevokeConnection)

      assert Map.keys(args) == ["tokens", "type"]
      refute Base.decode64!(tokens) =~ "secret"

      assert %Connection{
               type: :discord,
               access_token: "secret access",
               refresh_token: "secret refresh"
             } = RevokeConnection.connection(args)

      assert :error =
               tokens |> Base.decode64!() |> Encrypted.decrypt("connections.access_token")
    end)
  end

  test "revocation jobs from before encryption still revoke their tokens" do
    assert %Connection{type: :discord, access_token: "old access", refresh_token: nil} =
             RevokeConnection.connection(%{"type" => "discord", "access_token" => "old access"})
  end
end
