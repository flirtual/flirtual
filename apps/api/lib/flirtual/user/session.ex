defmodule Flirtual.User.Session do
  @moduledoc """
  A session from before sessions became AshAuthentication tokens. Its rows are read only to
  convert an old cookie (`Flirtual.Accounts.Sessions.from_legacy/1`) and go once they expire.
  """
  use Flirtual.Schema

  import Ecto.Query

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
