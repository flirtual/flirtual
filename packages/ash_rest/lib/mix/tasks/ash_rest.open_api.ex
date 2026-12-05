defmodule Mix.Tasks.AshRest.OpenApi do
  @shortdoc "Writes a router's OpenAPI document to a file, or checks that it's current"

  @moduledoc """
  Writes the OpenAPI document of an `AshRest.Router` to a file, as JSON with its keys sorted so
  that it diffs cleanly when checked in.

      mix ash_rest.open_api MyAppWeb.RestRouter --output priv/open_api.json --prefix /v1

  With `--check`, writes nothing and exits non-zero when the file differs from what the router
  would write, so CI can catch a spec, and a client generated from it, left behind.

  ## Options

    * `--output` - the file to write (required).
    * `--prefix` - the path the router is mounted at, which the document's paths start with.
    * `--check` - compare instead of writing.
  """

  use Mix.Task

  @switches [output: :string, prefix: :string, check: :boolean]

  @impl Mix.Task
  def run(args) do
    {options, [router], []} = OptionParser.parse(args, strict: @switches)
    output = options[:output] || Mix.raise("mix ash_rest.open_api requires --output")

    # Compile-time config is enough to find the domains, so runtime config (and the
    # environment it may require) isn't loaded.
    Mix.Task.run("compile")

    router = Module.concat([router])
    json = router.spec(options[:prefix] || "") |> sorted() |> Jason.encode!(pretty: true)
    json = json <> "\n"

    cond do
      not Keyword.get(options, :check, false) ->
        File.mkdir_p!(Path.dirname(output))
        File.write!(output, json)
        Mix.shell().info("Wrote #{output}")

      File.read(output) == {:ok, json} ->
        Mix.shell().info("#{output} is current")

      true ->
        Mix.raise(
          "#{output} is out of date with #{inspect(router)}. Run mix ash_rest.open_api without --check."
        )
    end
  end

  defp sorted(map) when is_map(map) and not is_struct(map) do
    map
    |> Enum.map(fn {key, value} -> {to_string(key), sorted(value)} end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Jason.OrderedObject.new()
  end

  defp sorted(list) when is_list(list), do: Enum.map(list, &sorted/1)
  defp sorted(value), do: value
end
