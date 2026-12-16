defmodule Flirtual.Support.Ticket.Filing do
  @moduledoc "Files a ticket in Freshdesk, once its requester and attachments check out."
  use Ash.Resource.Actions.Implementation

  alias Ash.Error.Changes.Required
  alias Flirtual.Errors.InvalidInput
  alias Flirtual.{Freshdesk, Turnstile}
  alias Flirtual.Accounts.{EmailAddress, User}
  alias Flirtual.Support.Article

  # Freshdesk's widget, as the ticket's source.
  @feedback_widget 9
  @groups %{moderation: :moderation_group_id}
  @max_size 15_000_000

  def max_size_mb, do: div(@max_size, 1_000_000)

  @impl true
  def run(input, _options, context) do
    arguments = input.arguments

    with :ok <- Article.Read.available(),
         {:ok, email} <- requester(context.actor, arguments[:email]),
         :ok <- captcha(context.actor, arguments[:captcha]),
         {:ok, uploads} <- uploads(arguments.attachments),
         {:ok, _} <- Freshdesk.create_ticket(ticket(context.actor, email, arguments), uploads) do
      :ok
    end
  end

  defp requester(%User{email: email}, _email) when is_binary(email), do: {:ok, email}

  defp requester(_user, nil),
    do: {:error, Required.exception(field: :email, type: :argument)}

  defp requester(_user, email) do
    if EmailAddress.valid?(email),
      do: {:ok, email},
      else: {:error, InvalidInput.exception(field: :email, code: :must_be_a_valid_email_address)}
  end

  defp captcha(%User{}, _token), do: :ok

  defp captcha(nil, token) do
    case Turnstile.check(token) do
      :ok -> :ok
      {:error, code} -> {:error, InvalidInput.exception(field: :captcha, code: code)}
    end
  end

  # Freshdesk takes what Plug uploaded.
  defp uploads(files) do
    uploads =
      for file <- files do
        {:ok, path} = Ash.Type.File.path(file)
        {:ok, filename} = Ash.Type.File.filename(file)
        {:ok, content_type} = Ash.Type.File.content_type(file)
        %Plug.Upload{path: path, filename: filename, content_type: content_type}
      end

    if uploads |> Enum.map(&File.stat!(&1.path).size) |> Enum.sum() > @max_size,
      do:
        {:error,
         InvalidInput.exception(
           field: :attachments,
           code: :"must_be_less_than_or_equal_to_{number}"
         )},
      else: {:ok, uploads}
  end

  defp ticket(user, email, arguments) do
    Freshdesk.ticket(%{
      subject: arguments.subject,
      body: arguments.description,
      name: arguments.name,
      email: email,
      group_id: arguments[:group] && Freshdesk.config(@groups[arguments.group]),
      source: @feedback_widget,
      custom_fields: custom_fields(user)
    })
  end

  defp custom_fields(%User{} = user) do
    case Freshdesk.config(:appeal_fields) do
      %{profile: field} when is_binary(field) ->
        %{field => User.url(user)}

      _ ->
        %{}
    end
  end

  defp custom_fields(nil), do: %{}
end
