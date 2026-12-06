defmodule Flirtual.Accounts.Validations.Human do
  @moduledoc "The `captcha` argument is a Turnstile token Cloudflare accepts."
  use Ash.Resource.Validation

  alias Flirtual.Errors.InvalidInput

  @impl true
  def describe(_options), do: [message: "must pass Turnstile", vars: []]

  @impl true
  def validate(changeset, _options, _context) do
    if Flirtual.Turnstile.valid?(Ash.Changeset.get_argument(changeset, :captcha)),
      do: :ok,
      else: {:error, InvalidInput.exception(field: :captcha, code: :turnstile_invalid)}
  end
end
