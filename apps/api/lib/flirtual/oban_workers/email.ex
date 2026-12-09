defmodule Flirtual.ObanWorkers.Email do
  use Oban.Worker,
    queue: :notifications,
    priority: 1,
    unique: [period: :infinity, states: :incomplete]

  alias Flirtual.{Mailer, User}

  defp send_email(%User{email: nil}, _), do: {:cancel, :no_email}

  defp send_email(%User{deleted_at: deleted_at}, _) when not is_nil(deleted_at),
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
              %User{email: address} -> address
              address when is_binary(address) -> address
            end),
         {:ok, tokens, _} <- :smtp_rfc5322_scan.string(String.to_charlist(address)),
         {:ok, _} <- :smtp_rfc5322_parse.parse(tokens),
         :ok <- User.validate_idn(address),
         {:ok, email} <- Mailer.send(recipient, options) do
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

  @impl Oban.Worker
  def perform(%Oban.Job{
        args:
          %{
            "user_id" => user_id,
            "type" => type,
            "subject" => subject,
            "body_text" => body_text,
            "body_html" => body_html
          } = args
      }) do
    user = User.get(user_id)

    if Map.get(args, "reminder") == "true" and
         not user.preferences.email_notifications.reminders do
      :ok
    else
      send_email(
        user,
        reply_to: Map.get(args, "reply_to"),
        type: type,
        kind: Map.get(args, "kind"),
        language: Map.get(args, "language", User.locale(user)),
        subject: subject,
        action_url: Map.get(args, "action_url"),
        unsubscribe_token: if(type == "marketing", do: user.unsubscribe_token),
        body_text: body_text,
        body_html: body_html
      )
    end
  end

  @impl Oban.Worker
  def perform(%Oban.Job{
        args:
          %{
            "to" => to,
            "type" => type,
            "subject" => subject,
            "body_text" => body_text,
            "body_html" => body_html
          } = args
      }) do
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
