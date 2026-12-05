defmodule AshRest.Resource do
  @rest %Spark.Dsl.Section{
    name: :rest,
    describe: """
    How the resource looks over REST: its name in the OpenAPI document, the calculations and
    aggregates sent with it wherever it appears, and the relationships a request may include.
    """,
    examples: [
      """
      rest do
        type "user"
        load [:age, :active_at]
        includes profile: [:images, :prompts], preferences: []
        field_names relationship_types: :relationships
      end
      """
    ],
    schema: [
      type: [
        type: :string,
        doc:
          "The resource's schema name in the OpenAPI document. Defaults to the last segment of the module name, underscored."
      ],
      load: [
        type: {:list, :atom},
        default: [],
        doc:
          "Public calculations and aggregates sent whenever this resource is rendered, at the top level or included. Attributes are always sent."
      ],
      includes: [
        type: {:list, {:or, [:atom, {:tuple, [:atom, :any]}]}},
        default: [],
        doc:
          "The relationships a request may include, as a tree: `profile: [:images]` allows `?include=profile` and `?include=profile.images`. Each included resource brings its own `load`."
      ],
      field_names: [
        type: :keyword_list,
        default: [],
        doc:
          "Wire names for fields whose Ash name can't be their public one, such as a name Ash reserves."
      ]
    ]
  }

  @moduledoc "Describes how a resource is sent over REST by `AshRest.Router`."

  use Spark.Dsl.Extension,
    sections: [@rest],
    verifiers: [AshRest.Resource.Verifiers.VerifyFields]
end
