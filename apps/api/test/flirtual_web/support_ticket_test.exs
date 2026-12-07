defmodule FlirtualWeb.SupportTicketTest do
  @moduledoc "Filing a support ticket over HTTP, with Freshdesk answering from a `Req.Test` stub."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [session!: 1, user!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    previous = Application.get_env(:flirtual, Flirtual.Freshdesk)

    Application.put_env(:flirtual, Flirtual.Freshdesk,
      domain: "flirtual.freshdesk.test",
      api_key: "key",
      appeal_fields: %{profile: "cf_profile"}
    )

    on_exit(fn -> Application.put_env(:flirtual, Flirtual.Freshdesk, previous || []) end)

    test = self()

    Req.Test.stub(Flirtual.Freshdesk, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test, {:ticket, Jason.decode!(body)})
      Req.Test.json(conn, %{id: 1})
    end)

    :ok
  end

  # Bug: a signed-in user's ticket asking them for an email and a captcha, or filed under an
  # address they typed instead of their own.
  test "a signed-in user files under their own address, linked to their profile" do
    user = user!(email: "ticket@support.test")

    conn =
      build_conn()
      |> init_test_session(user_token: session!(user).token)
      |> put_req_header("content-type", "application/json")
      |> post(
        "/api/rest/support/tickets",
        Jason.encode!(%{
          name: "Someone",
          email: "typed@support.test",
          subject: "Help",
          description: "Please"
        })
      )

    assert conn.status in 200..299
    assert_received {:ticket, ticket}

    origin = Application.fetch_env!(:flirtual, :frontend_origin)

    assert {ticket["email"], ticket["custom_fields"]} ==
             {"ticket@support.test", %{"cf_profile" => "#{origin}/#{user.id}"}}
  end
end
