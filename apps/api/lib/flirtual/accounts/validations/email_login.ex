defmodule Flirtual.Accounts.Validations.EmailLogin do
  @moduledoc "This deployment offers signing in with an email and password (`FEATURE_LOGIN`)."
  use Ash.Resource.Validation

  alias Flirtual.Errors.Failed

  @impl true
  def describe(_options), do: [message: "email login must be offered", vars: []]

  @impl true
  def validate(_changeset, _options, _context) do
    if Flirtual.Features.login?(:email),
      do: :ok,
      else: {:error, Failed.exception(status: 403, code: :email_login_disabled)}
  end
end
