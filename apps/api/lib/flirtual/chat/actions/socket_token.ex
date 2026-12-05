defmodule Flirtual.Chat.Actions.SocketToken do
  @moduledoc "Signs a token for `/chat`, bound to the actor's session (`Flirtual.Chat.SocketToken`)."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Chat
  alias Flirtual.Chat.{SocketToken, Writer}

  @impl true
  def run(input, _options, _context) do
    case input.context do
      %{session: session} when not is_nil(session) ->
        if Chat.enabled?(),
          do: {:ok, %{token: SocketToken.sign(session), expires_in: SocketToken.max_age()}},
          else: Writer.error(:chat_disabled)

      _ ->
        Writer.error(:missing_permission)
    end
  end
end
