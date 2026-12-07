defmodule FlirtualWeb.ProfilesRestTest do
  @moduledoc "Profile writes as the app sends them: JSON over `/v2`, as the signed-in user."
  use ExUnit.Case, async: false

  import Flirtual.Test.Profiles
  import Plug.Conn
  import Plug.Test

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Profiles, Repo}

  setup do
    :ok = Sandbox.checkout(Repo)
    :ok
  end

  defp patch_json(actor, path, body) do
    conn(:patch, path, Jason.encode!(body))
    |> put_req_header("content-type", "application/json")
    |> Ash.PlugHelpers.set_actor(actor)
    |> FlirtualWeb.RestRouter.call(FlirtualWeb.RestRouter.init([]))
  end

  defp get_json(actor, path) do
    conn(:get, path)
    |> Ash.PlugHelpers.set_actor(actor)
    |> FlirtualWeb.RestRouter.call(FlirtualWeb.RestRouter.init([]))
  end

  # Catches: the answers, which the scores are computed from, readable by someone else, or
  # sent with the profile, where main never put them.
  test "personality answers are their owner's alone, and only at their own route" do
    owner = insert_user("answers", profile: %{question0: true, question2: false})
    stranger = insert_user("answersstranger")
    path = "/profiles/#{owner.id}/personality"

    assert {get_json(owner, path) |> Map.fetch!(:resp_body) |> Jason.decode!(),
            get_json(stranger, path).status,
            owner |> get_json("/profiles/#{owner.id}") |> Map.fetch!(:resp_body) |> Jason.decode!()
            |> Map.has_key?("question0")} ==
             {%{
                "question0" => true,
                "question1" => nil,
                "question2" => false,
                "question3" => nil,
                "question4" => nil,
                "question5" => nil,
                "question6" => nil,
                "question7" => nil,
                "question8" => nil
              }, 403, false}
  end

  # Catches: answering an answer the patch left out as unanswered, or storing it as such; or
  # someone else answering for the owner.
  test "a personality patch changes only the answers sent, and answers with every answer" do
    owner = insert_user("patchanswers", profile: %{question0: true, question1: false})
      stranger = insert_user("patchanswersstranger")
      path = "/profiles/#{owner.id}/personality"

      assert {patch_json(stranger, path, %{question0: false}).status,
              owner |> patch_json(path, %{question1: true}) |> Map.fetch!(:resp_body) |> Jason.decode!()
              |> Map.take(["question0", "question1", "question2"]),
              owner |> get_json(path) |> Map.fetch!(:resp_body) |> Jason.decode!()
              |> Map.take(["question0", "question1", "question2"])} ==
               {403, %{"question0" => true, "question1" => true, "question2" => nil},
                %{"question0" => true, "question1" => true, "question2" => nil}}
  end

  test "the owner's patch is stored and answered with the profile" do
    owner = insert_user("restowner#{System.unique_integer([:positive])}")

    conn = patch_json(owner, "/profiles/#{owner.id}", %{display_name: "Rosalind"})

    assert conn.status == 200
    assert Jason.decode!(conn.resp_body)["display_name"] == "Rosalind"
    assert Profiles.get_profile!(owner.id, authorize?: false).display_name == "Rosalind"
  end

  # The app reads `errors[].fields` to mark the form field, and the status to tell a refusal from
  # a mistake.
  test "a refused patch answers with a status and the fields at fault, and stores nothing" do
    owner = insert_user("restrefused#{System.unique_integer([:positive])}")
    other = insert_user("restother#{System.unique_integer([:positive])}")

    for {actor, path, body, status, fields} <- [
          {other, "/profiles/#{owner.id}", %{display_name: "Intruder"}, 403, []},
          {owner, "/profiles/#{owner.id}", %{display_name: " ", required: ["display_name"]}, 400,
           ["display_name"]},
          {owner, "/profiles/#{owner.id}/colors", %{color_1: "#ffffff", color_2: "#000000"}, 403,
           []}
        ] do
      conn = patch_json(actor, path, body)

      assert {conn.status,
              conn.resp_body |> Jason.decode!() |> Map.fetch!("errors") |> fields_of()} ==
               {status, fields},
             "#{path} #{inspect(body)}"
    end

    profile = Profiles.get_profile!(owner.id, authorize?: false)
    assert {profile.display_name, profile.color_1} == {nil, nil}
  end

  defp fields_of(errors), do: Enum.flat_map(errors, &Map.get(&1, "fields", []))
end
