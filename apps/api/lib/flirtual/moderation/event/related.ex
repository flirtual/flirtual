defmodule Flirtual.Moderation.Event.Related do
  @moduledoc """
  What an event refers to, loaded once for a whole page of events: the standing bans on the
  accounts a duplicate flag names, the ban an appeal or unban concerns, the warning an
  acknowledgement settled, the images it is about, and where a quarantined image is kept.
  """
  use Ash.Resource.Calculation

  require Ash.Query

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Media.Image
  alias Flirtual.Moderation.Event

  @impl true
  def load(_query, _options, _context), do: [:type, :user_id, :details, :created_at]

  @impl true
  def calculate(events, options, _context) do
    calculate(options[:field], events)
  end

  defp calculate(:duplicate_bans, events) do
    bans = events |> Enum.flat_map(&duplicate_user_ids/1) |> active_bans_by_user_id()

    Enum.map(events, fn event ->
      event |> duplicate_user_ids() |> Enum.map(&bans[&1]) |> Enum.reject(&is_nil/1)
    end)
  end

  defp calculate(:ban, events) do
    appealed = events |> Enum.flat_map(&appealed_ban_ids/1) |> bans_by_id()
    lifted = preceding(events, :unbanned, :banned)

    Enum.map(events, fn event ->
      case event.type do
        :appealed -> event |> appealed_ban_ids() |> Enum.find_value(&appealed[&1])
        :unbanned -> lifted[event.id]
        _ -> nil
      end
    end)
  end

  defp calculate(:warn, events) do
    acknowledged = preceding(events, :warn_acknowledged, :warned)
    Enum.map(events, &acknowledged[&1.id])
  end

  defp calculate(:images, events) do
    images = events |> Enum.flat_map(&image_ids/1) |> images_by_id()

    Enum.map(events, fn event ->
      for id <- image_ids(event),
          image = images[id],
          do: %{image: image, user_id: image.profile_id}
    end)
  end

  defp calculate(:quarantine_url, events), do: Enum.map(events, &quarantine_url/1)

  defp duplicate_user_ids(%Event{details: %{"duplicate_user_ids" => ids}}) when is_list(ids),
    do: Enum.filter(ids, &valid_id?/1)

  defp duplicate_user_ids(_), do: []

  defp active_bans_by_user_id([]), do: %{}

  defp active_bans_by_user_id(user_ids) do
    Event
    |> Ash.Query.filter(
      type == :banned and user_id in ^Enum.uniq(user_ids) and is_nil(revoked_at)
    )
    |> Ash.Query.sort(created_at: :asc, id: :asc)
    |> Ash.read!(authorize?: false)
    |> Map.new(&{&1.user_id, &1})
  end

  defp appealed_ban_ids(%Event{type: :appealed, details: %{"ban_id" => id}}) when is_binary(id),
    do: if(valid_id?(id), do: [id], else: [])

  defp appealed_ban_ids(_), do: []

  defp bans_by_id([]), do: %{}

  defp bans_by_id(ids) do
    Event
    |> Ash.Query.filter(type == :banned and id in ^ids)
    |> Ash.read!(authorize?: false)
    |> Map.new(&{&1.id, &1})
  end

  # The ban an unban lifted, or the warning an acknowledgement settled: the user's last event
  # of that type before it.
  defp preceding(events, type, preceding_type) do
    events = Enum.filter(events, &(&1.type == type and is_binary(&1.user_id)))
    user_ids = events |> Enum.map(& &1.user_id) |> Enum.uniq()

    candidates =
      if user_ids == [],
        do: [],
        else:
          Event
          |> Ash.Query.filter(type == ^preceding_type and user_id in ^user_ids)
          |> Ash.Query.sort(created_at: :desc, id: :desc)
          |> Ash.read!(authorize?: false)

    Map.new(events, fn event ->
      {event.id,
       Enum.find(
         candidates,
         &(&1.user_id == event.user_id and
             DateTime.compare(&1.created_at, event.created_at) != :gt)
       )}
    end)
  end

  defp image_ids(%Event{details: details}) do
    [details["image_id"] | List.wrap(details["match_image_ids"])]
    |> Enum.filter(&valid_id?/1)
  end

  defp images_by_id([]), do: %{}

  defp images_by_id(ids) do
    Image
    |> Ash.Query.filter(id in ^Enum.uniq(ids))
    |> Ash.read!(authorize?: false)
    |> Map.new(&{&1.id, &1})
  end

  defp valid_id?(id),
    do: is_binary(id) and match?({:ok, _}, Ash.Type.cast_input(LegacyShortUUID, id))

  # Quarantined images are in R2, whose hostname starts with the account id.
  defp quarantine_url(%Event{type: :image_quarantined, details: %{"key" => key}})
       when is_binary(key) do
    case Application.get_env(:ex_aws, :s3)[:host] do
      host when is_binary(host) ->
        account_id = host |> String.split(".") |> List.first()

        "https://dash.cloudflare.com/#{account_id}/r2/default/buckets/quarantine/objects/#{key}/details"

      _ ->
        nil
    end
  end

  defp quarantine_url(_), do: nil
end
