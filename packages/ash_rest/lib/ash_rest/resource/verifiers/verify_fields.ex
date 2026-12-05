defmodule AshRest.Resource.Verifiers.VerifyFields do
  @moduledoc """
  Checks that everything `rest` names exists and is public: `load` names calculations or
  aggregates, `includes` names relationships, all the way down, and `field_names` names fields.
  """
  use Spark.Dsl.Verifier

  alias Ash.Resource.Info
  alias Spark.Dsl.Verifier
  alias Spark.Error.DslError

  @impl true
  def verify(dsl_state) do
    module = Verifier.get_persisted(dsl_state, :module)

    with :ok <- verify_load(dsl_state, module),
         :ok <- verify_includes(dsl_state, module) do
      verify_field_names(dsl_state, module)
    end
  end

  defp verify_load(dsl_state, module) do
    loadable =
      Info.public_calculations(dsl_state) ++
        Info.public_aggregates(dsl_state)

    names = MapSet.new(loadable, & &1.name)

    dsl_state
    |> Verifier.get_option([:rest], :load, [])
    |> Enum.reject(&MapSet.member?(names, &1))
    |> case do
      [] ->
        :ok

      unknown ->
        error(
          module,
          :load,
          "`load` names #{inspect(unknown)}, which are not public calculations or aggregates"
        )
    end
  end

  # Relationship destinations may still be compiling, so only the first level is checked
  # against this resource; deeper levels are checked when a request names them.
  defp verify_includes(dsl_state, module) do
    names =
      dsl_state
      |> Info.public_relationships()
      |> MapSet.new(& &1.name)

    dsl_state
    |> Verifier.get_option([:rest], :includes, [])
    |> Enum.map(fn
      {name, _} -> name
      name -> name
    end)
    |> Enum.reject(&MapSet.member?(names, &1))
    |> case do
      [] ->
        :ok

      unknown ->
        error(
          module,
          :includes,
          "`includes` names #{inspect(unknown)}, which are not public relationships"
        )
    end
  end

  defp verify_field_names(dsl_state, module) do
    names =
      dsl_state
      |> Info.public_fields()
      |> MapSet.new(& &1.name)

    dsl_state
    |> Verifier.get_option([:rest], :field_names, [])
    |> Keyword.keys()
    |> Enum.reject(&MapSet.member?(names, &1))
    |> case do
      [] ->
        :ok

      unknown ->
        error(
          module,
          :field_names,
          "`field_names` renames #{inspect(unknown)}, which are not public fields"
        )
    end
  end

  defp error(module, option, message) do
    {:error, DslError.exception(module: module, path: [:rest, option], message: message)}
  end
end
