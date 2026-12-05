defmodule Flirtual.Media.Errors do
  @moduledoc "The errors media actions answer with, each shown to clients through AshRest."

  defmodule UploadRateLimited do
    @moduledoc "The actor started too many uploads in the last twelve hours."
    use Splode.Error, class: :forbidden

    def message(_), do: "Too many uploads; try again later"

    defimpl AshRest.ToRestError do
      def to_rest_error(_),
        do: %AshRest.Error{status: 429, code: "upload_rate_limit", message: "Too many uploads"}
    end
  end

  defmodule ImageUnavailable do
    @moduledoc """
    An upload can't be attached: it is on someone else's profile, or moderators kept it as a
    hash after a ban.
    """
    use Splode.Error, fields: [:original_file], class: :forbidden

    def message(error), do: "Upload #{error.original_file} can't be attached"

    defimpl AshRest.ToRestError do
      def to_rest_error(_) do
        %AshRest.Error{
          status: 403,
          code: "image_unavailable",
          message: "That upload can't be attached",
          fields: [:images]
        }
      end
    end
  end

  defmodule SearchFailed do
    @moduledoc "The image to search by couldn't be read or hashed."
    use Splode.Error, fields: [:reason], class: :invalid

    def message(error), do: "Image search failed: #{inspect(error.reason)}"

    defimpl AshRest.ToRestError do
      def to_rest_error(%{reason: reason}) do
        {status, code, message} =
          case reason do
            :no_image -> {400, "image_required", "Send an image as data or url"}
            :forbidden_origin -> {400, "forbidden_origin", "Only our own image URLs are fetched"}
            :not_found -> {404, "image_not_found", "No image at that URL"}
            :invalid_data -> {400, "invalid_data", "data must be base64"}
            _ -> {422, "hash_failed", "The image couldn't be hashed"}
          end

        %AshRest.Error{status: status, code: code, message: message}
      end
    end
  end

  defmodule RetentionFailed do
    @moduledoc "An illegal image couldn't be copied into quarantine, so it is kept for now."
    use Splode.Error, fields: [:image_id], class: :unknown

    def message(error), do: "Couldn't quarantine image #{error.image_id}"

    defimpl AshRest.ToRestError do
      def to_rest_error(_) do
        %AshRest.Error{
          status: 500,
          code: "image_retention_failed",
          message: "The image couldn't be quarantined; it was not deleted"
        }
      end
    end
  end
end
