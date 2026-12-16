defmodule Flirtual.Freshdesk do
  use Flirtual.Logger, :freshdesk

  @open 2
  @low 1

  @per_page 100

  def config(key), do: Application.get_env(:flirtual, __MODULE__, [])[key]

  def configured?,
    do: config(:domain) not in [nil, ""] and config(:api_key) not in [nil, ""]

  def ticket(attrs) do
    %{
      subject: attrs.subject,
      description: html_body(attrs.body),
      status: @open,
      priority: @low,
      custom_fields: attrs.custom_fields
    }
    |> maybe_put(:name, attrs[:name])
    |> maybe_put(:email, attrs[:email])
    |> maybe_put(:phone, attrs[:phone])
    |> maybe_put(:group_id, attrs[:group_id])
    |> maybe_put(:source, attrs[:source])
  end

  defp maybe_put(ticket, _key, nil), do: ticket
  defp maybe_put(ticket, key, value), do: Map.put(ticket, key, value)

  def create_ticket(ticket, attachments \\ [])

  def create_ticket(ticket, attachments) when is_map(ticket) do
    cond do
      not configured?() ->
        log(
          :warning,
          ["create_ticket"],
          "Skipping ticket creation due to missing or misconfigured credentials. If this is unintentional, make sure you have set the `FRESHDESK_DOMAIN` and `FRESHDESK_API_KEY` environment variables."
        )

        :ok

      attachments == [] ->
        request(:post, "/tickets", json: ticket)

      true ->
        request(:post, "/tickets", form_multipart: multipart(ticket, attachments))
    end
  end

  def get(pathname, params \\ []), do: request(:get, pathname, params: params)

  def get_all(pathname, page \\ 1, acc \\ []) do
    with {:ok, entries} when is_list(entries) <-
           get(pathname, page: page, per_page: @per_page) do
      if length(entries) < @per_page,
        do: {:ok, acc ++ entries},
        else: get_all(pathname, page + 1, acc ++ entries)
    end
  end

  defp request(method, pathname, options) do
    case Req.request(
           [
             method: method,
             url: "https://" <> config(:domain) <> "/api/v2" <> pathname,
             headers: [
               {"authorization", "Basic " <> Base.encode64(config(:api_key) <> ":X")}
             ],
             receive_timeout: 15_000,
             retry: false,
             finch: [name: Flirtual.Finch]
           ] ++ options ++ Application.get_env(:flirtual, :freshdesk_req_options, [])
         ) do
      {:ok, %Req.Response{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      reason ->
        log(:error, [method, pathname], reason)
        {:error, :freshdesk_unavailable}
    end
  end

  defp multipart(ticket, attachments) do
    fields =
      Enum.flat_map(ticket, fn
        {:custom_fields, custom_fields} ->
          for {key, value} <- custom_fields,
              value != nil,
              do: {"custom_fields[#{key}]", to_string(value)}

        {key, value} ->
          [{to_string(key), to_string(value)}]
      end)

    files =
      for %Plug.Upload{} = upload <- attachments,
          do:
            {"attachments[]",
             {File.stream!(upload.path, 2048),
              filename: upload.filename, content_type: upload.content_type}}

    fields ++ files
  end

  defp html_body(text) when is_binary(text),
    do:
      text
      |> Plug.HTML.html_escape()
      |> String.replace("\n", "<br>")

  defp html_body(_), do: ""
end
