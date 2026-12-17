defmodule Flirtual.Accounts.User do
  @moduledoc """
  A user as other users and moderators see them. Who may read a user is the read policy; which
  of their fields each viewer gets is a field policy, decided in the same query.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshAuthentication, AshRateLimiter]

  alias Flirtual.Accounts.{Changes, Passkey, Preferences}

  require Ash.Sort
  alias Flirtual.Accounts.Actions.StrategyAction

  alias Flirtual.Accounts.Validations.{
    BornAt,
    ConfirmsCurrentEmail,
    Email,
    EmailLogin,
    Human,
    Password
  }

  alias AshAuthentication.AddOn.Confirmation.ConfirmChange
  alias AshAuthentication.GenerateTokenChange

  alias AshAuthentication.Strategy.Password.{
    HashPasswordChange,
    RequestPasswordReset,
    ResetTokenValidation
  }

  alias Flirtual.Billing.Entitlement
  alias Flirtual.Checks
  alias Flirtual.Data.DeleteReason
  alias Flirtual.Connections.Connection
  alias Flirtual.Matchmaking.{Block, LikesAndPasses}
  alias Flirtual.Profiles.Profile

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Validations.ActsOn

  alias Flirtual.Accounts.User.Computed

  # Sent as an unused account nears deletion; coming back forgets them.
  @reminder_tags [:reminder_670, :reminder_700, :reminder_723]
  @regions_kept 10

  @tags [
          :admin,
          :moderator,
          :beta_tester,
          :debugger,
          :verified,
          :legacy_vrlfp,
          :official,
          :review,
          :dob_locked
        ] ++ @reminder_tags

  @doc "Every tag a user can carry."
  def tags, do: @tags

  @doc "The tags marking which deletion reminders an unused account was sent."
  def reminder_tags, do: @reminder_tags

  @actor_load [:premium, :entitlements, :preferences]

  @doc "What policies read of an actor besides its attributes, loaded wherever a user becomes one."
  def actor_load, do: @actor_load

  @doc "Whether the account is kept (`retainUser`) until a date still to come."
  def retained?(%{retained_until: %DateTime{} = until}),
    do: DateTime.after?(until, DateTime.utc_now())

  def retained?(_user), do: false

  @doc "The user's profile in the app."
  def url(user), do: Flirtual.Brand.frontend_url("/" <> user.id)

  rest do
    load [
      :has_password,
      :age,
      :active_at,
      :talkjs_id,
      :talkjs_token,
      :ban,
      :age_verifications,
      :last_login_at,
      :last_login_ip,
      :last_login_method,
      :match_count,
      :blocked_by_count,
      :premium
    ]

    includes profile: [:images, :prompts, :preferences, :custom_weights, :advanced_filters],
             preferences: [:email_notifications, :push_notifications, :privacy],
             entitlements: [],
             connections: [],
             passkeys: []
  end

  postgres do
    table "users"
    repo Flirtual.Repo

    migration_types status: {:varchar, 255},
                    tags: {:array, :citext},
                    email: :citext,
                    previous_email: :citext,
                    username: :citext,
                    stripe_id: :citext,
                    chargebee_id: :citext,
                    apns_tokens: {:array, {:varchar, 255}},
                    fcm_tokens: {:array, {:varchar, 255}},
                    news: {:array, {:varchar, 255}},
                    push_count: :integer,
                    rating_prompts: :integer,
                    listmonk_id: :integer,
                    likes_count: :integer,
                    passes_count: :integer,
                    password_hash: {:varchar, 255}

    migration_defaults status: ~S("registered"),
                       tags: "[]",
                       apns_tokens: "[]",
                       fcm_tokens: "[]",
                       platforms: "[]",
                       regions: "[]",
                       news: "[]",
                       push_count: "0",
                       rating_prompts: "0",
                       likes_count: "0",
                       passes_count: "0"

    check_constraints do
      check_constraint :warn_shadowbanned_at, "warn_shadowbanned_at_requires_warning",
        check: "warn_shadowbanned_at IS NULL OR moderator_message IS NOT NULL"
    end

    custom_indexes do
      index [:chargebee_id]
    end
  end

  field_policies do
    # AshAuthentication reads and writes as nobody, and needs the email it signs in and confirms.
    field_policy_bypass :*, AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    field_policy [:status, :tags, :age, :active_at, :talkjs_id] do
      authorize_if always()
    end

    field_policy [
      :talkjs_signature,
      :apns_tokens,
      :fcm_tokens,
      :push_count,
      :rating_prompts,
      :news,
      :updated_at,
      :talkjs_token,
      :has_password,
      :ban
    ] do
      description "the user"
      authorize_if expr(id == ^actor(:id))
    end

    field_policy [
      :email,
      :phone_number,
      :phone_confirmed_at,
      :moderator_message,
      :deactivated_at,
      :email_confirmed_at,
      :created_at,
      :tns_discord_in_biography,
      :platforms,
      :born_at,
      :premium,
      :exact_active_at
    ] do
      description "the user and moderators"
      authorize_if {Checks.SelfOrModerator, owner: :id}
    end

    field_policy [
      :moderator_note,
      :auto_shadowbanned_at,
      :indef_shadowbanned_at,
      :warn_shadowbanned_at,
      :payments_banned_at,
      :banned_at,
      :age_verifications,
      :last_login_at,
      :last_login_ip,
      :last_login_method,
      :match_count,
      :blocked_by_count,
      :regions
    ] do
      description "moderators"
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    field_policy :revenuecat_id do
      description "the user and admins"
      authorize_if expr(id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    field_policy [
      :previous_email,
      :previous_phone_number,
      :chargebee_id,
      :stripe_id,
      :retained_until,
      :deleted_at
    ] do
      description "admins"
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end
  end

  # A session lasts a year at most, and ends sooner when it goes unused for 45 days
  # (`Flirtual.Accounts.Sessions`).
  authentication do
    session_identifier(:jti)

    tokens do
      enabled?(true)
      token_resource(Flirtual.Accounts.Token)
      store_all_tokens?(true)
      require_token_presence_for_authentication?(true)
      token_lifetime({365, :days})
      signing_secret(Flirtual.Accounts.Secrets)
    end

    # Signing in with a password is `sign_in_with_password`, which checks where it's from.
    strategies do
      password :password do
        identity_field(:email)
        hashed_password_field(:password_hash)
        hash_provider(Flirtual.Accounts.PasswordHash)
        confirmation_required?(false)
        registration_enabled?(false)
        sign_in_enabled?(false)
        sign_in_tokens_enabled?(false)

        resettable do
          token_lifetime({1, :hours})
          request_password_reset_action_name(:request_password_reset)
          password_reset_action_name(:reset_password)
          sender(Flirtual.Accounts.Senders.ResetPassword)
        end
      end

      # Links are only minted into deletion reminders, which may be read weeks later.
      magic_link :magic_link do
        identity_field(:email)
        registration_enabled?(false)
        require_interaction?(true)
        token_lifetime({30, :days})
        sender(Flirtual.Accounts.Senders.MagicLink)
      end

      # Challenges travel as tokens (`Flirtual.Accounts.PasskeyChallenge`), not in the session,
      # and adding one is the passkey's own `create`.
      webauthn :passkey do
        credential_resource(Flirtual.Accounts.Passkey)
        credentials_relationship_name(:passkeys)
        identity_field(:email)
        rp_id({Flirtual.Accounts.Secrets, []})
        rp_name({Flirtual.Accounts.Secrets, []})
        origin({Flirtual.Accounts.Secrets, []})
        registration_enabled?(false)
        verify_enabled?(false)
      end

      # Texts a code to sign in with; a number with no account gets one, set up on sign-in
      # (`sign_in_with_phone`), but only `sign_in_with_phone_code` asks for that.
      otp :phone do
        identity_field(:phone_number)
        registration_enabled?(true)
        brute_force_strategy(:rate_limit)
        otp_lifetime({15, :minutes})
        otp_length(6)
        otp_characters(:digits_only)
        otp_generator(Flirtual.Accounts.PhoneCode)
        sender(Flirtual.Accounts.Senders.PhoneCode)
      end
    end

    add_ons do
      # An email change takes effect at once, unconfirmed (`update_email`), as it always has.
      confirmation :confirm_email do
        monitor_fields([:email])
        confirmed_at_field(:email_confirmed_at)
        confirm_action_name(:confirm_email)
        confirm_on_create?(false)
        confirm_on_update?(false)
        inhibit_updates?(false)
        require_interaction?(true)
        token_lifetime({1, :hours})
        sender(Flirtual.Accounts.Senders.ConfirmEmail)
      end
    end
  end

  rate_limit do
    backend(Flirtual.RateLimiter)

    action :request_phone,
      limit: 5,
      per: :timer.hours(1),
      key: &Flirtual.RateLimiter.per_phone_number/2

    action :sign_in_with_phone,
      limit: 10,
      per: :timer.hours(12),
      key: &Flirtual.RateLimiter.per_phone_number/2
  end

  actions do
    defaults [:read]

    read :by_reference do
      description "The user an id names."
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
      get? true
      prepare {Flirtual.Accounts.Preparations.FilterByReference, argument: :user_id}
    end

    read :actor do
      description "The user, with what policies read of them as an actor (`actor_load/0`)."
      get_by [:id]
      prepare build(load: @actor_load)
    end

    read :by_login do
      description "The user a username or email names; a username wins over someone's email."
      get? true
      argument :login, :string, allow_nil?: false
      filter expr((username == ^arg(:login) or email == ^arg(:login)) and is_nil(deleted_at))

      prepare fn query, _context ->
        login = Ash.Query.get_argument(query, :login)

        query
        |> Ash.Query.sort([{Ash.Sort.expr_sort(username == ^login, :boolean), :desc_nils_last}])
        |> Ash.Query.limit(1)
      end
    end

    update :rehash_password do
      description "Stores a password still hashed with bcrypt again as Argon2id, once verified."
      argument :password, :string, allow_nil?: false, sensitive?: true
      require_atomic? false
      change Changes.RehashPassword
    end

    update :update_email do
      description "Changes the user's email, which they then confirm from the link sent to it."
      require_atomic? false

      argument :email, :string, allow_nil?: false
      # Kept when blank, so a form that sends one empty is refused rather than skipped.
      argument :email_confirmation, :string, constraints: [allow_empty?: true]
      argument :current_password, :string, sensitive?: true

      validate {Password, rule: :current}
      validate {Email, rule: :format}
      validate {Email, rule: :confirmed}
      validate {Email, rule: :changed}
      validate {Email, rule: :allowed}
      validate {Email, rule: :available}, only_when_valid?: true

      change atomic_update(:previous_email, expr(email))
      change set_attribute(:email, arg(:email))
      change set_attribute(:email_confirmed_at, nil)
      change Changes.RecordEmailHash
      change {Flirtual.Changes.RecomputeVisibility, owner: :id}
      change {Changes.SendEmail, email: :confirm_email}
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    update :update_password do
      description "Sets the user's password, signing them out everywhere else."
      require_atomic? false

      argument :password, :string, allow_nil?: false, sensitive?: true
      argument :password_confirmation, :string, allow_nil?: false, sensitive?: true
      argument :current_password, :string, sensitive?: true

      validate {Password, rule: :current}
      validate {Password, rule: :length}
      validate {Password, rule: :confirmed}
      validate {Password, rule: :changed}
      validate {Password, rule: :not_leaked}, only_when_valid?: true

      change Changes.HashPassword
      change {Changes.SendEmail, email: :password_changed}
      change Changes.EndOtherSessions
    end

    update :update do
      description """
      Changes the user's birthday, and whether their Discord is in their biography.
      A birthday that makes them under 18 bans them, and answers `banned_underage`.
      """

      require_atomic? false
      accept [:born_at, :tns_discord_in_biography]

      argument :required, {:array, :atom} do
        description "Fields the form requires, which must have a value afterwards."
        default []
        constraints items: [one_of: [:born_at, :tns_discord_in_biography]]
      end

      validate Flirtual.Validations.Required
      validate BornAt

      change Changes.BanOrFlagUnderage
      change {Flirtual.Changes.RecomputeVisibility, owner: :id}
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :id]
    end

    update :add_push_token do
      description "Lets a device the user signed in on receive their push notifications."

      argument :type, :atom, allow_nil?: false, constraints: [one_of: [:apns, :fcm]]
      argument :token, :string, allow_nil?: false, sensitive?: true

      change Changes.AddPushToken
    end

    update :reset_push_count do
      description "Clears the badge count the user's devices show, once they've caught up."
      change set_attribute(:push_count, 0)
    end

    update :recompute_status do
      description "Sets the user's status to what their account and profile call for now."
      require_atomic? false
      change Changes.RecomputeStatus
    end

    update :record_discord_listing do
      description "Records whether the user's profile names their Discord, for trust and safety."
      argument :listed, :boolean, allow_nil?: false
      require_atomic? false

      change fn changeset, _context ->
        listed_at =
          if Ash.Changeset.get_argument(changeset, :listed),
            do: DateTime.truncate(DateTime.utc_now(), :second)

        Ash.Changeset.force_change_attribute(changeset, :tns_discord_in_biography, listed_at)
      end
    end

    update :record_listmonk_subscriber do
      description "Remembers which Listmonk subscriber holds the user, or that none does."
      accept [:listmonk_id]
    end

    update :record_deletion_reminder do
      description "Marks which deletion reminder an unused account was sent, the only one it keeps."
      argument :tag, :atom, allow_nil?: false, constraints: [one_of: @reminder_tags]

      change atomic_update(
               :tags,
               expr(
                 fragment(
                   "array_append(array(select tag from unnest(?::citext[]) tag where not tag = any(?::citext[])), ?)",
                   tags,
                   ^Enum.map(@reminder_tags, &to_string/1),
                   type(^arg(:tag), :string)
                 )
               ),
               cast_atomic?: false
             )
    end

    update :count_like do
      description "Counts a like the user sent."
      change atomic_update(:likes_count, expr(likes_count + 1))
    end

    update :count_pass do
      description "Counts a pass the user made."
      change atomic_update(:passes_count, expr(passes_count + 1))
    end

    update :count_push do
      description "Counts one more notification toward the badge their devices show."
      change atomic_update(:push_count, expr(push_count + 1))
    end

    update :remove_push_token do
      description "Stops sending to a device whose push service no longer takes its token."

      argument :type, :atom, allow_nil?: false, constraints: [one_of: [:apns, :fcm]]
      argument :token, :string, allow_nil?: false, sensitive?: true

      change Changes.RemovePushToken
    end

    update :update_rating_prompts do
      description "Records how many times the user has been asked to rate the app."
      accept [:rating_prompts]
    end

    update :add_news do
      description "Announces news to the user, once; run by staff, never by the user."
      argument :news, :string, allow_nil?: false

      change atomic_update(
               :news,
               expr(
                 fragment(
                   "case when ? = any(?) then ? else array_append(?, ?) end",
                   ^arg(:news),
                   news,
                   news,
                   news,
                   ^arg(:news)
                 )
               ),
               cast_atomic?: false
             )
    end

    update :dismiss_news do
      description "Dismisses announcements the user has seen."
      argument :news, {:array, :string}, allow_nil?: false

      # In one statement, so news added meanwhile (`Accounts.add_news/2`) stays.
      change atomic_update(
               :news,
               expr(
                 fragment(
                   "array(select item from unnest(?) with ordinality as news(item, position) where not item = any(?) order by position)",
                   news,
                   ^arg(:news)
                 )
               ),
               cast_atomic?: false
             )
    end

    update :deactivate do
      description "Hides the user from everyone until they reactivate."
      require_atomic? false

      change set_attribute(:deactivated_at, &DateTime.utc_now/0) do
        where attribute_equals(:deactivated_at, nil)
      end

      change {Flirtual.Changes.RecomputeVisibility, owner: :id}
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    update :reactivate do
      description "Shows a deactivated user again."
      change set_attribute(:deactivated_at, nil)
      change {Flirtual.Changes.RecomputeVisibility, owner: :id}
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :id]
    end

    action :request_password_reset do
      description "Emails a link that resets the password to the user with this email, if any."
      argument :email, :string, allow_nil?: false

      prepare {AshRateLimiter.Preparation,
               limit: 10, per: :timer.hours(1), key: &Flirtual.RateLimiter.per_ip/2}

      run {RequestPasswordReset, action: :get_by_email}
    end

    update :reset_password do
      description "Sets a new password from a reset link, signing the user out everywhere else."
      require_atomic? false
      accept []

      argument :reset_token, :string, allow_nil?: false, sensitive?: true
      argument :password, :string, allow_nil?: false, sensitive?: true
      argument :password_confirmation, :string, allow_nil?: false, sensitive?: true
      metadata :token, :string, allow_nil?: false

      validate ResetTokenValidation
      validate {Password, rule: :length}
      validate {Password, rule: :confirmed}
      validate {Password, rule: :not_leaked}, only_when_valid?: true

      change HashPasswordChange
      change {Changes.SendEmail, email: :password_changed}
      change Changes.EndOtherSessions
      change Changes.UntrustLogins
      change GenerateTokenChange
    end

    action :reset_password_with_token, :struct do
      description "Sets a new password from a reset link's token, and signs the user in."
      constraints instance_of: __MODULE__

      argument :token, :string, allow_nil?: false, sensitive?: true
      argument :password, :string, allow_nil?: false, sensitive?: true
      argument :password_confirmation, :string, allow_nil?: false, sensitive?: true

      run {StrategyAction,
           strategy: :password,
           phase: :reset,
           params: [
             token: :reset_token,
             password: :password,
             password_confirmation: :password_confirmation
           ]}
    end

    action :redeem_magic_link, :struct do
      description "Signs in with the token from a magic link."
      constraints instance_of: __MODULE__

      argument :token, :string, allow_nil?: false, sensitive?: true

      run {StrategyAction, strategy: :magic_link, phase: :sign_in, params: [token: :token]}
    end

    action :sign_in_with_passkey, :struct do
      description """
      Signs in with a passkey's answer to `passkeySignInOptions`, its binary fields in
      base64url.
      """

      constraints instance_of: __MODULE__

      argument :challenge, :string, allow_nil?: false, sensitive?: true
      argument :raw_id, :string, allow_nil?: false
      argument :authenticator_data, :string, allow_nil?: false
      argument :signature, :string, allow_nil?: false
      argument :client_data_json, :string, allow_nil?: false
      argument :device_id, :string

      run Flirtual.Accounts.Actions.SignInWithPasskey
    end

    action :sign_in_with_password, :union do
      description """
      Signs in with a username or email and a password. From somewhere the account hasn't
      signed in from, it emails a code instead, and answers with the sign-in to finish with it
      (`verifySignIn`).
      """

      constraints types: [
                    user: [type: :struct, constraints: [instance_of: __MODULE__]],
                    verification: [
                      type: :map,
                      constraints: [
                        fields: [
                          login_id: [type: LegacyShortUUID, allow_nil?: false],
                          email: [
                            type: :string,
                            allow_nil?: false,
                            description: "Where the code was sent."
                          ]
                        ]
                      ]
                    ]
                  ]

      argument :login, :string, allow_nil?: false, description: "A username or email."
      argument :password, :string, allow_nil?: false, sensitive?: true
      argument :captcha, :string, allow_nil?: false, sensitive?: true
      argument :device_id, :string

      run Flirtual.Accounts.Actions.SignInWithPassword
    end

    action :sign_in_with_provider, :struct do
      description """
      Signs in with the id token a native sign-in SDK gave, as whoever its account is linked to.
      With `signup`, an account linked to nobody makes them one, as `connection_no_account`
      otherwise refuses it.
      """

      constraints instance_of: __MODULE__

      argument :provider, :atom, allow_nil?: false, constraints: [one_of: [:apple, :google]]

      argument :id_token, :string,
        allow_nil?: false,
        sensitive?: true,
        description: "What the native sign-in SDK gave."

      argument :authorization_code, :string,
        sensitive?: true,
        description: "Apple's, beside the id token: kept to revoke the link later."

      argument :device_id, :string
      argument :signup, :boolean, allow_nil?: false, default: false

      argument :notifications, :boolean,
        allow_nil?: false,
        default: false,
        description: "Whether to send someone signing up the newsletter."

      run Flirtual.Accounts.Actions.SignInWithProvider
    end

    action :verify_sign_in, :struct do
      description "Finishes a password sign-in with the code emailed for it, and signs in."
      constraints instance_of: __MODULE__

      argument :login_id, LegacyShortUUID, allow_nil?: false
      argument :code, :string, allow_nil?: false, sensitive?: true

      run Flirtual.Accounts.Actions.VerifySignIn
    end

    action :resend_sign_in_code do
      description "Emails a new code for a password sign-in waiting on one."
      argument :login_id, LegacyShortUUID, allow_nil?: false
      run Flirtual.Accounts.Actions.ResendSignInCode
    end

    action :impersonate, :struct do
      description "Signs an admin in as someone else, to see the app as they do."
      constraints instance_of: __MODULE__

      argument :user_id, LegacyShortUUID, allow_nil?: false

      run Flirtual.Accounts.Actions.Impersonate
    end

    create :sign_in_with_phone do
      description "The phone strategy's sign-in: checks the code, and makes the account if there's none."
      upsert? true
      upsert_identity :phone_number
      upsert_fields [:phone_number]

      argument :phone_number, :string, allow_nil?: false
      argument :otp, :string, allow_nil?: false, sensitive?: true
      metadata :token, :string, allow_nil?: false

      change AshAuthentication.Strategy.Otp.SignInChange
      change Changes.SetUpIfInserted
    end

    action :send_phone_code, :map do
      description "Texts a code to sign in with to a mobile number, for someone who passed Turnstile."

      constraints fields: [phone_number: [type: :string, allow_nil?: false]]

      argument :phone_number, :string, allow_nil?: false
      argument :captcha, :string, allow_nil?: false, sensitive?: true

      prepare {AshRateLimiter.Preparation,
               limit: 5, per: :timer.hours(1), key: &Flirtual.RateLimiter.per_ip/2}

      run Flirtual.Accounts.Actions.SendPhoneCode
    end

    action :sign_in_with_phone_code, :struct do
      description """
      Signs in with a texted code. A number with no account gets one only with `signup`;
      otherwise it's refused as `phone_not_registered`.
      """

      constraints instance_of: __MODULE__

      argument :phone_number, :string, allow_nil?: false
      argument :code, :string, allow_nil?: false, sensitive?: true
      argument :signup, :boolean, allow_nil?: false, default: false
      argument :device_id, :string

      prepare {AshRateLimiter.Preparation,
               limit: 10, per: :timer.hours(12), key: &Flirtual.RateLimiter.per_phone_number/2}

      run Flirtual.Accounts.Actions.SignInWithPhoneCode
    end

    action :passkey_sign_in_options, :map do
      description """
      The options to sign in with a passkey (`navigator.credentials.get`), as WebAuthn's
      `PublicKeyCredentialRequestOptionsJSON`, and the challenge token to answer with.
      """

      constraints fields: [
                    challenge: [type: :string, allow_nil?: false],
                    options: [type: :map, allow_nil?: false]
                  ]

      run Flirtual.Accounts.Actions.PasskeySignInOptions
    end

    update :confirm_email do
      description "Confirms the email a link was sent to, while it is still the user's."
      require_atomic? false
      accept [:email]

      argument :confirm, :string, allow_nil?: false, sensitive?: true
      metadata :token, :string, allow_nil?: false

      validate ConfirmsCurrentEmail
      change ConfirmChange
      change {Flirtual.Changes.RecomputeVisibility, owner: :id}
      change {Changes.SendEmail, email: :email_changed}
      change Changes.FlagNewEmailDomain
      change GenerateTokenChange
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    action :confirm_email_with_token, :struct do
      description "Confirms an email from the token its confirmation link carries, and signs in."
      constraints instance_of: __MODULE__

      argument :token, :string, allow_nil?: false, sensitive?: true

      run {StrategyAction, strategy: :confirm_email, phase: :confirm, params: [token: :confirm]}
    end

    action :send_email_confirmation do
      description "Emails the user a new link to confirm their email."

      prepare {AshRateLimiter.Preparation,
               limit: 5, per: :timer.hours(1), key: &Flirtual.RateLimiter.per_actor/2}

      run fn _input, context ->
        with {:ok, _} <- Flirtual.Accounts.Senders.ConfirmEmail.deliver(context.actor), do: :ok
      end
    end

    action :feedback, :map do
      description "What the feedback bot shows of a visible user: their bio and first image."

      constraints fields: [
                    bio: [type: :string],
                    image_count: [type: :integer, allow_nil?: false],
                    image_url: [type: :string, allow_nil?: false]
                  ]

      argument :profile_id, Flirtual.Profiles.ProfileReference, allow_nil?: false

      run Flirtual.Accounts.Actions.Feedback
    end

    action :relationship, :map do
      description "Where the signed-in user stands with another."

      constraints fields: [
                    blocked: [type: :boolean, allow_nil?: false],
                    matched: [type: :boolean, allow_nil?: false],
                    conversation_id: [type: :string],
                    type: [type: :atom, constraints: [one_of: [:like, :pass]]],
                    kind: [type: Flirtual.Matchmaking.Kind],
                    liked_me: [
                      type: Flirtual.Matchmaking.Kind,
                      description:
                        "How they liked the signed-in user; only told to Premium users."
                    ],
                    prefers_my_gender: [type: :boolean],
                    time_diff: [
                      type: :integer,
                      description: "Their offset from the signed-in user's timezone, in seconds."
                    ],
                    distance: [type: :string]
                  ]

      argument :user_id, LegacyShortUUID, allow_nil?: false

      run Flirtual.Accounts.Actions.Relationship
    end

    update :set_up do
      description "Sets up the account phone sign-in just made; it runs this, nobody else."
      require_atomic? false

      change Changes.SetUp
      change set_attribute(:phone_confirmed_at, &DateTime.utc_now/0)
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    create :sign_up do
      description """
      Makes an account with an email and password, and signs in to it. Three accounts an hour
      are made from each network.
      """

      argument :email, :string, allow_nil?: false
      argument :password, :string, allow_nil?: false, sensitive?: true

      argument :service_agreement, :boolean,
        allow_nil?: false,
        description: "That they accept the terms of service and privacy policy; must be true."

      argument :notifications, :boolean,
        allow_nil?: false,
        description: "Whether to send them the newsletter."

      argument :captcha, :string, allow_nil?: false, sensitive?: true

      argument :url, :string,
        description: "Hidden from people, so only a bot fills it in; flags the account if set."

      metadata :token, :string, allow_nil?: false

      validate EmailLogin
      validate Human
      validate argument_equals(:service_agreement, true), message: "must be accepted"
      validate {Email, rule: :format}
      validate {Email, rule: :allowed}
      validate {Email, rule: :available}, only_when_valid?: true
      validate {Password, rule: :length}
      validate {Password, rule: :not_leaked}, only_when_valid?: true

      change Changes.LimitSignUps
      change set_attribute(:email, arg(:email))
      change Changes.HashPassword
      change Changes.SetUp
      change Changes.FlagHoneypot
      change {Changes.SendEmail, email: :confirm_email}
      change {GenerateTokenChange, strategy_name: :password}
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    create :sign_up_with_connection do
      description """
      Makes an account for someone signing up with a connection, with the email it gave, which
      counts as confirmed; without one, they're asked for it later. Signing in to it is the
      caller's.
      """

      argument :email, :string
      argument :notifications, :boolean, allow_nil?: false, default: false

      validate {Email, rule: :allowed}
      validate {Email, rule: :available}

      change set_attribute(:email, arg(:email))

      change set_attribute(:email_confirmed_at, &DateTime.utc_now/0) do
        where present(:email)
      end

      change Changes.SetUp
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    destroy :destroy do
      description """
      Deletes an account: the user's own, saying why they're leaving and confirming their
      password, or someone's as an admin, which is recorded. Account pruning deletes without an
      actor. A banned account's image hashes outlive it, and its moderation history stays.
      """

      require_atomic? false

      argument :reason, :string,
        description: "Why they're leaving, for their own account: a `delete-reasons` id."

      argument :comment, :string,
        default: "",
        constraints: [max_length: 1_000, allow_empty?: true]

      argument :current_password, :string, sensitive?: true

      validate present(:reason), where: [{ActsOn, whose: :own}]
      validate {Flirtual.Moderation.Validations.Entry, argument: :reason, of: DeleteReason}
      validate {Password, rule: :current}, where: [{ActsOn, whose: :own}]

      validate Flirtual.Accounts.Validations.NotRetained
      change set_context(%{data_layer: %{repo_opts: [timeout: :timer.minutes(2)]}})
      change Changes.DeleteAccount
      change Changes.RecordExitSurvey, where: [{ActsOn, whose: :own}]
      change Changes.RecordRemoval, where: [{ActsOn, whose: :others}]
      # From the data, not the record: field policies hide its store ids from its own user.
      emit Flirtual.Accounts.Signals, :user_deleted,
        fields: [user_id: :id],
        values: [
          email: previous(:email),
          listmonk_id: previous(:listmonk_id),
          chargebee_id: previous(:chargebee_id),
          revenuecat_id: previous(:revenuecat_id)
        ]

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    action :delete do
      description """
      Deletes an account, as `destroy` does. A retained account (`retainUser`) its own user
      deletes is only hidden from everyone and signed out (`defer_deletion`) until its
      retention ends; an admin can't delete one at all, and is refused `account_retained`.
      """

      argument :user_id, LegacyShortUUID, allow_nil?: false

      argument :reason, :string,
        description: "Why they're leaving, for their own account: a `delete-reasons` id."

      argument :comment, :string,
        default: "",
        constraints: [max_length: 1_000, allow_empty?: true]

      argument :current_password, :string, sensitive?: true

      run Flirtual.Accounts.Actions.Delete
    end

    update :defer_deletion do
      description """
      Deletes a retained account as far as anyone can tell, keeping it until its retention ends,
      when pruning erases it: hidden and signed out, its connections' grants revoked, its email
      and phone number set aside for a new account, and its subscriptions cancelled. Its own
      user, saying why they're leaving, or pruning, without an actor.
      """

      require_atomic? false
      accept []

      argument :reason, :string

      argument :comment, :string,
        default: "",
        constraints: [max_length: 1_000, allow_empty?: true]

      argument :current_password, :string, sensitive?: true

      validate attribute_equals(:deleted_at, nil), message: "is already deleted"
      validate present(:reason), where: [{ActsOn, whose: :own}]
      validate {Flirtual.Moderation.Validations.Entry, argument: :reason, of: DeleteReason}
      validate {Password, rule: :current}, where: [{ActsOn, whose: :own}]

      change Changes.DeferDeletion
      change Changes.RecomputeStatus
      change Changes.RecordExitSurvey, where: [{ActsOn, whose: :own}]

      emit Flirtual.Accounts.Signals, :user_deletion_deferred,
        fields: [user_id: :id],
        values: [
          chargebee_id: previous(:chargebee_id),
          revenuecat_id: previous(:revenuecat_id)
        ]

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :id]
    end

    action :user_changed do
      description """
      Tells listeners that something about a user that other areas keep a copy of has changed,
      for code outside Ash; an action emits `user_changed` itself. Called without authorization.
      """

      argument :user_id, LegacyShortUUID, allow_nil?: false
      emit Flirtual.Accounts.Signals, :user_changed
      run fn _input, _context -> :ok end
    end

    update :return do
      description """
      Marks the user active now, after an hour or more away, and forgets the deletion reminders
      they were sent. Only their last-active time moved, so only what reads it listens. Called
      by session upkeep, without authorization.
      """

      accept []
      require_atomic? false

      change fn changeset, _context ->
        Ash.Changeset.force_change_attributes(changeset, %{
          exact_active_at: DateTime.utc_now(:second),
          tags: Enum.reject(changeset.data.tags, &(&1 in @reminder_tags))
        })
      end

      emit Flirtual.Accounts.Signals, :user_returned, fields: [user_id: :id]
    end

    update :clear_regions do
      description "Empties `regions`, so a password sign-in from one of them needs a code again."
      change set_attribute(:regions, [])
    end

    update :record_platform do
      description """
      Puts `platform` first in `platforms`, removing any earlier entry. Called after a successful
      sign-in, without authorization.
      """

      argument :platform, :string, allow_nil?: false

      change atomic_update(
               :platforms,
               expr(
                 fragment(
                   "array_prepend(?::text, array_remove(?, ?::text))",
                   ^arg(:platform),
                   platforms,
                   ^arg(:platform)
                 )
               ),
               cast_atomic?: false
             )
    end

    update :record_region do
      description """
      Puts `region` first in `regions`, removing any earlier entry and keeping the last
      #{@regions_kept}. Called by session upkeep, without authorization.
      """

      argument :region, :string, allow_nil?: false

      change atomic_update(
               :regions,
               expr(
                 fragment(
                   "(array_prepend(?::text, array_remove(?, ?::text)))[1:?]",
                   ^arg(:region),
                   regions,
                   ^arg(:region),
                   ^@regions_kept
                 )
               ),
               cast_atomic?: false
             )
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    # A banned user still reads themselves, as the page that tells them why does.
    policy action_type(:read) do
      authorize_if expr(id == ^actor(:id))
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if {Checks.ActorHasTag, tag: :moderator}
      authorize_if expr(status == :visible and not exists(blocks, target_id == ^actor(:id)))
    end

    policy action([
             :request_password_reset,
             :reset_password_with_token,
             :redeem_magic_link,
             :passkey_sign_in_options,
             :sign_in_with_passkey,
             :send_phone_code,
             :sign_in_with_phone_code,
             :confirm_email_with_token,
             :sign_in_with_password,
             :sign_in_with_provider,
             :verify_sign_in,
             :resend_sign_in_code
           ]) do
      description "anyone: a password, a link's token, a passkey, a code, or nothing at all, is what they act on"
      authorize_if always()
    end

    policy action(:sign_up) do
      description "anyone not signed in"
      forbid_if actor_present()
      authorize_if always()
    end

    policy action(:set_up) do
      description "only phone sign-in itself, for the account it just made"
      forbid_if always()
    end

    policy action(:destroy) do
      description "the user, banned or not, and admins"
      authorize_if expr(id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    policy action(:delete) do
      description "a signed-in user; `destroy` and `defer_deletion` decide whose account"
      authorize_if actor_present()
    end

    policy action(:defer_deletion) do
      description "the user, banned or not, and pruning"
      authorize_if expr(id == ^actor(:id))
      authorize_if AshOban.Checks.AshObanInteraction
    end

    policy action(:impersonate) do
      description "an admin"
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    policy action(:feedback) do
      description "the feedback bot"
      authorize_if Checks.FeedbackBot
    end

    policy action(:relationship) do
      description "a signed-in user, about anyone"
      authorize_if actor_present()
    end

    policy action(:send_email_confirmation) do
      description "a signed-in user"
      authorize_if actor_present()
    end

    policy action([
             :update,
             :add_push_token,
             :reset_push_count,
             :update_rating_prompts,
             :dismiss_news,
             :update_email,
             :update_password,
             :deactivate,
             :reactivate
           ]) do
      description "the user, unless banned"
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if expr(id == ^actor(:id))
    end

    policy action([
             :request_phone,
             :request_magic_link,
             :rehash_password,
             :recompute_status,
             :record_discord_listing,
             :record_listmonk_subscriber,
             :record_deletion_reminder,
             :count_like,
             :count_pass,
             :count_push,
             :remove_push_token,
             :add_news,
             :reset_password,
             :sign_in_with_phone,
             :confirm_email,
             :sign_up_with_connection,
             :user_changed,
             :return,
             :record_platform,
             :clear_regions,
             :record_region
           ]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Ash.UUID.generate/0,
      public?: true

    attribute :status, :atom,
      constraints: [one_of: [:visible, :finished_profile, :onboarded, :registered]],
      allow_nil?: false,
      default: :registered,
      public?: true

    attribute :tags, {:array, :atom},
      constraints: [items: [one_of: @tags]],
      allow_nil?: false,
      default: [],
      public?: true

    for field <- [
          :email,
          :previous_email,
          :phone_number,
          :previous_phone_number,
          :talkjs_signature,
          :stripe_id,
          :chargebee_id,
          :moderator_message,
          :moderator_note
        ] do
      attribute field, :string, public?: true
    end

    for field <- [:apns_tokens, :fcm_tokens, :platforms, :news] do
      attribute field, {:array, :string}, allow_nil?: false, default: [], public?: true
    end

    attribute :push_count, :integer, public?: true
    attribute :rating_prompts, :integer, public?: true
    attribute :revenuecat_id, LegacyShortUUID, public?: true
    attribute :born_at, :date, public?: true

    for field <- [
          :email_confirmed_at,
          :phone_confirmed_at,
          :deactivated_at,
          :banned_at,
          :auto_shadowbanned_at,
          :indef_shadowbanned_at,
          :warn_shadowbanned_at,
          :payments_banned_at,
          :retained_until,
          :deleted_at,
          :tns_discord_in_biography
        ] do
      attribute field, :utc_datetime, public?: true
    end

    create_timestamp :created_at, type: :utc_datetime, public?: true
    update_timestamp :updated_at, type: :utc_datetime, public?: true

    attribute :exact_active_at, :utc_datetime, source: :active_at, public?: true
    attribute :exact_banned_at, :utc_datetime, source: :banned_at
    attribute :password_hash, :string, sensitive?: true
    attribute :unsubscribe_token, :uuid, sensitive?: true
    attribute :username, :string
    attribute :listmonk_id, :integer

    attribute :regions, {:array, :string},
      allow_nil?: false,
      default: [],
      public?: true,
      description: "Where they've used the app from, newest first, as \"Region, CC\" or \"CC\"."

    attribute :likes_count, :integer
    attribute :passes_count, :integer
  end

  relationships do
    has_one :profile, Profile do
      destination_attribute :user_id
      public? true
    end

    has_one :preferences, Preferences do
      destination_attribute :user_id
      public? true
    end

    has_many :entitlements, Entitlement do
      destination_attribute :user_id
      public? true
    end

    has_many :connections, Connection do
      destination_attribute :user_id
      public? true
    end

    has_many :passkeys, Passkey do
      destination_attribute :user_id
      public? true
    end

    has_many :blocks, Block do
      destination_attribute :profile_id
    end

    has_many :blocked_by, Block do
      destination_attribute :target_id
    end

    has_many :likes_sent, LikesAndPasses do
      destination_attribute :profile_id
    end

    has_many :likes_received, LikesAndPasses do
      destination_attribute :target_id
    end

    has_many :logins, Flirtual.Accounts.Login

    has_many :sessions, Flirtual.Accounts.Token do
      description "Their signed-in sessions."
      destination_attribute :user_id
      filter expr(purpose == "user" and expires_at > now())
    end
  end

  calculations do
    calculate :matched,
              :boolean,
              expr(
                exists(likes_sent, target_id == ^actor(:id) and type == :like) and
                  exists(likes_received, profile_id == ^actor(:id) and type == :like)
              )

    calculate :has_password, :boolean, expr(not is_nil(password_hash)), public?: true

    calculate :premium, :boolean, Flirtual.Accounts.User.Premium,
      public?: true,
      allow_nil?: false,
      description: "Whether they hold an active Premium plan."

    calculate :display_name, :string, expr(profile.display_name || profile.slug),
      description: "What notifications call them: their display name, else their slug."

    calculate :avatar_url, :string, Flirtual.Accounts.User.AvatarUrl do
      description "Their first profile image in `variant`, as notifications show it."
      argument :variant, :string, allow_nil?: false, default: "profile"
    end

    calculate :locale, :string, Flirtual.Accounts.User.Locale,
      description: "The locale notifications are written in for them."

    calculate :age, :integer, {Computed, field: :age}, public?: true

    calculate :active_at,
              :utc_datetime,
              expr(fragment("date_trunc('day', ?)", exact_active_at)) do
      public? true
      description "The day they were last active; `exact_active_at` has the moment."
    end

    calculate :talkjs_id, :string, {Computed, field: :talkjs_id}, public?: true
    calculate :talkjs_token, :string, {Computed, field: :talkjs_token}, public?: true

    calculate :ban, :map, {Computed, field: :ban} do
      public? true
      description "Why they're banned, when they are."

      constraints fields: [
                    at: [type: :utc_datetime, allow_nil?: false],
                    reason_id: [type: :string, description: "A `ban-reasons` id."],
                    message: [type: :string],
                    automatic: [type: :boolean, allow_nil?: false],
                    verification_required: [
                      type: :boolean,
                      allow_nil?: false,
                      description: "Passing an age check lifts it."
                    ],
                    appealed: [type: :boolean, allow_nil?: false]
                  ]
    end

    calculate :age_verifications, {:array, :map}, {Computed, field: :age_verifications} do
      public? true
      description "Each provider's latest completed age check."

      constraints items: [
                    fields: [
                      provider: [
                        type: :atom,
                        allow_nil?: false,
                        constraints: [one_of: [:yoti, :apple, :android]]
                      ],
                      status: [type: :atom, allow_nil?: false, constraints: [one_of: [:complete]]],
                      method: [type: :string],
                      declaration: [type: :string],
                      age_lower: [type: :integer],
                      age_upper: [type: :integer],
                      completed_at: [type: :utc_datetime, allow_nil?: false]
                    ]
                  ]
    end
  end

  aggregates do
    first :last_login_at, :sessions, :signed_in_at do
      public? true
      description "When their newest session began."
      authorize? false
      sort signed_in_at: :desc
    end

    first :last_login_method, :sessions, :method do
      public? true
      description "How they signed in to their newest session."
      authorize? false
      sort signed_in_at: :desc
    end

    first :last_login_ip, :sessions, :ip_address do
      public? true
      description "The IP address their newest session was last used from."
      authorize? false
      sort signed_in_at: :desc
    end

    count :match_count, :likes_sent do
      field :target_id
      uniq? true

      filter expr(
               type == :like and
                 exists(
                   LikesAndPasses,
                   profile_id == parent(target_id) and target_id == parent(profile_id) and
                     type == :like
                 )
             )

      public? true
      authorize? false
    end

    count :blocked_by_count, :blocked_by, public?: true, authorize?: false
  end

  identities do
    identity :email, [:email]
    identity :phone_number, [:phone_number]
    identity :revenuecat_id, [:revenuecat_id]
    identity :unsubscribe_token, [:unsubscribe_token]
    identity :username, [:username]
  end
end
