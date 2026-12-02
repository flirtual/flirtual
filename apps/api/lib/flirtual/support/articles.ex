defmodule Flirtual.Support.Articles do
  use GenServer
  use Flirtual.Logger, :support_articles

  alias Flirtual.Freshdesk

  @table :support_articles

  @refresh :timer.hours(24)
  @retry :timer.minutes(5)

  @visible_to_all 1
  @published 2

  @popular 5
  @results 10
  @snippet 160

  @stop_words ~w(a an and are can do does for how i in is it me my of on or the to what when where why with)

  def start_link([]) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  @impl true
  def init([]) do
    :ets.new(@table, [:set, :named_table, :protected, read_concurrency: true])
    send(self(), :update)
    {:ok, %{}}
  end

  @impl true
  def handle_info(:update, state) do
    Process.send_after(self(), :update, if(update() == :ok, do: @refresh, else: @retry))
    {:noreply, state}
  end

  def update do
    case fetch() do
      {:ok, []} ->
        :ets.delete(@table, :articles)
        :ok

      {:ok, articles} ->
        :ets.insert(@table, {:articles, articles})
        :ok

      {:error, reason} ->
        log(:error, [:update], reason)
        :error
    end
  end

  def loaded? do
    case :ets.whereis(@table) do
      :undefined -> false
      table -> :ets.member(table, :articles)
    end
  end

  def all do
    with table when table != :undefined <- :ets.whereis(@table),
         [{:articles, articles}] <- :ets.lookup(table, :articles) do
      articles
    else
      _ -> []
    end
  end

  def get(id) when is_binary(id) do
    case Integer.parse(id) do
      {id, ""} -> Enum.find(all(), &(&1.id == id))
      _ -> nil
    end
  end

  def popular do
    all()
    |> Enum.sort_by(& &1.hits, :desc)
    |> Enum.take(@popular)
  end

  def search(query) when is_binary(query) do
    case terms(query) do
      [] ->
        []

      terms ->
        all()
        |> Enum.map(&{score(&1, terms), &1})
        |> Enum.filter(fn {score, _} -> score > 0 end)
        |> Enum.sort_by(fn {score, article} -> {score, article.hits} end, :desc)
        |> Enum.take(@results)
        |> Enum.map(&elem(&1, 1))
    end
  end

  defp score(article, terms) do
    Enum.reduce(terms, 0, fn term, score ->
      cond do
        prefixed?(article.title_words, term) -> score + 3
        prefixed?(article.text_words, term) -> score + 1
        true -> score
      end
    end)
  end

  defp prefixed?(words, term), do: Enum.any?(words, &String.starts_with?(&1, term))

  defp terms(query) do
    query
    |> words()
    |> Enum.reject(&(&1 in @stop_words))
    |> Enum.uniq()
  end

  defp words(text) do
    text
    |> String.downcase()
    |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)
  end

  def summary(article) do
    %{id: article.id, title: article.title, snippet: article.snippet}
  end

  def detail(article) do
    %{id: article.id, title: article.title, body: article.body}
  end

  defp fetch do
    with {:ok, categories} <- Freshdesk.get("/solutions/categories"),
         {:ok, folders} <- collect(categories, &folders/1),
         {:ok, articles} <- collect(folders, &articles/1) do
      {:ok, Enum.map(articles, &article/1)}
    end
  end

  defp folders(%{"id" => id}) do
    with {:ok, folders} <- Freshdesk.get("/solutions/categories/#{id}/folders") do
      {:ok, Enum.filter(folders, &(&1["visibility"] == @visible_to_all))}
    end
  end

  defp articles(%{"id" => id}) do
    with {:ok, articles} <- Freshdesk.get_all("/solutions/folders/#{id}/articles") do
      {:ok, Enum.filter(articles, &(&1["status"] == @published))}
    end
  end

  defp collect(parents, function) do
    Enum.reduce_while(parents, {:ok, []}, fn parent, {:ok, acc} ->
      case function.(parent) do
        {:ok, children} -> {:cont, {:ok, acc ++ children}}
        error -> {:halt, error}
      end
    end)
  end

  defp article(article) do
    text = article["description_text"] || ""

    %{
      id: article["id"],
      title: article["title"],
      body: article["description"] || "",
      snippet: snippet(text),
      hits: article["hits"] || 0,
      title_words: words(article["title"] || ""),
      text_words: text |> words() |> Enum.uniq()
    }
  end

  defp snippet(text) do
    text = text |> String.split() |> Enum.join(" ")

    if String.length(text) > @snippet,
      do: (text |> String.slice(0, @snippet) |> String.trim_trailing()) <> "…",
      else: text
  end
end
