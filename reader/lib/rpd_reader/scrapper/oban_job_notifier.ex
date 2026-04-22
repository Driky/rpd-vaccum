defmodule RpdReader.Scrapper.ObanJobNotifier do
  @moduledoc """
  GenServer that forwards Oban job discard events to coordinator PubSub channels.

  Attaches a telemetry handler for `[:oban, :job, :exception]` on startup.
  When a job reaches `:discard` state, determines the target channel as
  `coordinator_job_id || job.id`, writes a `scrape_job_log` row via
  `WorkerHelper.log/4`, and broadcasts `:job_state` to the target topic.
  """

  use GenServer

  alias RpdReader.Scrapper.WorkerHelper

  @handler_id "rpd-reader-oban-job-notifier"
  @event [:oban, :job, :exception]

  @doc false
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl GenServer
  def init(_opts) do
    :telemetry.attach(@handler_id, @event, &__MODULE__.handle_oban_exception/4, nil)
    {:ok, %{}}
  end

  @doc false
  def handle_oban_exception(
        _event,
        _measurements,
        %{job: job, state: :discard, reason: reason},
        _config
      ) do
    target_id = job.args["coordinator_job_id"] || job.id
    short_name = job.worker |> String.split(".") |> List.last()

    reason_msg =
      if is_exception(reason), do: Exception.message(reason), else: inspect(reason)

    message = "[#{short_name}] job #{job.id} discarded: #{reason_msg}"

    WorkerHelper.log(target_id, "error", message)

    Phoenix.PubSub.broadcast(
      RpdReader.PubSub,
      "scrape:job:#{target_id}",
      {:job_state, job.id, :discarded}
    )
  end

  def handle_oban_exception(_event, _measurements, _metadata, _config), do: :ok

  @impl GenServer
  def terminate(_reason, _state) do
    :telemetry.detach(@handler_id)
    :ok
  end
end
