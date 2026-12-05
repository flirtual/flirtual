defmodule Flirtual.Moderation.AgeVerification.NormalizeDeclaration do
  @moduledoc """
  Reduces the declaration Apple's Declared Age Range or Google's Age Signals reported to one
  of ours: `self_declared`, `guardian_declared`, `estimated`, `verified`, or `unknown` for one
  neither documents.
  """
  use Ash.Resource.Change

  require Logger

  @declarations ~w(self_declared guardian_declared estimated verified unknown)

  @self_declared ~w(SELF_DECLARED TIER_A)
  @guardian_declared ~w(GUARDIAN_DECLARED GUARDIAN_CHECKED_BY_OTHER_METHOD
                        GUARDIAN_GOVERNMENT_ID_CHECKED GUARDIAN_PAYMENT_CHECKED TIER_B)
  @estimated ~w(CHECKED_BY_OTHER_METHOD CONFIRMED GOVERNMENT_ID_CHECKED PAYMENT_CHECKED TIER_C)
  @verified ~w(TIER_D)

  @impl true
  def change(changeset, _options, _context) do
    case Ash.Changeset.get_attribute(changeset, :declaration) do
      nil ->
        changeset

      declaration ->
        Ash.Changeset.force_change_attribute(changeset, :declaration, normalize(declaration))
    end
  end

  def normalize(declaration) when declaration in @self_declared, do: "self_declared"
  def normalize(declaration) when declaration in @guardian_declared, do: "guardian_declared"
  def normalize(declaration) when declaration in @estimated, do: "estimated"
  def normalize(declaration) when declaration in @verified, do: "verified"
  def normalize(declaration) when declaration in @declarations, do: declaration

  def normalize(declaration) do
    Logger.warning("Unrecognised age range declaration: #{inspect(declaration)}")
    "unknown"
  end
end
