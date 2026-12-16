defmodule Flirtual.Accounts.PhoneCode do
  @moduledoc """
  The codes texted for phone sign-in: AshAuthentication's digits, without the ones that look
  guessable (`000000`, `123456`).
  """
  alias AshAuthentication.Strategy.Otp.DefaultGenerator

  @guessable ~w(000000 111111 222222 333333 444444 555555 666666 777777 888888 999999 123456 123123)

  def generate(options) do
    code = DefaultGenerator.generate(options)
    if code in @guessable, do: generate(options), else: code
  end

  defdelegate normalize(code), to: DefaultGenerator
end
