defmodule Flirtual.Support.Article.Summary do
  @moduledoc "An article as a search lists it."
  use Ash.TypedStruct

  typed_struct do
    field :id, :integer, allow_nil?: false
    field :title, :string, allow_nil?: false
    field :snippet, :string, allow_nil?: false, description: "The start of its text, plain."
  end
end
