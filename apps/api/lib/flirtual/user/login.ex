defmodule Flirtual.User.Login do
  use Flirtual.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias Flirtual.Connections.Providers
  alias Flirtual.{Features, Flag, Hash, Notify, Repo, User}
  alias Flirtual.User.Login

  @methods [:email, :phone, :apple, :discord, :google]

  def providers, do: Enum.filter(@methods, &(Features.login?(&1) and configured?(&1)))

  defp configured?(:email), do: true
  defp configured?(:phone), do: Notify.configured?()

  defp configured?(type),
    do: Providers.enabled?(type) and Providers.module!(type).configured?()

  schema "logins" do
    belongs_to(:user, User)
    # The `jti` of the session token the login started.
    field(:session_id, :string)

    field(:status, :string)
    field(:method, :string)
    field(:ip_address, EctoNetwork.INET)
    field(:ip_region, :string)
    field(:device_id, :string)
    field(:platform, :string)

    timestamps(updated_at: false)
  end

  def changeset(login, attrs) do
    login
    |> cast(attrs, [
      :user_id,
      :session_id,
      :status,
      :method,
      :ip_address,
      :ip_region,
      :device_id,
      :platform
    ])
    |> validate_required([:status])
  end

  def create(attrs) do
    %Login{}
    |> changeset(attrs)
    |> Repo.insert()
  end

  def get(login_id) do
    Repo.get(Login, login_id)
  end

  @doc """
  Records a sign-in attempt from `origin`: where it came from, as `FlirtualWeb.Utilities.origin/1`
  gives it (`ip`, `region`, `platform`), which a REST action has in its context.
  """
  def log_login_attempt(origin, user_id, session_id, opts \\ []) do
    ip_address = origin[:ip]
    ip_region = origin[:region]
    platform = origin[:platform]

    method = Keyword.get(opts, :method)
    method = if method, do: Atom.to_string(method), else: nil
    device_id = Keyword.get(opts, :device_id)

    status =
      cond do
        Keyword.get(opts, :needs_verification, false) -> "unverified"
        is_nil(session_id) -> "failed"
        true -> "successful"
      end

    Repo.transaction(fn ->
      with {:ok, login} <-
             create(%{
               user_id: user_id,
               session_id: session_id,
               status: status,
               method: method,
               ip_address: ip_address,
               ip_region: ip_region,
               device_id: device_id,
               platform: platform
             }),
           :ok <-
             if(status == "successful" and not is_nil(user_id),
               do: Hash.check_hash(user_id, "IP address", ip_address),
               else: :ok
             ),
           :ok <-
             if(status == "successful" and not is_nil(user_id),
               do: Hash.check_hash(user_id, "device ID", device_id),
               else: :ok
             ),
           :ok <-
             if(status == "successful" and not is_nil(user_id),
               do: maybe_lock_dob(user_id, ip_region),
               else: :ok
             ),
           :ok <-
             if(status == "successful" and not is_nil(user_id),
               do: Flag.check_ip_country(user_id, ip_region),
               else: :ok
             ) do
        login
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  defp maybe_lock_dob(user_id, ip_region) do
    if region_matches?(ip_region, "Texas, US") do
      User.add_tag(user_id, :dob_locked)
    end

    :ok
  end

  defp region_matches?(nil, _), do: false

  defp region_matches?(ip_region, match) do
    ip_region == match or String.ends_with?(ip_region, ", #{match}")
  end

  def verify(login_id, session_id) do
    {_, logins} =
      Login
      |> where([login], login.id == ^login_id)
      |> select([login], login)
      |> Repo.update_all(set: [status: "successful", session_id: session_id])

    Enum.each(logins, &Flag.check_ip_country(&1.user_id, &1.ip_region))
  end

  # Most recent first; `ip_region` is "<region>, <country>" or a bare country.
  def locations(user_id, precision) when precision in [:region, :country] do
    location =
      case precision do
        :region -> dynamic([login], login.ip_region)
        :country -> dynamic([login], fragment("regexp_replace(?, '^.*, ', '')", login.ip_region))
      end

    Login
    |> where([login], login.user_id == ^user_id)
    |> where([login], login.status == "successful")
    |> where([login], not is_nil(login.ip_region) and login.ip_region != "Unknown")
    |> group_by(^[location])
    |> order_by([login], desc: max(login.created_at))
    |> select(^location)
    |> Repo.all()
  end

  def last_method(user_id) do
    Login
    |> where([login], login.user_id == ^user_id)
    |> where([login], login.status in ["successful", "untrusted"])
    |> order_by([login], desc: login.created_at)
    |> limit(1)
    |> select([login], login.method)
    |> Repo.one()
  end

  def untrust(user_id) do
    Login
    |> where([login], login.user_id == ^user_id)
    |> where([login], login.status == "successful")
    |> Repo.update_all(set: [status: "untrusted"])
  end

  # Review accounts bypass login verification.
  def needs_verification?(%User{} = user, origin) do
    :review not in user.tags and suspicious?(user.id, origin)
  end

  def suspicious?(user_id, origin) do
    ip_address = origin[:ip]
    ip_region = origin[:region]

    trusted_login =
      Login
      |> where([login], login.user_id == ^user_id)
      |> where([login], login.status == "successful")
      |> then(fn query ->
        if ip_region in ["Unknown", "Tor", nil] do
          where(query, [login], login.ip_address == ^ip_address)
        else
          where(query, [login], login.ip_address == ^ip_address or login.ip_region == ^ip_region)
        end
      end)
      |> limit(1)
      |> Repo.exists?()

    not trusted_login
  end
end
