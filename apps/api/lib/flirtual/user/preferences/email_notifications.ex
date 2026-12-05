defmodule Flirtual.User.Preferences.EmailNotifications do
  use Flirtual.Schema, primary_key: false

  alias Flirtual.User.Preferences

  @derive {Jason.Encoder, only: [:matches, :messages, :likes, :reminders, :newsletter]}

  schema "preferences_email_notifications" do
    belongs_to(:preferences, Preferences,
      primary_key: true,
      references: :user_id
    )

    field(:matches, :boolean, default: true)
    field(:messages, :boolean, default: true)
    field(:likes, :boolean, default: true)
    field(:reminders, :boolean, default: true)
    field(:newsletter, :boolean, default: false)
  end
end
