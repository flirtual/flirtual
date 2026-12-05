defmodule Flirtual.Test.Billing do
  @moduledoc "Users and provider configuration for billing tests."

  alias Flirtual.{Repo, User, Users}

  @configs [Flirtual.Billing.Chargebee, Flirtual.Billing.RevenueCat]

  @doc "Sets the webhook secrets, returning what `restore!/1` puts back."
  def configure!(chargebee_secret, revenuecat_secret) do
    saved = Map.new(@configs, &{&1, Application.get_env(:flirtual, &1)})

    Application.put_env(:flirtual, Flirtual.Billing.Chargebee,
      signing_secret: chargebee_secret
    )

    Application.put_env(:flirtual, Flirtual.Billing.RevenueCat,
      api_key: "revenuecat-test-key",
      signing_secret: revenuecat_secret,
      project_id: "revenuecat-test-project"
    )

    saved
  end

  def restore!(saved) do
    Enum.each(saved, fn
      {key, nil} -> Application.delete_env(:flirtual, key)
      {key, value} -> Application.put_env(:flirtual, key, value)
    end)
  end

  @doc """
  A user with a profile and, as `options` ask, a Chargebee customer, a RevenueCat customer,
  tags, and a payments ban.
  """
  def user!(options) do
    unique = System.unique_integer([:positive])

    user =
      Repo.insert!(%User{
        email: "billing#{unique}@billing.test",
        slug: "billing#{unique}",
        chargebee_id: options[:chargebee_id],
        revenuecat_id: if(options[:revenuecat], do: Ecto.UUID.generate() |> encode()),
        tags: options[:tags] || [],
        payments_banned_at: options[:payments_banned_at]
      })

    Repo.insert_all(Flirtual.User.Profile, [
      %{user_id: user.id, updated_at: DateTime.truncate(DateTime.utc_now(), :second)}
    ])

    Users.get(user.id)
  end

  defp encode(uuid), do: Flirtual.LegacyShortUUID.encode!(uuid)
end
