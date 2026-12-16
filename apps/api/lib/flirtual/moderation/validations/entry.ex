defmodule Flirtual.Moderation.Validations.Entry do
  @moduledoc """
  An argument or attribute holding the id of an entry in one of `Flirtual.Data`'s files, given
  as `argument:` or `attribute:`, and the file's module as `of:`.
  """
  use Ash.Resource.Validation

  @impl true
  def validate(subject, options, _context) do
    field = options[:argument] || options[:attribute]

    value =
      if options[:argument],
        do: Ash.Subject.get_argument(subject, field),
        else: Ash.Changeset.get_attribute(subject, field)

    case value do
      nil ->
        :ok

      id ->
        if options[:of].get(id),
          do: :ok,
          else:
            {:error,
             field: field, message: "is not a known %{of}", vars: [of: options[:of].file()]}
    end
  end
end
