defmodule AshRest.Router.Options do
  @moduledoc false

  @schema [
    otp_app: [
      type: :atom,
      required: true,
      doc: "The application whose resources the OpenAPI document describes."
    ],
    domains: [
      type: {:list, :atom},
      required: true,
      doc: "The domains whose routes the router serves, each using `AshRest.Domain`."
    ],
    open_api: [
      type: :string,
      doc:
        "Where to serve the OpenAPI document, under the router's mount path. Not served if unset."
    ],
    title: [type: :string, default: "API", doc: "The OpenAPI document's title."],
    version: [type: :string, default: "1", doc: "The OpenAPI document's version."],
    max_body_length: [
      type: :pos_integer,
      default: 8_000_000,
      doc:
        "The largest JSON body a write accepts, in bytes; a larger one raises `Plug.Parsers.RequestTooLargeError` (413)."
    ]
  ]

  def schema, do: @schema
end
