defmodule Flirtual.Moderation.Hash.Check do
  @moduledoc """
  `Flirtual.Moderation.Hash`'s `check`: hashes the text, normalised so trivial variants match
  (case, Gmail and Microsoft address aliases, an IPv6 network's prefix), records it for the
  account, and, the first time since the account last acknowledged a warning, flags it to
  moderators with whoever else has it.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.{Accounts, Discord, IpAddress, Moderation}
  alias Flirtual.Accounts.User
  alias Flirtual.Moderation.Hash

  @impl true
  def run(input, _options, _context) do
    %{user_id: user_id, type: type} = input.arguments

    case input.arguments[:text] do
      text when text in [nil, ""] -> :ok
      text -> check(user_id, type, text)
    end
  end

  defp check(user_id, type, text) do
    hash = hash(type, if(type == "IP address", do: IpAddress.normalize(text), else: text))

    with {:ok, _record} <-
           Ash.create(Hash, %{user_id: user_id, type: type, hash: hash}, action: :record),
         {:ok, matching} <-
           Ash.read(Ash.Query.for_read(Hash, :matching, %{type: type, hash: hash})) do
      text = if(type == "IP address", do: IpAddress.anonymize(text), else: text)
      duplicates = Enum.reject(matching, &(&1.user_id == user_id))
      flag(user_id, type, text, duplicates)
    end
  end

  defp flag(_user_id, _type, _text, []), do: :ok

  defp flag(user_id, type, text, duplicates) do
    if Moderation.flag_repeated!(user_id, :flagged_duplicate, %{type: type, text: text}),
      do: :ok,
      else: announce(user_id, type, text, duplicates)
  end

  defp announce(user_id, type, text, duplicates) do
    {named, unknown_bans} =
      Enum.split_with(duplicates, &(not is_nil(&1.user_id) or not is_nil(&1.suspended_url)))

    details = %{
      type: type,
      text: text,
      duplicate_user_ids: duplicates |> Enum.map(& &1.user_id) |> Enum.reject(&is_nil/1),
      duplicate_ban_urls:
        duplicates
        |> Enum.filter(&(is_nil(&1.user_id) and not is_nil(&1.suspended_url)))
        |> Enum.map(& &1.suspended_url),
      unknown_ban_count: length(unknown_bans)
    }

    named =
      Enum.map(named, fn hash ->
        case hash.user_id && user(hash.user_id) do
          %User{} = user -> Discord.md_display_name(user)
          _ -> departed(hash)
        end
      end)

    anonymous =
      case length(unknown_bans) do
        0 -> []
        1 -> ["Banned user (not found)"]
        n -> ["#{n}x Banned user (not found)"]
      end

    Moderation.record_event(:flagged_duplicate, %{user_id: user_id, details: details})

    Discord.deliver_webhook(:flagged_duplicate,
      user: user(user_id),
      duplicates: named ++ anonymous,
      type: type,
      text: text
    )

    :ok
  end

  defp user(id), do: Accounts.get_user!(id, authorize?: false, not_found_error?: false)

  defp departed(%{suspended_url: url}) when is_binary(url), do: "[Banned user](#{url})"

  defp departed(%{user_id: id}),
    do: "[#{id}](#{:flirtual |> Application.fetch_env!(:frontend_origin) |> URI.merge("/#{id}")})"

  defp hash(type, text) do
    text = String.downcase(text)
    text = if type == "email", do: normalize_email(text), else: text
    :sha256 |> :crypto.hash(text) |> Base.encode16(case: :lower)
  end

  # Gmail ignores dots, and Gmail and Microsoft everything after a plus.
  defp normalize_email(email) do
    [local, domain] = String.split(email, "@")

    if String.contains?(domain, ["gmail", "hotmail", "outlook", "live"]),
      do: (local |> String.replace(".", "") |> String.replace(~r/\+.*/, "")) <> "@" <> domain,
      else: email
  end
end
