defmodule Flirtual.Accounts.Changes.CheckLoginOrigin do
  @moduledoc """
  Runs the checks moderators rely on for where a successful sign-in came from: whether its
  network or device is shared with other accounts, whether its country is flagged, and whether
  its region requires the date of birth to stay as given.
  """
  use Ash.Resource.Change

  alias Flirtual.Moderation
  alias Flirtual.Moderation.Screening

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn
      _changeset, %{status: :successful, user_id: user_id} = login when not is_nil(user_id) ->
        with :ok <- Moderation.check_hash(user_id, "IP address", login.ip_address),
             :ok <- Moderation.check_hash(user_id, "device ID", login.device_id),
             :ok <- lock_born_at(user_id, login.ip_region),
             :ok <- Screening.check_ip_country(user_id, login.ip_region),
             do: {:ok, login}

      _changeset, login ->
        {:ok, login}
    end)
  end

  defp lock_born_at(user_id, ip_region) do
    if ip_region == "Texas, US" or String.ends_with?(ip_region || "", ", Texas, US") do
      with {:ok, standing} <- Moderation.get_standing(user_id, authorize?: false),
           {:ok, _} <- Moderation.add_tag(standing, :dob_locked, authorize?: false),
           do: :ok
    else
      :ok
    end
  end
end
