defmodule RpdReaderWeb.PdfImportLive do
  @moduledoc """
  PDF chapter import page for a single series (admin only).

  Receives `:slug` via URL params. Allows uploading a PDF file which is
  processed by `ImportPdfChapter`. Live log and status are streamed via PubSub
  on `"scrape:job:<id>"` while the job runs.
  """

  use RpdReaderWeb, :live_view

  import RpdReaderWeb.AdminComponents

  alias RpdReader.Catalog
  alias RpdReader.Scrapper.Workers.ImportPdfChapter

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "PDF Import")
     |> assign(:series, nil)
     |> assign(:upload_series_format, nil)
     |> assign(:upload_form, nil)
     |> assign(:pdf_job_id, nil)
     |> assign(:pdf_log, [])
     |> assign(:pdf_status, nil)
     |> allow_upload(:chapter_pdf, accept: ~w(.pdf), max_entries: 1)}
  end

  @impl Phoenix.LiveView
  def handle_params(%{"slug" => slug}, _uri, socket) do
    case Catalog.get_series_meta(slug) do
      nil ->
        {:noreply, push_navigate(socket, to: ~p"/admin/series")}

      series_info ->
        form =
          to_form(%{"global_number" => "", "vol_number" => "", "volume_number" => ""},
            as: :upload
          )

        {:noreply,
         socket
         |> assign(:page_title, "PDF Import — #{series_info.title}")
         |> assign(:series, %{
           id: series_info.id,
           title: series_info.title,
           format: series_info.format,
           slug: series_info.slug
         })
         |> assign(:upload_series_format, series_info.format)
         |> assign(:upload_form, form)
         |> assign(:pdf_job_id, nil)
         |> assign(:pdf_log, [])
         |> assign(:pdf_status, nil)}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("validate_upload", %{"upload" => params}, socket) do
    form = to_form(params, as: :upload)
    {:noreply, assign(socket, :upload_form, form)}
  end

  def handle_event("process_upload", %{"upload" => params}, socket) do
    series = socket.assigns.series
    format = socket.assigns.upload_series_format
    global_number = parse_int(params["global_number"])
    vol_number = parse_int(params["vol_number"])
    volume_number = parse_int(params["volume_number"])

    volume_id =
      if format == "volumed" and vol_number do
        Catalog.get_volume_by!(series.id, vol_number).id
      end

    stable_paths =
      consume_uploaded_entries(socket, :chapter_pdf, fn %{path: tmp_path}, _entry ->
        stable =
          Path.join(System.tmp_dir!(), "pdf_import_#{System.unique_integer([:positive])}.pdf")

        File.cp!(tmp_path, stable)
        {:ok, stable}
      end)

    case stable_paths do
      [stable_path] ->
        {:ok, job} =
          ImportPdfChapter.new(%{
            "series_id" => series.id,
            "global_number" => global_number,
            "volume_id" => volume_id,
            "volume_number" => volume_number,
            "pdf_path" => stable_path
          })
          |> Oban.insert()

        Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job.id}")

        {:noreply,
         socket
         |> assign(:pdf_job_id, job.id)
         |> assign(:pdf_log, [])
         |> assign(:pdf_status, :running)}

      [] ->
        {:noreply, put_flash(socket, :error, "No PDF file selected.")}
    end
  end

  @impl Phoenix.LiveView
  def handle_info({:scrape_log, _job_id, %{level: level, message: msg}}, socket) do
    {:noreply, update(socket, :pdf_log, &(&1 ++ [%{level: level, message: msg}]))}
  end

  def handle_info({:job_state, _job_id, :completed}, socket) do
    {:noreply, assign(socket, :pdf_status, {:done, :ok})}
  end

  def handle_info({:job_state, _job_id, :discarded}, socket) do
    {:noreply, assign(socket, :pdf_status, {:done, :error})}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-lg mx-auto px-4 py-12">
        <%!-- Header --%>
        <div class="mb-8">
          <.link
            navigate={~p"/admin/series/#{@series && @series.slug}"}
            class="text-sm hover:underline mb-3 inline-block"
            style="color: var(--reader-accent)"
          >
            ← Series Management
          </.link>
          <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">
            Add Chapter via PDF
          </h1>
          <%= if @series do %>
            <p class="text-sm mt-1" style="color: var(--reader-fg-muted)">{@series.title}</p>
          <% end %>
        </div>

        <%!-- Flash --%>
        <.flash kind={:error} flash={@flash} />

        <div
          class="rounded-xl p-6"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <%= if @pdf_status do %>
            <.log_viewer log={@pdf_log} status={@pdf_status} id="pdf-log-viewer" />
            <%= if @pdf_status == {:done, :ok} do %>
              <div class="mb-3 p-3 rounded-lg bg-green-50 border border-green-300">
                <p class="text-sm font-medium text-green-800">Chapter imported successfully.</p>
              </div>
            <% end %>
            <%= if @pdf_status == {:done, :error} do %>
              <div class="mb-3 p-3 rounded-lg bg-red-50 border border-red-300">
                <p class="text-sm font-medium text-red-800">
                  Import failed — see log above for details.
                </p>
              </div>
            <% end %>
            <div class="flex justify-end">
              <.link
                navigate={~p"/admin/series/#{@series && @series.slug}"}
                class={[
                  "px-4 py-2 rounded-lg text-sm font-medium transition-opacity",
                  @pdf_status == :running && "opacity-50 pointer-events-none"
                ]}
                style="background-color: var(--reader-border); color: var(--reader-fg)"
              >
                ← Back to Series Management
              </.link>
            </div>
          <% else %>
            <.upload_form
              upload_form={@upload_form}
              upload_series_format={@upload_series_format}
              uploads={@uploads}
              back_url={@series && ~p"/admin/series/#{@series.slug}"}
            />
          <% end %>
        </div>
      </div>
    </div>
    """
  end

  # ── Function components ────────────────────────────────────────────────────

  attr :upload_form, :any, required: true
  attr :upload_series_format, :string, required: true
  attr :uploads, :map, required: true
  attr :back_url, :string, default: "/admin/series"

  defp upload_form(assigns) do
    ~H"""
    <.form
      for={@upload_form}
      id="upload-chapter-form"
      phx-submit="process_upload"
      phx-change="validate_upload"
    >
      <div class="mb-4">
        <label class="block text-sm font-medium mb-2" style="color: var(--reader-fg)">
          PDF File
        </label>
        <div
          class="rounded-lg p-4 text-center border-2 border-dashed"
          style="border-color: var(--reader-border)"
          phx-drop-target={@uploads.chapter_pdf.ref}
        >
          <label class="cursor-pointer text-sm" style="color: var(--reader-accent)">
            <.live_file_input upload={@uploads.chapter_pdf} class="hidden" />
            Click to select or drag a PDF here
          </label>
          <%= for entry <- @uploads.chapter_pdf.entries do %>
            <p class="mt-2 text-sm" style="color: var(--reader-fg)">{entry.client_name}</p>
            <%= for err <- upload_errors(@uploads.chapter_pdf, entry) do %>
              <p class="text-sm text-red-500">{error_to_string(err)}</p>
            <% end %>
          <% end %>
        </div>
      </div>
      <%= if @upload_series_format == "volumed" do %>
        <div class="mb-4">
          <.input field={@upload_form[:vol_number]} type="number" label="Volume Number" min="1" />
        </div>
        <div class="mb-6">
          <.input
            field={@upload_form[:volume_number]}
            type="number"
            label="Chapter Number (within volume)"
            min="1"
          />
        </div>
      <% else %>
        <div class="mb-4">
          <.input
            field={@upload_form[:global_number]}
            type="number"
            label="Chapter Number (global)"
            min="1"
          />
        </div>
        <div class="mb-6">
          <.input
            field={@upload_form[:volume_number]}
            type="number"
            label="Volume Chapter Number (optional)"
            min="1"
          />
        </div>
      <% end %>
      <div class="flex justify-end gap-3">
        <.link
          navigate={@back_url}
          class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-70"
          style="background-color: var(--reader-border); color: var(--reader-fg)"
        >
          Cancel
        </.link>
        <button
          type="submit"
          class="px-4 py-2 rounded-lg text-sm font-medium transition-opacity hover:opacity-80"
          style="background-color: var(--reader-accent); color: #fff"
        >
          Process PDF
        </button>
      </div>
    </.form>
    """
  end

  # ── Private helpers ────────────────────────────────────────────────────────

  @spec parse_int(String.t() | nil) :: pos_integer() | nil
  defp parse_int(nil), do: nil
  defp parse_int(""), do: nil

  defp parse_int(str) do
    case Integer.parse(str) do
      {n, _} -> n
      :error -> nil
    end
  end

  @spec error_to_string(atom()) :: String.t()
  defp error_to_string(:too_large), do: "File too large"
  defp error_to_string(:not_accepted), do: "Only PDF files are accepted"
  defp error_to_string(:too_many_files), do: "Only one file at a time"
  defp error_to_string(err), do: "Upload error: #{inspect(err)}"
end
