defmodule RpdReader.Scrapper.Workers.ImportPdfChapterTest do
  use RpdReader.DataCase, async: false
  use Oban.Testing, repo: RpdReader.Repo

  import Ecto.Query
  import RpdReader.CatalogFixtures

  alias RpdReader.Catalog
  alias RpdReader.Catalog.Chapter
  alias RpdReader.Repo
  alias RpdReader.Scrapper.Workers.ImportPdfChapter

  @html_key :__pdf_html_cmd_runner__
  @tsv_key :__pdf_tsv_cmd_runner__

  setup do
    orig_html = Application.get_env(:rpd_reader, @html_key)
    orig_tsv = Application.get_env(:rpd_reader, @tsv_key)

    on_exit(fn ->
      if orig_html == nil,
        do: Application.delete_env(:rpd_reader, @html_key),
        else: Application.put_env(:rpd_reader, @html_key, orig_html)

      if orig_tsv == nil,
        do: Application.delete_env(:rpd_reader, @tsv_key),
        else: Application.put_env(:rpd_reader, @tsv_key, orig_tsv)
    end)

    :ok
  end

  # Mock a successful extraction: title and body text are turned into valid HTML+TSV.
  defp mock_extraction(title, body) do
    html = "<html><body><b>#{title}</b>#{body}</body></html>"
    tsv = build_mock_tsv(body)
    Application.put_env(:rpd_reader, @html_key, fn _cmd, _args -> {html, 0} end)
    Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args -> {tsv, 0} end)
  end

  defp mock_extraction_failure do
    Application.put_env(:rpd_reader, @html_key, fn _cmd, _args -> {"pdftohtml: error\n", 1} end)
    Application.put_env(:rpd_reader, @tsv_key, fn _cmd, _args -> {"", 0} end)
  end

  defp build_mock_tsv(body) do
    header = "level\tpage_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext"

    rows =
      body
      |> String.split(~r/\s+/, trim: true)
      |> Enum.with_index(1)
      |> Enum.map(fn {w, i} -> "5\t1\t1\t1\t#{i}\t10\t100\t50\t14\t95\t#{w}" end)

    ([header] ++ rows) |> Enum.join("\n")
  end

  defp make_temp_pdf do
    path = Path.join(System.tmp_dir!(), "test_pdf_#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.0 fake content")
    path
  end

  defp make_job(job_id, args) do
    %Oban.Job{id: job_id, args: args}
  end

  # ── Task 8.1: flat series, new chapter ──────────────────────────────────────

  describe "perform/1 — flat series, new chapter" do
    test "calls PdfImporter, create_chapter with source pdf, emits 3 logs, broadcasts :completed, deletes file" do
      series =
        series_fixture(%{slug: "import-flat-new-#{System.unique_integer()}", format: "flat"})

      pdf_path = make_temp_pdf()
      mock_extraction("Chapter Title", "Content here.")
      job_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      job =
        make_job(job_id, %{
          "series_id" => series.id,
          "global_number" => 5,
          "volume_id" => nil,
          "volume_number" => nil,
          "pdf_path" => pdf_path
        })

      assert :ok = ImportPdfChapter.perform(job)

      chapter = Catalog.get_chapter(series.slug, 5)
      assert chapter != nil
      assert chapter.title == "Chapter Title"

      chapter_record =
        Repo.one!(from(c in Chapter, where: c.series_id == ^series.id and c.global_number == 5))

      assert chapter_record.source == "pdf"

      # Three log messages emitted
      assert_receive {:scrape_log, ^job_id, %{message: _}}
      assert_receive {:scrape_log, ^job_id, %{message: _}}
      assert_receive {:scrape_log, ^job_id, %{message: _}}

      # :completed broadcast
      assert_receive {:job_state, ^job_id, :completed}

      # Temp file deleted
      refute File.exists?(pdf_path)
    end
  end

  # ── Task 8.2: volumed series ─────────────────────────────────────────────────

  describe "perform/1 — volumed series" do
    test "passes correct volume to create_chapter and creates chapter in volume" do
      series =
        series_fixture(%{slug: "import-vol-#{System.unique_integer()}", format: "volumed"})

      {:ok, volume} = Catalog.create_volume(series, %{number: 2, title: "Vol 2"})
      pdf_path = make_temp_pdf()
      mock_extraction("Vol Chapter", "Vol content.")
      job_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      job =
        make_job(job_id, %{
          "series_id" => series.id,
          "global_number" => nil,
          "volume_id" => volume.id,
          "volume_number" => 3,
          "pdf_path" => pdf_path
        })

      assert :ok = ImportPdfChapter.perform(job)

      chapter = Catalog.get_chapter(series.slug, 2, 3)
      assert chapter != nil
      assert chapter.number == 3
      assert chapter.volume_number == 2

      chapter_record =
        Repo.one!(
          from(c in Chapter,
            where:
              c.series_id == ^series.id and c.volume_id == ^volume.id and c.volume_number == 3
          )
        )

      assert chapter_record.source == "pdf"

      refute File.exists?(pdf_path)
      assert_receive {:job_state, ^job_id, :completed}
    end
  end

  # ── Task 8.3: existing chapter replaced ─────────────────────────────────────

  describe "perform/1 — existing chapter" do
    test "calls update_chapter (not create_chapter) when chapter already exists (flat)" do
      series =
        series_fixture(%{slug: "import-update-flat-#{System.unique_integer()}", format: "flat"})

      {:ok, existing} =
        Catalog.create_chapter(series, nil, %{
          global_number: 7,
          title: "Old Title",
          content: "old content",
          content_html: "<p>old</p>",
          source: "scraped"
        })

      pdf_path = make_temp_pdf()
      mock_extraction("New Title", "New content.")

      job =
        make_job(System.unique_integer([:positive]), %{
          "series_id" => series.id,
          "global_number" => 7,
          "volume_id" => nil,
          "volume_number" => nil,
          "pdf_path" => pdf_path
        })

      assert :ok = ImportPdfChapter.perform(job)

      updated = Catalog.get_chapter(series.slug, 7)
      # Same DB row, updated content
      assert updated.id == existing.id
      assert updated.title == "New Title"

      updated_record = Repo.get!(Chapter, existing.id)
      assert updated_record.source == "pdf"

      refute File.exists?(pdf_path)
    end

    test "calls update_chapter when volumed chapter already exists" do
      series =
        series_fixture(%{slug: "import-update-vol-#{System.unique_integer()}", format: "volumed"})

      {:ok, volume} = Catalog.create_volume(series, %{number: 1, title: "Vol 1"})

      {:ok, existing} =
        Catalog.create_chapter(series, volume, %{
          volume_number: 4,
          title: "Old Vol Title",
          content: "old content",
          content_html: "<p>old</p>",
          source: "scraped"
        })

      pdf_path = make_temp_pdf()
      mock_extraction("Updated Vol Title", "New vol content.")

      job =
        make_job(System.unique_integer([:positive]), %{
          "series_id" => series.id,
          "global_number" => nil,
          "volume_id" => volume.id,
          "volume_number" => 4,
          "pdf_path" => pdf_path
        })

      assert :ok = ImportPdfChapter.perform(job)

      updated = Catalog.get_chapter(series.slug, 1, 4)
      assert updated.id == existing.id
      assert updated.title == "Updated Vol Title"

      refute File.exists?(pdf_path)
    end

    test "still finds and updates existing flat chapter when volume_number is non-nil in args" do
      # Regression: the upload form sends volume_number even for flat series (optional field).
      # find_existing must locate the chapter by series_id+global_number regardless.
      series =
        series_fixture(%{
          slug: "import-update-flat-voln-#{System.unique_integer()}",
          format: "flat"
        })

      {:ok, existing} =
        Catalog.create_chapter(series, nil, %{
          global_number: 12,
          title: "Old Title",
          content: "old content",
          content_html: "<p>old</p>",
          source: "scraped"
        })

      pdf_path = make_temp_pdf()
      mock_extraction("New Title", "New content.")

      # volume_number is non-nil here (as sent by the form for flat series)
      job =
        make_job(System.unique_integer([:positive]), %{
          "series_id" => series.id,
          "global_number" => 12,
          "volume_id" => nil,
          "volume_number" => 5,
          "pdf_path" => pdf_path
        })

      assert :ok = ImportPdfChapter.perform(job)

      updated = Catalog.get_chapter(series.slug, 12)
      assert updated.id == existing.id
      assert updated.title == "New Title"

      refute File.exists?(pdf_path)
    end
  end

  # ── Task 8.4: extraction failure ─────────────────────────────────────────────

  describe "perform/1 — extraction failure" do
    test "logs error, broadcasts :discarded, deletes temp file, returns {:error, reason}" do
      series =
        series_fixture(%{slug: "import-fail-#{System.unique_integer()}", format: "flat"})

      pdf_path = make_temp_pdf()
      mock_extraction_failure()
      job_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      job =
        make_job(job_id, %{
          "series_id" => series.id,
          "global_number" => 1,
          "volume_id" => nil,
          "volume_number" => nil,
          "pdf_path" => pdf_path
        })

      assert {:error, _reason} = ImportPdfChapter.perform(job)

      refute File.exists?(pdf_path)
      assert_receive {:job_state, ^job_id, :discarded}
    end
  end
end
