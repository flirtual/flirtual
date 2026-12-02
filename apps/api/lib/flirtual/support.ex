defmodule Flirtual.Support do
  import Ecto.Changeset

  alias Flirtual.{Freshdesk, Turnstile, User}
  alias Flirtual.Support.Articles

  @feedback_widget 9

  @groups %{"moderation" => :moderation_group_id}

  @max_attachments 5
  @max_attachments_size 15_000_000

  @types %{
    name: :string,
    email: :string,
    subject: :string,
    description: :string,
    group: :string,
    captcha: :string,
    attachments: {:array, :any}
  }

  def available?, do: Freshdesk.configured?()

  def knowledge_base?, do: Articles.loaded?()

  def articles(query) when is_binary(query) and query != "",
    do: query |> Articles.search() |> Enum.map(&Articles.summary/1)

  def articles(_), do: Articles.popular() |> Enum.map(&Articles.summary/1)

  def article(id) when is_binary(id) do
    with %{} = article <- Articles.get(id), do: Articles.detail(article)
  end

  def create_ticket(user, params) do
    with {:ok, attrs} <- user |> changeset(params) |> apply_action(:create),
         {:ok, _} <- Freshdesk.create_ticket(ticket(user, attrs), attrs[:attachments] || []) do
      :ok
    end
  end

  defp changeset(user, params) do
    {%{}, @types}
    |> cast(params, Map.keys(@types))
    |> validate_required([:name, :subject, :description])
    |> validate_length(:name, max: 100)
    |> validate_length(:subject, max: 255)
    |> validate_length(:description, max: 10_000)
    |> validate_inclusion(:group, Map.keys(@groups))
    |> validate_attachments()
    |> validate_requester(user)
  end

  defp validate_attachments(changeset) do
    changeset
    |> validate_length(:attachments, max: @max_attachments)
    |> validate_change(:attachments, fn :attachments, attachments ->
      cond do
        not Enum.all?(attachments, &is_struct(&1, Plug.Upload)) ->
          [attachments: "is invalid"]

        attachments |> Enum.map(&File.stat!(&1.path).size) |> Enum.sum() >
            @max_attachments_size ->
          [
            attachments:
              {"must_be_less_than_or_equal_to_{number}",
               number: "#{div(@max_attachments_size, 1_000_000)} MB"}
          ]

        true ->
          []
      end
    end)
  end

  defp validate_requester(changeset, %User{email: email}) when is_binary(email) do
    changeset
    |> put_change(:email, email)
    |> User.validate_email()
  end

  defp validate_requester(changeset, %User{}), do: User.validate_email(changeset)

  defp validate_requester(changeset, nil) do
    changeset
    |> User.validate_email()
    |> Turnstile.validate_captcha()
  end

  defp ticket(user, attrs) do
    Freshdesk.ticket(%{
      subject: attrs.subject,
      body: attrs.description,
      name: attrs.name,
      email: attrs.email,
      group_id: attrs[:group] && Freshdesk.config(@groups[attrs.group]),
      source: @feedback_widget,
      custom_fields: custom_fields(user)
    })
  end

  defp custom_fields(%User{} = user) do
    case Freshdesk.config(:appeal_fields) do
      %{profile: field} when is_binary(field) ->
        %{field => user |> User.url(:id) |> URI.to_string()}

      _ ->
        %{}
    end
  end

  defp custom_fields(nil), do: %{}
end
