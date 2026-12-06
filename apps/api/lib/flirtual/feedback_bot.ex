defmodule Flirtual.FeedbackBot do
  @moduledoc """
  The actor for the Discord bot's feedback commands, signed in with the shared feedback access
  token (`FEEDBACK_ACCESS_TOKEN`) rather than a session. Policies admit it by name
  (`Flirtual.Checks.FeedbackBot`) and nowhere else.
  """
  defstruct []

  @doc "The feedback bot actor, when `token` is the feedback access token."
  def authenticate(token) when is_binary(token) do
    expected = Application.fetch_env!(:flirtual, :feedback_access_token)
    if Plug.Crypto.secure_compare(token, expected), do: {:ok, %__MODULE__{}}, else: :error
  end
end
