defmodule Flirtual.ObanWorkers.Email do
  use Oban.Worker,
    queue: :notifications,
    priority: 1,
    unique: [period: :infinity, states: :incomplete]

  alias Flirtual.{Accounts, Mailer}
  alias Flirtual.Accounts.EmailAddress

  defp send_email(%Accounts.User{email: nil}, _), do: {:cancel, :no_email}

  defp send_email(%Accounts.User{deleted_at: deleted_at}, _) when not is_nil(deleted_at),
    do: {:cancel, :deleted}

  defp send_email(recipient, options) do
    with {:ok, _} <-
           ExRated.check_rate(
             "email",
             1000,
             Application.get_env(:flirtual, Flirtual.ObanWorkers)[:email_rate_limit]
           ),
         address <-
           (case recipient do
              %Accounts.User{email: address} -> address
              address when is_binary(address) -> address
            end),
         {:ok, tokens, _} <- :smtp_rfc5322_scan.string(String.to_charlist(address)),
         {:ok, _} <- :smtp_rfc5322_parse.parse(tokens),
         :ok <- EmailAddress.validate_idn(address),
         {:ok, email} <- Mailer.send(to(recipient), options) do
      {:ok, email}
    else
      {:error, limit} when is_integer(limit) ->
        {:snooze, 1}

      {:error, %{code: "InvalidParameterValue", message: reason}} ->
        {:cancel, reason}

      {:error, {_, :smtp_rfc5322_parse, reason}} ->
        {:cancel, reason}

      {:error, {:idna, reason}} ->
        {:cancel, reason}

      {:error, reason} ->
        {:error, reason}

      reason ->
        reason
    end
  end

  # Addressed by their display name, when they have one.
  defp to(%Accounts.User{profile: %{display_name: name}, email: address}) when is_binary(name),
    do: {name, address}

  defp to(%Accounts.User{email: address}), do: {"", address}
  defp to(address) when is_binary(address), do: address

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}), do: deliver(args)

  def deliver_now(args, attempts \\ 5) do
    case deliver(args) do
      {:snooze, _} when attempts > 1 ->
        Process.sleep(250)
        deliver_now(args, attempts - 1)

      {:snooze, _} ->
        {:error, :rate_limited}

      {:cancel, _} ->
        {:ok, nil}

      {:ok, _} = result ->
        result

      :ok ->
        {:ok, nil}

      {:error, _} = error ->
        error

      other ->
        {:error, other}
    end
  end

  defp deliver(
         %{
           "user_id" => user_id,
           "type" => type,
           "subject" => subject,
           "body_text" => body_text,
           "body_html" => body_html
         } = args
       ) do
    user =
      Accounts.get_user!(user_id,
        load: [:locale, :profile, preferences: :email_notifications],
        authorize?: false,
        not_found_error?: false
      )

    cond do
      is_nil(user) ->
        {:cancel, "deleted"}

      Map.get(args, "reminder") == "true" and
          not user.preferences.email_notifications.reminders ->
        :ok

      true ->
        send_email(
          user,
          reply_to: Map.get(args, "reply_to"),
          type: type,
          kind: Map.get(args, "kind"),
          language: Map.get(args, "language", user.locale),
          subject: subject,
          action_url: Map.get(args, "action_url"),
          unsubscribe_token: if(type == "marketing", do: user.unsubscribe_token),
          body_text: body_text,
          body_html: body_html
        )
    end
  end

  defp deliver(
         %{
           "to" => to,
           "type" => type,
           "subject" => subject,
           "body_text" => body_text,
           "body_html" => body_html
         } = args
       ) do
    send_email(
      to,
      reply_to: Map.get(args, "reply_to"),
      type: type,
      kind: Map.get(args, "kind"),
      language: Map.get(args, "language"),
      subject: subject,
      body_text: body_text,
      body_html: body_html
    )
  end
end
