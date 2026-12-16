defmodule Flirtual.Turnstile do
  import Ecto.Changeset, only: [validate_change: 3, validate_required: 3]

  defp config(key) do
    Application.get_env(:flirtual, Flirtual.Turnstile)[key]
  end

  def validate(""), do: %{"success" => false}
  def validate(nil), do: %{"success" => false}

  def validate(token) do
    with {:ok, response} <-
           [
             method: :post,
             url: "https://challenges.cloudflare.com/turnstile/v0/siteverify",
             body:
               URI.encode_query(%{
                 secret: config(:access_token),
                 response: token
               }),
             headers: [
               {"content-type", "application/x-www-form-urlencoded"}
             ],
             decode_body: false,
             retry: false,
             finch: [name: Flirtual.Finch]
           ]
           |> Keyword.merge(Application.get_env(:flirtual, :turnstile_req_options, []))
           |> Req.request(),
         {:ok, body} <- Jason.decode(response.body) do
      body
    else
      _ ->
        :error
    end
  end

  def valid?(token) do
    case validate(token) do
      %{"success" => true} -> true
      _ -> false
    end
  end

  defp format_error_code("missing-input-secret"), do: "not_configured"
  defp format_error_code("invalid-input-secret"), do: "not_configured"
  defp format_error_code("invalid-input-response"), do: "turnstile_invalid"
  defp format_error_code("timeout-or-duplicate"), do: "turnstile_expired"
  defp format_error_code("internal-error"), do: "internal_server_error"
  defp format_error_code(value), do: value

  @doc "`:ok` when `token` passes, or why it doesn't, as the code the frontend translates."
  def check(token) when token in [nil, ""], do: {:error, "turnstile_required"}

  def check(token) do
    case validate(token) do
      %{"success" => true} -> :ok
      %{"error-codes" => [code | _]} -> {:error, format_error_code(code)}
      _ -> {:error, "turnstile_invalid"}
    end
  end

  def validate_captcha(changeset, field \\ :captcha) do
    changeset
    |> validate_required(field, message: "turnstile_required")
    |> validate_change(field, fn _, value ->
      case validate(value) do
        %{"success" => true} ->
          []

        %{"success" => false, "error-codes" => error_codes} ->
          if Enum.empty?(error_codes) do
            [{field, "is invalid"}]
          else
            Enum.map(error_codes, &{field, {format_error_code(&1), raw: &1}})
          end

        _ ->
          [{field, "is invalid"}]
      end
    end)
  end
end
