defmodule Flirtual.User.Verification do
  use Flirtual.Schema, primary_key: false

  import Ecto.Changeset
  import Ecto.Query

  alias Flirtual.{Repo, User, Users}
  alias Flirtual.User.{Login, Verification}

  @twelve_hours 43_200_000
  @code_expiry_minutes 15
  @unlucky_codes ~w(000000 111111 222222 333333 444444 555555 666666 777777 888888 999999 123456 123123)

  schema "verifications" do
    belongs_to(:login, Login, references: :id, primary_key: true)
    field(:code, :string)
    # Whether the password the sign-in was made with is a leaked one, for the session it starts.
    field(:leaked_password, :boolean, default: false)
    timestamps(updated_at: false)
  end

  def changeset(verification, attrs) do
    verification
    |> cast(attrs, [:login_id, :code, :leaked_password])
    |> validate_required([:login_id, :code])
    |> validate_length(:code, is: 6)
    |> validate_format(:code, ~r/^\d{6}$/)
  end

  defp generate_code do
    code =
      :crypto.strong_rand_bytes(4)
      |> :binary.decode_unsigned()
      |> rem(1_000_000)
      |> Integer.to_string()
      |> String.pad_leading(6, "0")

    if code in @unlucky_codes do
      generate_code()
    else
      code
    end
  end

  def create(login_id, leaked_password \\ false) do
    code = generate_code()

    %Verification{login_id: login_id}
    |> changeset(%{login_id: login_id, code: code, leaked_password: leaked_password})
    |> Repo.insert(
      on_conflict: [set: [code: code, created_at: DateTime.utc_now()]],
      conflict_target: :login_id
    )
  end

  def get(login_id) do
    expiry = DateTime.utc_now() |> DateTime.add(-@code_expiry_minutes, :minute)

    Verification
    |> where([verification], verification.login_id == ^login_id)
    |> where([verification], verification.created_at >= ^expiry)
    |> Repo.one()
  end

  def send_verification(origin, user, device_id, leaked_password) do
    case ExRated.check_rate("send_verification:#{user.id}", @twelve_hours, 10) do
      {:error, _} ->
        {:error, :verification_rate_limit}

      {:ok, _} ->
        with {:ok, login} <-
               Login.log_login_attempt(origin, user.id, nil,
                 method: :password,
                 device_id: device_id,
                 needs_verification: true
               ),
             {:ok, verification} <- create(login.id, leaked_password),
             {:ok, _} <- User.Email.deliver(user, :verification_code, verification.code) do
          {:ok, login.id}
        else
          _ -> {:error, :verification_email_failed}
        end
    end
  end

  def resend_verification(login_id) do
    with %Login{user_id: user_id} <- Login.get(login_id),
         {:ok, _} <-
           ExRated.check_rate("send_verification:#{user_id}", @twelve_hours, 10) do
      with %User{} = user <- Users.get(user_id),
           {:ok, verification} <- create(login_id),
           {:ok, _} <- User.Email.deliver(user, :verification_code, verification.code) do
        {:ok, login_id}
      else
        _ -> {:error, :verification_email_failed}
      end
    else
      nil -> {:error, :verification_invalid_code}
      {:error, _} -> {:error, :verification_rate_limit}
    end
  end

  def verify(login_id, code) when is_binary(code) do
    with %Login{user_id: user_id} <- Login.get(login_id),
         {:ok, _} <- ExRated.check_rate("verify:#{user_id}", @twelve_hours, 10),
         %Verification{code: stored_code} = verification <- get(login_id),
         true <- Plug.Crypto.secure_compare(code, stored_code) do
      {:ok, verification}
    else
      nil -> {:error, :verification_invalid_code}
      false -> {:error, :verification_invalid_code}
      %Verification{} -> {:error, :verification_invalid_code}
      {:error, _} -> {:error, :verification_rate_limit}
      error -> error
    end
  end

  def verify(_, _), do: {:error, :verification_invalid_code}
end
