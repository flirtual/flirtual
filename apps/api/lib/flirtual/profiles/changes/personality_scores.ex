defmodule Flirtual.Profiles.Changes.PersonalityScores do
  @moduledoc """
  Scores openness, conscientiousness and agreeableness from the nine personality answers: three
  questions each, the third counting against the trait. A trait with no answers has no score.
  """
  use Ash.Resource.Change

  @traits [
    openness_score: [question0: :for, question1: :for, question2: :against],
    conscientiousness_score: [question3: :for, question4: :for, question5: :against],
    agreeableness_score: [question6: :for, question7: :for, question8: :against]
  ]

  @impl true
  def change(changeset, _options, _context) do
    Enum.reduce(@traits, changeset, fn {trait, questions}, changeset ->
      Ash.Changeset.force_change_attribute(changeset, trait, score(changeset, questions))
    end)
  end

  defp score(changeset, questions) do
    questions
    |> Enum.flat_map(fn {question, direction} ->
      case Ash.Changeset.get_attribute(changeset, question) do
        nil -> []
        answer -> [if(answer == (direction == :for), do: 1, else: -1)]
      end
    end)
    |> case do
      [] -> nil
      scores -> Enum.sum(scores)
    end
  end
end
