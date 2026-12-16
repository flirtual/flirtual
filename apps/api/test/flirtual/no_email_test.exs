defmodule Flirtual.NoEmailTest do
  use ExUnit.Case, async: false

  alias Flirtual.Repo
  alias Flirtual.ObanWorkers

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  test "an email to an account without email is cancelled, not retried" do
    user = Flirtual.Test.Accounts.user!(email: nil)

    job = %Oban.Job{
      args: %{
        "user_id" => user.id,
        "type" => "transactional",
        "subject" => "Subject",
        "body_text" => "Body",
        "body_html" => "<p>Body</p>"
      }
    }

    assert ObanWorkers.Email.perform(job) == {:cancel, :no_email}
  end
end
