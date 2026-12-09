defmodule FlirtualWeb.UsersController do
  use FlirtualWeb, :controller

  require Logger

  import Plug.Conn
  import Phoenix.Controller
  import Ecto.Changeset
  import Ecto.Query

  import FlirtualWeb.Utilities
  import Flirtual.Utilities
  import Flirtual.Utilities.Changeset, only: [validate_entry: 3, validate_future: 2]

  alias Flirtual.{
    AgeVerification,
    Discord,
    Entitlement,
    Features,
    IpAddress,
    ModerationEvent,
    ObanWorkers,
    Policy,
    Repo,
    User,
    Users
  }

  alias Flirtual.Data.{BanReason, WarnReason}

  alias Flirtual.User.Session
  alias Flirtual.User.Profile.Block
  alias FlirtualWeb.SessionController

  @one_hour 3_600_000

  action_fallback(FlirtualWeb.FallbackController)

  def create(conn, params) do
    if Features.login?(:email),
      do: create_with_password(conn, params),
      else: {:error, {:forbidden, :email_login_disabled}}
  end

  defp create_with_password(conn, params) do
    bucket = "create_user:#{IpAddress.normalize(get_conn_ip(conn))}"

    {_, remaining, _, _, _} = ExRated.inspect_bucket(bucket, @one_hour, 3)

    if remaining <= 0 do
      {:error, {:unauthorized, :registration_rate_limit}}
    else
      with {:ok, user} <- Users.create(params),
           {_, conn} = SessionController.create(conn, user, method: :password) do
        ExRated.check_rate(bucket, @one_hour, 3)

        conn
        |> put_status(:created)
        |> json(Policy.transform(conn, user))
      end
    end
  end

  def get(conn, %{"user_id" => user_id}) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :read, user) do
      {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    else
      conn
      # |> cache_control([:public, {"max-age", [minute: 5]}])
      |> json_with_etag(Policy.transform(conn, user))
    end
  end

  def get(conn, %{"slug" => slug}) do
    user_id =
      if(conn.assigns[:session].user.slug === slug,
        do: conn.assigns[:session].user.id,
        else:
          User
          |> where([u], u.slug == ^slug)
          |> select([u], u.id)
          |> Repo.one()
      )

    if is_nil(user_id) do
      {:error, {:not_found, :user_not_found, %{name: slug}}}
    else
      conn
      |> redirect(to: "/v1/users/#{user_id}")
    end
  end

  def get_relationship(conn, %{"user_id" => user_id}) do
    conn
    |> json_with_etag(
      Policy.transform(conn, User.Relationship.get(conn.assigns[:session].user[:id], user_id))
    )
  end

  def preview(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) do
      {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    else
      conn |> json_with_etag(User.preview(user))
    end
  end

  def search(conn, params) do
    if Policy.cannot?(conn, :search, conn.assigns[:session].user) do
      {:error, {:forbidden, :missing_permission}}
    else
      with {:ok, page} <- User.search(params) do
        # page = %{page | entries: Policy.transform(conn, page.entries)}
        conn |> json(page)
      end
    end
  end

  def inspect(conn, %{"user_id" => user_id, "type" => "search"}) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :inspect, user) do
      {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    else
      conn |> json_with_etag(Flirtual.Search.Document.encode(user))
    end
  end

  def inspect(_, _) do
    {:error, {:bad_request, :unknown_inspect_type}}
  end

  def list_moderation_events(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :read_moderation_events, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      types =
        ModerationEvent.visible_types(conn.assigns[:session].user) --
          ModerationEvent.anonymous_types()

      conn
      |> json_with_etag(
        ModerationEvent.list(user.id, types: types)
        |> ModerationEvent.with_related()
      )
    end
  end

  def update(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <-
             Users.update(user, params, required: split_to_atom_list(params["required"])) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def update_privacy_preferences(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    preferences = if user, do: %{user.preferences | user: user}

    if is_nil(user) or Policy.cannot?(conn, :update, user.profile) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, privacy} <- Users.update_privacy_preferences(preferences.privacy, params) do
        conn |> json(privacy)
      end
    end
  end

  def update_preferences(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    preferences = if user, do: %{user.preferences | user: user}

    if is_nil(user) or Policy.cannot?(conn, :update, user.profile) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, privacy} <- Users.update_preferences(preferences, params) do
        conn |> json(privacy)
      end
    end
  end

  def update_notifications_preferences(
        conn,
        %{"user_id" => user_id, "email" => email_preferences, "push" => push_preferences}
      ) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    preferences = if user, do: %{user.preferences | user: user}

    if is_nil(user) or Policy.cannot?(conn, :update, user.profile) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, email_notifications} <-
             Users.update_notification_preferences(
               preferences.email_notifications,
               email_preferences
             ),
           {:ok, push_notifications} <-
             Users.update_notification_preferences(
               preferences.push_notifications,
               push_preferences
             ) do
        conn |> json(%{"email" => email_notifications, "push" => push_notifications})
      end
    end
  end

  def update_password(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    token = get_session(conn, :token)

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- Users.update_password(user, params),
           {_, _} <- Session.delete_others(user_id: user.id, token: token) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def reset_password(conn, %{"email" => email}) do
    ip = get_conn_ip(conn)
    user = Users.get_by_email(email)

    with {:ok, _} <-
           ExRated.check_rate("reset_password:#{IpAddress.normalize(ip)}", @one_hour, 10),
         {:ok, _} <- Users.reset_password(user) do
      conn |> json(%{success: true})
    else
      {:error, _} -> {:error, {:unauthorized, :reset_password_rate_limit}}
    end
  end

  def confirm_reset_password(conn, params) do
    with {:ok, user} <- Users.confirm_reset_password(params),
         {_, _} <- Session.delete(user_id: user.id) do
      conn |> json(%{success: true})
    end
  end

  def update_email(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- Users.update_email(user, params) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def confirm_email(conn, params) do
    with {:ok, user} <- Users.confirm_update_email(params),
         {:ok, _} <- ObanWorkers.update_user(user.id, [:search_index, :listmonk, :talkjs]) do
      conn
      |> json(%{
        user_id: user.id,
        email: user.email
      })
    end
  end

  def resend_confirm_email(conn, _) do
    with {:ok, _} <- Users.deliver_email_confirmation(conn.assigns[:session].user) do
      conn |> put_status(:accepted) |> json(%{})
    end
  end

  def deactivate(conn, %{"user_id" => user_id}) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- Users.deactivate(user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def reactivate(conn, %{"user_id" => user_id}) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- Users.reactivate(user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def block(%{assigns: %{session: %{user_id: user_id}}}, %{"user_id" => user_id}),
    do: {:error, {:bad_request, :missing_permission, %{user_id: user_id}}}

  def block(conn, %{"user_id" => user_id}) do
    target = Users.get(user_id)

    if is_nil(target) or Policy.cannot?(conn, :read, target) do
      {:error, {:forbidden, :cannot_block_user, %{user_id: user_id}}}
    else
      options = [user: conn.assigns[:session].user, target: target]

      case Block.get(options) do
        nil ->
          with {:ok, item} <- Block.create(options) do
            conn |> json(item)
          end

        %Block{} ->
          {:error, {:bad_request, :profile_already_blocked, %{user_id: user_id}}}
      end
    end
  end

  def unblock(conn, %{"user_id" => user_id}) do
    target = Users.get(user_id)

    if is_nil(target) or Policy.cannot?(conn, :read, target) do
      {:error, {:forbidden, :cannot_unblock_user, %{user_id: user_id}}}
    else
      options = [user: conn.assigns[:session].user, target: target]

      case Block.get(options) do
        %Block{} = item ->
          with {:ok, item} <- Block.delete(item) do
            conn |> json(item)
          end

        nil ->
          {:error, {:bad_request, :profile_not_blocked, %{user_id: user_id}}}
      end
    end
  end

  defmodule Suspend do
    use Flirtual.EmbeddedSchema

    @optional [:retained_until]

    embedded_schema do
      field(:message, :string)

      field(:reason_id, :string)
      field(:reason, Flirtual.Entry, of: BanReason, virtual: true)

      field(:retained_until, :utc_datetime)
    end

    def changeset(value, _, _) do
      value
      |> validate_entry(:reason_id, BanReason)
      |> validate_length(:message, min: 8)
      |> validate_future(:retained_until)
    end
  end

  def suspend(%{assigns: %{session: %{user_id: user_id}}}, %{"user_id" => user_id}),
    do: {:error, {:bad_request, :missing_permission, %{user_id: user_id}}}

  def suspend(conn, %{"user_id" => user_id} = attrs) do
    user = Users.get(user_id)
    moderator = conn.assigns[:session].user

    with false <- is_nil(user) or Policy.cannot?(conn, :suspend, user),
         {:ok, attrs} <- Suspend.apply(attrs),
         false <- not is_nil(attrs.retained_until) and Policy.cannot?(conn, :retain, user),
         {:ok, user} <- suspend_and_retain(user, attrs, moderator) do
      conn |> json(Policy.transform(conn, user))
    else
      true -> {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
      error -> error
    end
  end

  defp suspend_and_retain(user, %{retained_until: nil} = attrs, moderator),
    do: User.suspend(user, attrs.reason, attrs.message, moderator)

  defp suspend_and_retain(user, attrs, moderator) do
    Repo.transaction(fn ->
      with {:ok, user} <- User.suspend(user, attrs.reason, attrs.message, moderator),
           {:ok, user} <- User.retain(user, attrs.retained_until, moderator) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def unsuspend(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :unsuspend, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.unsuspend(user, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def indef_shadowban(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :indef_shadowban, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.indef_shadowban(user, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def unindef_shadowban(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :unindef_shadowban, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.unindef_shadowban(user, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def payments_ban(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :payments_ban, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.payments_ban(user, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def payments_unban(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :payments_unban, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.payments_unban(user, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  defmodule Retain do
    use Flirtual.EmbeddedSchema

    embedded_schema do
      field(:until, :utc_datetime)
    end

    def changeset(value, _, _) do
      value
      |> validate_future(:until)
    end
  end

  def retain(conn, %{"user_id" => user_id} = attrs) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :retain, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, attrs} <- Retain.apply(attrs),
           {:ok, user} <- User.retain(user, attrs.until, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def release_retention(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :retain, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.release_retention(user, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def grant_promotional(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :manage_subscription, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      case Entitlement.grant_promotional(user) do
        {:ok, _} -> conn |> json(Policy.transform(conn, Users.get(user_id)))
        {:error, :existing_subscription} -> {:error, {:conflict, :existing_subscription}}
        {:error, reason} -> {:error, {:bad_request, reason}}
      end
    end
  end

  def revoke_promotional(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :manage_subscription, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      case Entitlement.revoke_promotional(user) do
        {:ok, _} -> conn |> json(Policy.transform(conn, Users.get(user_id)))
        {:error, :not_promotional} -> {:error, {:conflict, :not_promotional}}
        {:error, reason} -> {:error, {:bad_request, reason}}
      end
    end
  end

  defmodule Warn do
    use Flirtual.EmbeddedSchema

    embedded_schema do
      field(:message, :string)
      field(:shadowban, :boolean, default: false)

      field(:reason_id, :string)
      field(:reason, Flirtual.Entry, of: WarnReason, virtual: true)
    end

    def changeset(value, _, _) do
      value
      |> validate_entry(:reason_id, WarnReason)
      |> update_change(:message, &String.trim/1)
      |> validate_length(:message, min: 8, max: 10_000)
    end
  end

  def warn(%{assigns: %{session: %{user_id: user_id}}}, %{"user_id" => user_id}),
    do: {:error, {:bad_request, :missing_permission, %{user_id: user_id}}}

  def warn(conn, %{"user_id" => user_id} = attrs) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :warn, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, attrs} <- Warn.apply(attrs),
           {:ok, user} <-
             User.warn(
               user,
               attrs.reason,
               attrs.message,
               attrs.shadowban,
               conn.assigns[:session].user
             ) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def revoke_warn(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :warn, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <-
             User.revoke_warn(user, conn.assigns[:session].user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def acknowledge_warn(
        %{assigns: %{session: %{user_id: user_id}}} = conn,
        %{"user_id" => user_id}
      ) do
    with {:ok, user} <-
           User.acknowledge_warn(conn.assigns[:session].user) do
      conn |> json(Policy.transform(conn, user))
    end
  end

  def delete(conn, attrs) do
    user = conn.assigns[:session].user

    with {:ok, _} <- Users.delete(user, attrs) do
      conn |> json(%{deleted: true})
    end
  end

  defmodule Note do
    use Flirtual.EmbeddedSchema

    embedded_schema do
      field(:message, :string)
    end

    def changeset(value, _, _) do
      value
      |> validate_length(:message, min: 0, max: 10_000)
    end
  end

  def add_note(conn, %{"user_id" => user_id} = attrs) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :note, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, attrs} <- Note.apply(attrs),
           {:ok, user} <-
             User.add_note(user, attrs.message) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def remove_note(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    if is_nil(user) or Policy.cannot?(conn, :note, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <-
             User.remove_note(user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def add_tag(conn, %{"user_id" => user_id, "tag" => tag}) do
    user = Users.get(user_id)
    tag = to_atom(tag)

    if is_nil(user) or is_nil(tag) or Policy.cannot?(conn, :update_tags, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      User.add_tag(user_id, tag)
      user = Users.get(user_id)
      conn |> json(Policy.transform(conn, user))
    end
  end

  def remove_tag(conn, %{"user_id" => user_id, "tag" => tag}) do
    user = Users.get(user_id)
    tag = to_atom(tag)

    if is_nil(user) or is_nil(tag) or Policy.cannot?(conn, :update_tags, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      User.remove_tag(user_id, tag)
      user = Users.get(user_id)
      conn |> json(Policy.transform(conn, user))
    end
  end

  def add_push_token(conn, %{"user_id" => user_id, "type" => type, "token" => token}) do
    type = to_atom(type)

    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.add_push_token(user, type, token) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def reset_push_count(conn, %{"user_id" => user_id}) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.reset_push_count(user) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def update_rating_prompts(conn, %{"user_id" => user_id} = params) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- User.update_rating_prompts(user, params) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  defmodule AgeRange do
    use Flirtual.EmbeddedSchema

    @optional [:platform, :declaration, :age_lower, :age_upper]

    embedded_schema do
      field(:platform, :string)
      field(:declaration, :string)
      field(:age_lower, :integer)
      field(:age_upper, :integer)
    end

    @declarations ~w(self_declared guardian_declared estimated verified unknown)

    @self_declared ~w(SELF_DECLARED TIER_A)
    @guardian_declared ~w(GUARDIAN_DECLARED GUARDIAN_CHECKED_BY_OTHER_METHOD
                          GUARDIAN_GOVERNMENT_ID_CHECKED GUARDIAN_PAYMENT_CHECKED TIER_B)
    @estimated ~w(CHECKED_BY_OTHER_METHOD CONFIRMED GOVERNMENT_ID_CHECKED PAYMENT_CHECKED TIER_C)
    @verified ~w(TIER_D)

    def changeset(value, _, _) do
      value
      |> validate_inclusion(:platform, ["android", "apple"])
      |> update_change(:declaration, &normalize_declaration/1)
      |> validate_inclusion(:declaration, @declarations)
      |> validate_number(:age_lower, greater_than_or_equal_to: 0, less_than_or_equal_to: 120)
      |> validate_number(:age_upper, greater_than_or_equal_to: 0, less_than_or_equal_to: 120)
    end

    defp normalize_declaration(declaration) when declaration in @self_declared,
      do: "self_declared"

    defp normalize_declaration(declaration) when declaration in @guardian_declared,
      do: "guardian_declared"

    defp normalize_declaration(declaration) when declaration in @estimated,
      do: "estimated"

    defp normalize_declaration(declaration) when declaration in @verified,
      do: "verified"

    defp normalize_declaration(declaration) when declaration in @declarations,
      do: declaration

    defp normalize_declaration(declaration) do
      Logger.warning("Unrecognised age range declaration: #{inspect(declaration)}")
      "unknown"
    end
  end

  def age_range(
        %{assigns: %{session: %{user: %User{id: user_id} = user}}} = conn,
        %{"user_id" => user_id} = params
      ) do
    with {:ok, attrs} <- AgeRange.apply(params) do
      report = %{
        platform: attrs.platform,
        declaration: attrs.declaration,
        age_lower: attrs.age_lower,
        age_upper: attrs.age_upper,
        region: get_conn_region(conn)
      }

      AgeVerification.record_age_range(user, report)

      if is_integer(attrs.age_upper) and attrs.age_upper < 18 and
           not AgeVerification.passed?(user.id) do
        Users.autoban_underage(user, {:age_range, report})
      else
        conn |> send_resp(:no_content, "")
      end
    end
  end

  def age_range(_, %{"user_id" => user_id}),
    do: {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}

  def remove_news(conn, %{"user_id" => user_id, "news" => news}) when is_list(news) do
    user =
      if(conn.assigns[:session].user.id === user_id,
        do: conn.assigns[:session].user,
        else: Users.get(user_id)
      )

    if is_nil(user) or Policy.cannot?(conn, :update, user) do
      {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}
    else
      with {:ok, user} <- Users.remove_news(user, news) do
        conn |> json(Policy.transform(conn, user))
      end
    end
  end

  def admin_delete(conn, %{"user_id" => user_id}) do
    user = Users.get(user_id)

    cond do
      is_nil(user) or Policy.cannot?(conn, :delete, user) ->
        {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}

      User.retained?(user) ->
        {:error, {:conflict, :account_retained}}

      true ->
        moderator = conn.assigns[:session].user

        with {:ok, _} <- Users.admin_delete(user),
             {:ok, _} <- ModerationEvent.create(:deleted, %{user: user, moderator: moderator}) do
          Discord.deliver_webhook(:admin_deleted,
            user: user,
            moderator: moderator
          )

          conn |> json(%{deleted: true})
        end
    end
  end

  def get_current_user(conn, _) do
    conn |> json_with_etag(Policy.transform(conn, conn.assigns[:session].user))
  end

  def count(conn, _) do
    conn |> json(%{count: Users.count()})
  end
end
