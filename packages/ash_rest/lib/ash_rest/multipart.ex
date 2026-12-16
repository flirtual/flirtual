defmodule AshRest.Multipart do
  @moduledoc """
  Reads a `multipart/form-data` body as OpenAPI sends it: an array as one part per item, all
  under the field's name. Plug's own reading keeps only the last of them, so give it this one
  wherever the body is parsed before AshRest sees it:

  ```elixir
  plug Plug.Parsers,
    parsers: [:json, {:multipart, multipart_to_params: {AshRest.Multipart, :to_params, []}}],
    pass: ["*/*"],
    json_decoder: Jason
  ```

  A name that comes more than once becomes a list of its values, in the order sent. Every other
  part reads as Plug reads it, `name[]` and `name[key]` included.
  """

  @doc "The params of a multipart body's parts, for `Plug.Parsers.MULTIPART`'s `:multipart_to_params`."
  def to_params(parts, conn) do
    # Plug collects the parts last first.
    parts = for {name, _headers, body} <- Enum.reverse(parts), name != nil, do: {name, body}

    repeated =
      for {name, count} <- Enum.frequencies_by(parts, &elem(&1, 0)),
          count > 1 and not String.contains?(name, "["),
          into: MapSet.new(),
          do: name

    {lists, rest} = Enum.split_with(parts, fn {name, _body} -> name in repeated end)

    params =
      rest
      |> Enum.reduce(Plug.Conn.Query.decode_init(), &Plug.Conn.Query.decode_each/2)
      |> Plug.Conn.Query.decode_done()

    {:ok, Map.merge(params, Enum.group_by(lists, &elem(&1, 0), &elem(&1, 1))), conn}
  end
end
