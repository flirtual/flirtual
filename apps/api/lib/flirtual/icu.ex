defmodule Flirtual.ICU do
  @moduledoc """
  Formats the data's text, which is ICU MessageFormat like the frontend's, with `{brand_name}`
  bound in every message.
  """

  alias Flirtual.Brand
  alias Localize.Message.MF1

  def format(message, locale, bindings \\ %{}) when is_binary(message) and is_binary(locale) do
    bindings = bindings |> Map.new() |> Map.put_new(:brand_name, Brand.name())
    {:ok, text} = MF1.format(message, bindings, locale: locale)
    text
  end
end
