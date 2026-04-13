defmodule RpdReaderWeb.JobsLive do
  @moduledoc """
  Live view for monitoring Oban scrape jobs.

  - `:index` — paginated list of all scrape jobs, sorted by insertion time descending.
  - `:show` — detail view for a single job: log lines (loaded on mount, streamed live),
    child jobs from `scrape_job_lineage`, Oban error list, and a "Retry" button for
    discarded jobs.
  """

  use RpdReaderWeb, :live_view

  import Ecto.Query, warn: false

  alias RpdReader.Repo
  alias RpdReader.Scrapper.Schemas.ScrapeJobLog

  @scrape_worker_prefix "RpdReader.Scrapper.Workers."

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Jobs")
     |> assign(:jobs, [])
     |> assign(:job, nil)
     |> assign(:job_logs, [])
     |> assign(:child_jobs, [])
     |> assign(:job_state, nil)}
  end

  @impl Phoenix.LiveView
  def handle_params(%{"id" => id_str}, _uri, socket) do
    job_id = String.to_integer(id_str)
    job = load_job(job_id)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")
    end

    logs = load_logs(job_id)
    children = load_children(job_id)

    {:noreply,
     socket
     |> assign(:live_action, :show)
     |> assign(:job, job)
     |> assign(:job_state, job && job.state)
     |> assign(:job_logs, logs)
     |> assign(:child_jobs, children)}
  end

  def handle_params(_params, _uri, socket) do
    jobs = list_jobs()
    {:noreply, socket |> assign(:live_action, :index) |> assign(:jobs, jobs)}
  end

  @impl Phoenix.LiveView
  def handle_event("retry", _params, %{assigns: %{job: job}} = socket) when not is_nil(job) do
    # Oban stores worker names via inspect/1 (no "Elixir." prefix), but BEAM atoms use "Elixir." prefix
    worker_atom_str =
      case job.worker do
        "Elixir." <> _ -> job.worker
        name -> "Elixir." <> name
      end

    worker_module = String.to_existing_atom(worker_atom_str)

    {:ok, _new_job} = worker_module.new(job.args) |> Oban.insert()

    {:noreply, put_flash(socket, :info, "Job re-enqueued.")}
  end

  @impl Phoenix.LiveView
  def handle_info(
        {:scrape_log, job_id, %{message: message}},
        %{assigns: %{job: %{id: job_id}}} = socket
      ) do
    logs = socket.assigns.job_logs ++ [message]
    {:noreply, assign(socket, :job_logs, logs)}
  end

  def handle_info(
        {:job_state, job_id, new_state},
        %{assigns: %{job: %{id: job_id}}} = socket
      ) do
    {:noreply, assign(socket, :job_state, new_state)}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <div class="min-h-screen" style="background-color: var(--reader-bg)">
      <div class="max-w-4xl mx-auto px-4 py-12">
        <%!-- Flash --%>
        <%= if Phoenix.Flash.get(@flash, :info) do %>
          <div
            class="mb-4 rounded-lg px-4 py-3 text-sm"
            style="background-color: #dcfce7; color: #166534"
            role="alert"
          >
            {Phoenix.Flash.get(@flash, :info)}
          </div>
        <% end %>

        <%!-- Header --%>
        <div class="flex items-center justify-between mb-8">
          <div>
            <.link
              navigate={~p"/scrapper"}
              class="text-sm hover:underline mb-3 inline-block"
              style="color: var(--reader-accent)"
            >
              ← Scrapper
            </.link>
            <h1 class="text-3xl font-bold" style="color: var(--reader-fg)">Jobs</h1>
          </div>
        </div>

        <%= if @live_action == :index do %>
          {render_list(assigns)}
        <% else %>
          {render_detail(assigns)}
        <% end %>
      </div>
    </div>
    """
  end

  # ── Private rendering helpers ─────────────────────────────────────────────

  defp render_list(assigns) do
    ~H"""
    <%= if @jobs == [] do %>
      <div
        class="rounded-lg p-8 text-center"
        style="background-color: var(--reader-surface); color: var(--reader-fg-muted)"
      >
        <p>No scrape jobs found.</p>
      </div>
    <% else %>
      <div
        class="rounded-lg overflow-hidden"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      >
        <table class="w-full text-sm">
          <thead>
            <tr style="border-bottom: 1px solid var(--reader-border)">
              <th class="px-4 py-3 text-left font-semibold" style="color: var(--reader-fg)">
                Worker
              </th>
              <th class="px-4 py-3 text-left font-semibold" style="color: var(--reader-fg)">State</th>
              <th class="px-4 py-3 text-left font-semibold" style="color: var(--reader-fg)">
                Attempts
              </th>
              <th class="px-4 py-3 text-left font-semibold" style="color: var(--reader-fg)">
                Inserted
              </th>
            </tr>
          </thead>
          <tbody>
            <%= for job <- @jobs do %>
              <tr
                style="border-bottom: 1px solid var(--reader-border); cursor: pointer"
                phx-click={JS.navigate(~p"/jobs/#{job.id}")}
              >
                <td class="px-4 py-3" style="color: var(--reader-fg)">
                  {worker_short_name(job.worker)}
                </td>
                <td class="px-4 py-3">
                  <span class={state_badge_class(job.state)}>{job.state}</span>
                </td>
                <td class="px-4 py-3" style="color: var(--reader-fg-muted)">
                  {job.attempt}/{job.max_attempts}
                </td>
                <td class="px-4 py-3" style="color: var(--reader-fg-muted)">
                  {format_datetime(job.inserted_at)}
                </td>
              </tr>
            <% end %>
          </tbody>
        </table>
      </div>
    <% end %>
    """
  end

  defp render_detail(assigns) do
    ~H"""
    <%= if is_nil(@job) do %>
      <div class="text-center" style="color: var(--reader-fg-muted)">Job not found.</div>
    <% else %>
      <%!-- Job header --%>
      <div
        class="rounded-lg p-6 mb-6"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      >
        <div class="flex items-center justify-between mb-4">
          <h2 class="text-xl font-semibold" style="color: var(--reader-fg)">
            {worker_short_name(@job.worker)} #{@job.id}
          </h2>
          <span class={state_badge_class(@job_state || @job.state)}>
            {@job_state || @job.state}
          </span>
        </div>
        <dl class="text-sm grid grid-cols-2 gap-2" style="color: var(--reader-fg-muted)">
          <dt>Queue</dt>
          <dd>{@job.queue}</dd>
          <dt>Attempts</dt>
          <dd>{@job.attempt}/{@job.max_attempts}</dd>
          <dt>Inserted</dt>
          <dd>{format_datetime(@job.inserted_at)}</dd>
          <%= if @job.state == "retryable" do %>
            <dt>Next retry</dt>
            <dd>{format_datetime(@job.scheduled_at)}</dd>
          <% end %>
        </dl>

        <%!-- Retry button (discarded only) --%>
        <%= if (@job_state || @job.state) == "discarded" do %>
          <button
            phx-click="retry"
            class="mt-4 px-4 py-2 rounded text-sm font-medium"
            style="background-color: var(--reader-accent); color: #fff"
          >
            Retry
          </button>
        <% end %>
      </div>

      <%!-- Live log --%>
      <div
        class="rounded-lg p-4 mb-6"
        style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
      >
        <h3 class="text-sm font-semibold mb-3" style="color: var(--reader-fg)">Log</h3>
        <div
          id="job-log"
          class="overflow-y-auto font-mono text-xs rounded p-3"
          style="background-color: var(--reader-bg); color: var(--reader-fg-muted); max-height: 20rem"
        >
          <%= if @job_logs == [] do %>
            <span style="color: var(--reader-fg-muted)">No log entries.</span>
          <% else %>
            <%= for line <- @job_logs do %>
              <div>{line}</div>
            <% end %>
          <% end %>
        </div>
      </div>

      <%!-- Oban errors --%>
      <%= if @job.errors != [] do %>
        <div
          class="rounded-lg p-4 mb-6"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h3 class="text-sm font-semibold mb-3" style="color: var(--reader-fg)">Errors</h3>
          <%= for {err, idx} <- Enum.with_index(@job.errors, 1) do %>
            <div class="text-xs mb-2 font-mono" style="color: #b91c1c">
              <span style="color: var(--reader-fg-muted)">Attempt {idx}:</span>
              {err["error"] || err["message"] || inspect(err)}
            </div>
          <% end %>
        </div>
      <% end %>

      <%!-- Child jobs --%>
      <%= if @child_jobs != [] do %>
        <div
          class="rounded-lg p-4"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h3 class="text-sm font-semibold mb-3" style="color: var(--reader-fg)">Child Jobs</h3>
          <div class="space-y-2">
            <%= for child <- @child_jobs do %>
              <.link
                navigate={~p"/jobs/#{child.id}"}
                class="flex items-center justify-between rounded p-2 hover:opacity-80"
                style="background-color: var(--reader-bg)"
              >
                <span class="text-sm" style="color: var(--reader-fg)">
                  #{child.id} {worker_short_name(child.worker)}
                </span>
                <span class={state_badge_class(child.state)}>{child.state}</span>
              </.link>
            <% end %>
          </div>
        </div>
      <% end %>
    <% end %>
    """
  end

  # ── Private data helpers ──────────────────────────────────────────────────

  @spec list_jobs() :: [map()]
  defp list_jobs do
    Repo.all(
      from(j in "oban_jobs",
        where: like(j.worker, ^"#{@scrape_worker_prefix}%"),
        order_by: [desc: j.inserted_at],
        limit: 200,
        select: %{
          id: j.id,
          worker: j.worker,
          queue: j.queue,
          state: j.state,
          attempt: j.attempt,
          max_attempts: j.max_attempts,
          inserted_at: j.inserted_at,
          scheduled_at: j.scheduled_at,
          args: j.args
        }
      )
    )
  end

  @spec load_job(integer()) :: map() | nil
  defp load_job(job_id) do
    Repo.one(
      from(j in "oban_jobs",
        where: j.id == ^job_id,
        select: %{
          id: j.id,
          worker: j.worker,
          queue: j.queue,
          state: j.state,
          attempt: j.attempt,
          max_attempts: j.max_attempts,
          inserted_at: j.inserted_at,
          scheduled_at: j.scheduled_at,
          args: j.args,
          errors: j.errors
        }
      )
    )
  end

  @spec load_logs(integer()) :: [String.t()]
  defp load_logs(job_id) do
    Repo.all(
      from(l in ScrapeJobLog,
        where: l.oban_job_id == ^job_id,
        order_by: [asc: l.logged_at],
        select: l.message
      )
    )
  end

  @spec load_children(integer()) :: [map()]
  defp load_children(job_id) do
    Repo.all(
      from(j in "oban_jobs",
        join: lin in "scrape_job_lineage",
        on: lin.child_job_id == j.id,
        where: lin.parent_job_id == ^job_id,
        select: %{
          id: j.id,
          worker: j.worker,
          state: j.state
        }
      )
    )
  end

  @spec worker_short_name(String.t()) :: String.t()
  defp worker_short_name(worker) do
    worker
    |> String.replace_prefix(@scrape_worker_prefix, "")
    |> String.replace_prefix("Elixir.", "")
  end

  @spec state_badge_class(String.t() | atom()) :: String.t()
  defp state_badge_class(state) do
    base = "px-2 py-0.5 rounded-full text-xs font-medium"

    colour =
      case to_string(state) do
        "completed" -> "background-color: #dcfce7; color: #166534"
        "executing" -> "background-color: #dbeafe; color: #1e40af"
        "discarded" -> "background-color: #fee2e2; color: #991b1b"
        "retryable" -> "background-color: #fef3c7; color: #92400e"
        _ -> "background-color: var(--reader-border); color: var(--reader-fg-muted)"
      end

    "#{base}\" style=\"#{colour}"
  end

  @spec format_datetime(DateTime.t() | NaiveDateTime.t() | nil) :: String.t()
  defp format_datetime(nil), do: "—"

  defp format_datetime(%DateTime{} = dt) do
    Calendar.strftime(dt, "%Y-%m-%d %H:%M:%S")
  end

  defp format_datetime(%NaiveDateTime{} = ndt) do
    Calendar.strftime(ndt, "%Y-%m-%d %H:%M:%S")
  end
end
