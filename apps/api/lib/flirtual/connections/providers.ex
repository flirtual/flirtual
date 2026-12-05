defmodule Flirtual.Connections.Providers do
  @moduledoc """
  The provider module behind each `Flirtual.Connections.Type`, which of them are turned on
  (`FEATURE_CONNECTIONS`), and which a match may see.
  """
  alias Flirtual.Connections.Type
  alias Flirtual.Features

  @modules %{
    google: Flirtual.Google,
    apple: Flirtual.Apple,
    meta: Flirtual.Meta,
    discord: Flirtual.Discord,
    vrchat: Flirtual.VRChat
  }

  @names %{
    google: "Google",
    apple: "Apple",
    meta: "Meta",
    discord: "Discord",
    vrchat: "VRChat"
  }

  # Shown to matches, to help them meet up; Google and Apple are only for logging in.
  @visible_to_matches [:discord, :meta, :vrchat]

  @doc "The types a match may see."
  def visible_to_matches, do: @visible_to_matches

  def visible_to_matches?(type), do: type in @visible_to_matches

  @doc "Whether new connections of this type may be made."
  def enabled?(type), do: type in Type.values() and Features.connection?(type)

  @doc "The provider module for a type that is turned on."
  def fetch(type) do
    if enabled?(type), do: {:ok, Map.fetch!(@modules, type)}, else: {:error, :provider_not_found}
  end

  @doc "The provider module for any known type, turned on or not."
  def module!(type), do: Map.fetch!(@modules, type)

  @doc "The provider's name, as moderators read it."
  def name!(type), do: Map.fetch!(@names, type)
end
