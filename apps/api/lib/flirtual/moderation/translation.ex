defmodule Flirtual.Moderation.Translation do
  @moduledoc "Machine translation of what moderators write to a user, into the user's language."
  use Ash.Resource,
    domain: Flirtual.Moderation,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  actions do
    action :translate, :string do
      description "`text`, translated into `language`."
      allow_nil? false

      argument :language, :string,
        allow_nil?: false,
        description: "The language to translate into, as a name or a locale."

      argument :text, :string, allow_nil?: false

      run fn input, _context ->
        Flirtual.LLM.translate(input.arguments.language, input.arguments.text)
      end
    end
  end

  policies do
    policy action(:translate) do
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :moderator}
    end
  end
end
