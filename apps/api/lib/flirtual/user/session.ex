defmodule Flirtual.User.Session do
  @moduledoc """
  A session from before sessions became AshAuthentication tokens. Its rows are read only to
  convert an old cookie (`Flirtual.Accounts.Sessions.from_legacy/1`) and go once they expire;
  the struct is how the `/v1` controllers still receive a token session
  (`Flirtual.Accounts.Sessions.to_legacy/2`).
  """
  use Flirtual.Schema
  use Flirtual.Policy.Target, policy: Flirtual.User.Session.Policy

  import Ecto.Query
  import Ecto.Changeset

  alias Flirtual.{Repo, User}
  alias Flirtual.User.Session

  schema "sessions" do
    belongs_to(:user, User)
    belongs_to(:sudoer, User)

    field(:token, :string, virtual: true, redact: true)
    field(:leaked_password, :boolean, virtual: true)
    field(:hashed_token, :string, redact: true)
    field(:expire_at, :utc_datetime)

    timestamps()
  end

  def default_assoc do
    [
      user: User.default_assoc()
    ]
  end

  @year_in_seconds 31_556_952

  def max_age(:absolute), do: @year_in_seconds

  @hash_algorithm :sha256
  @rand_size 32

  def get(token: token) when is_binary(token) do
    Session
    |> where_token(token)
    |> where_not_expired()
    |> preload(^Session.default_assoc())
    |> Repo.one()
  end

  def delete(user_id: user_id) when is_binary(user_id) do
    Session |> where(user_id: ^user_id) |> delete_all()
  end

  def delete_all(query) do
    {count, user_ids} = query |> select([session], session.user_id) |> Repo.delete_all()
    user_ids |> Enum.uniq() |> Enum.each(&Flirtual.Chat.disconnect/1)
    {count, nil}
  end

  def where_token(query, encoded_token) do
    hashed_token = Session.hash_token(Session.decode_token(encoded_token))
    query |> where(hashed_token: ^hashed_token)
  end

  def where_not_expired(query) do
    now = DateTime.utc_now()
    absolute_expire_at = DateTime.add(now, -max_age(:absolute), :second)

    query
    |> where(
      [session],
      session.expire_at > ^now and session.created_at > ^absolute_expire_at
    )
  end

  @hour_in_seconds 3600

  def maybe_update_activity(nil), do: nil

  def maybe_update_activity(session) do
    now = DateTime.truncate(DateTime.utc_now(), :second)
    last_active_at = session.user.active_at

    # If the user was active in the last hour, don't update their last active at.
    # This is to prevent the user from being updated every time they make a request.
    if(
      (not is_nil(last_active_at) and
         DateTime.compare(now, DateTime.add(last_active_at, @hour_in_seconds)) === :lt) or
        not is_nil(session.sudoer_id)
    ) do
      {:ok, session}
    else
      reminder_tags = User.reminder_tags()
      new_tags = Enum.reject(session.user.tags, &(&1 in reminder_tags))

      with {:ok, user} <-
             session.user
             |> change(%{active_at: now, tags: new_tags})
             |> Repo.update(),
           :ok <- Flirtual.Accounts.user_returned(user.id, authorize?: false) do
        {:ok, Map.put(session, :user, user)}
      end
    end
  end

  def new_token() do
    :crypto.strong_rand_bytes(@rand_size)
  end

  def encode_token(raw_token) do
    Base.url_encode64(raw_token, padding: false)
  end

  def decode_token(uri_token) do
    Base.url_decode64!(uri_token, padding: false)
  end

  def hash_token(token) do
    :crypto.hash(@hash_algorithm, token)
  end
end

defimpl Jason.Encoder, for: Flirtual.User.Session do
  use Flirtual.Encoder,
    only: [
      :user,
      :sudoer_id,
      :leaked_password,
      :updated_at,
      :created_at
    ]
end

defmodule Flirtual.User.Session.Policy do
  use Flirtual.Policy

  alias Flirtual.User
  alias Flirtual.User.Session

  def authorize(
        :read,
        %Plug.Conn{
          assigns: %{
            session: %Session{
              id: id
            }
          }
        },
        %Session{
          id: id
        }
      ),
      do: true

  def authorize(_, _, _), do: false
end
