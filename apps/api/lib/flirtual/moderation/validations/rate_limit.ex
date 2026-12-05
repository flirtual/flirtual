defmodule Flirtual.Moderation.Validations.RateLimit do
  @moduledoc """
  Refuses an action once the actor has tried it `limit` times in the window `per`
  (`:quarter_hour` or `:day`), counting refused attempts too.
  """
  use Ash.Resource.Validation

  alias Flirtual.Moderation.Errors.RateLimited

  @windows %{quarter_hour: :timer.minutes(15), day: :timer.hours(24)}

  @impl true
  def init(options) do
    if is_binary(options[:key]) and is_map_key(@windows, options[:per]) and
         is_integer(options[:limit]),
       do: {:ok, options},
       else: {:error, "expected key (string), per (#{inspect(Map.keys(@windows))}), limit"}
  end

  @impl true
  def supports(_options), do: [Ash.Changeset]

  @impl true
  def validate(_changeset, options, %{actor: %{id: actor_id}}) do
    case ExRated.check_rate(
           "#{options[:key]}:#{actor_id}",
           @windows[options[:per]],
           options[:limit]
         ) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, RateLimited.exception([])}
    end
  end

  def validate(_changeset, _options, _context), do: :ok
end
