defmodule RpdReader.Scrapper.TestAdapter do
  @moduledoc """
  A test double for `RpdReader.Scrapper.SiteAdapter`.

  Returns configurable canned responses for all fetch and parse callbacks.
  Configure via the process dictionary:

      Process.put(:test_adapter_series_meta_html, "<html>...")
      Process.put(:test_adapter_chapter_list_json, "[...]")

  Falls back to sensible defaults for any unset key.
  """

  @behaviour RpdReader.Scrapper.SiteAdapter

  @impl true
  def fetch_queue, do: :rapid_fetch

  @impl true
  def fetch_series_meta(_url) do
    case Process.get(:test_adapter_series_meta_result) do
      {:error, _} = err ->
        err

      _ ->
        {:ok,
         Process.get(
           :test_adapter_series_meta_html,
           "<html><head><meta property='og:title' content='Test Series'/><meta property='og:description' content='Test synopsis'/></head></html>"
         )}
    end
  end

  @impl true
  def fetch_chapter_list(_series_url) do
    case Process.get(:test_adapter_chapter_list_result) do
      {:error, _} = err ->
        err

      _ ->
        {:ok,
         Process.get(
           :test_adapter_chapter_list_json,
           Jason.encode!([
             %{
               "chapterNumber" => 1,
               "title" => "Chapter 1",
               "url" => "https://example.com/chapter-1",
               "accessType" => "FREE"
             }
           ])
         )}
    end
  end

  @impl true
  def fetch_chapter_content(_chapter_url) do
    {:ok,
     Process.get(
       :test_adapter_chapter_content_html,
       "<html><body><div class='chapter-content'><p>Test content.</p></div></body></html>"
     )}
  end

  @impl true
  def fetch_cover(_cover_url) do
    case Process.get(:test_adapter_cover_result) do
      {:error, _} = err -> err
      _ -> {:ok, Process.get(:test_adapter_cover_bytes, "FAKE_IMAGE_BYTES"), "jpg"}
    end
  end

  @impl true
  def parse_series_meta(_raw) do
    {:ok,
     %{
       title: Process.get(:test_adapter_title, "Test Series"),
       synopsis: Process.get(:test_adapter_synopsis, "Test synopsis"),
       cover_url: Process.get(:test_adapter_cover_url, "https://example.com/cover.jpg")
     }}
  end

  @impl true
  def parse_chapter_list(_raw) do
    {:ok,
     [
       %{
         chapter_number: 1,
         title: "Chapter 1",
         url: "https://example.com/chapter-1",
         access_type: "FREE"
       }
     ]}
  end

  @impl true
  def parse_chapter_content(_raw) do
    {:ok, Process.get(:test_adapter_chapter_content, "Test content.")}
  end
end
