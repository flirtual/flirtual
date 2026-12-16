defmodule Flirtual.Connections.Connection.Validations do
  @moduledoc "The rules a connection change must keep."

  defmodule ProviderEnabled do
    @moduledoc "New connections only to providers that are turned on."
    use Ash.Resource.Validation

    alias Flirtual.Connections.{Providers, Refused}

    @impl true
    def validate(changeset, _options, _context) do
      if Providers.enabled?(Ash.Changeset.get_attribute(changeset, :type)),
        do: :ok,
        else: {:error, Refused.exception(reason: :provider_not_found)}
    end
  end

  defmodule Transferable do
    @moduledoc """
    Only a type matches may see moves between users: Google and Apple identify an account, and
    are never handed over. A Meta connection stays with a user who has no email, since it is
    how they log in.
    """
    use Ash.Resource.Validation

    alias Flirtual.Connections.{Providers, Refused}

    @impl true
    def validate(changeset, _options, _context) do
      connection = changeset.data

      cond do
        not Providers.visible_to_matches?(connection.type) -> refuse()
        connection.type == :meta and not has_email?(connection) -> refuse()
        true -> :ok
      end
    end

    defp has_email?(connection) do
      %{user: user} = Ash.load!(connection, :user, authorize?: false)
      user.email not in [nil, ""]
    end

    defp refuse, do: {:error, Refused.exception(reason: :connection_in_use)}
  end

  defmodule KeepsEmail do
    @moduledoc """
    Unlinking never strands an account: a Meta connection is how a user without an email logs
    in, and an Apple one forwards mail to a Hide My Email address that is their email.
    """
    use Ash.Resource.Validation

    alias Flirtual.Connections.Refused

    @relay_domains ["@privaterelay.appleid.com", "@private.icloud.com"]

    @impl true
    def validate(changeset, _options, _context) do
      connection = changeset.data
      %{user: %{email: email}} = Ash.load!(connection, :user, authorize?: false)

      case connection.type do
        :meta when email in [nil, ""] ->
          refuse(:connection_email_required)

        :apple when is_binary(email) ->
          if relay?(email) and same?(email, connection.display_name),
            do: refuse(:connection_email_change_required),
            else: :ok

        _ ->
          :ok
      end
    end

    defp relay?(email), do: String.ends_with?(String.downcase(email), @relay_domains)

    defp same?(email, display_name) when is_binary(display_name),
      do: String.downcase(email) == String.downcase(display_name)

    defp same?(_email, _display_name), do: false

    defp refuse(reason), do: {:error, Refused.exception(reason: reason)}
  end
end
