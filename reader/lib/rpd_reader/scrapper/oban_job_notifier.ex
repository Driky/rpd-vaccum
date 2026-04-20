defmodule RpdReader.Scrapper.ObanJobNotifier do
  @moduledoc """
  GenServer that forwards Oban job discard events to coordinator PubSub channels.

  Attaches a telemetry handler for `[:oban, :job, :exception]` on startup.
  When a job reaches `:discard` state and has a `coordinator_job_id` in its args,
  broadcasts `:scrape_log` and `:job_state` to the coordinator's PubSub topic.
  """

  use GenServer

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
  def handle_oban_exception(_event, _measurements, %{job: job, state: :discard}, _config) do
    case job.args["coordinator_job_id"] do
      nil ->
        :ok

      coordinator_id ->
        short_name = job.worker |> String.split(".") |> List.last()
        attempt = job.attempt || 1

        message =
          "[#{short_name}] job #{job.id} discarded after #{attempt} attempt(s)"

        Phoenix.PubSub.broadcast(
          RpdReader.PubSub,
          "scrape:job:#{coordinator_id}",
          {:scrape_log, coordinator_id, %{level: "error", message: message}}
        )

        Phoenix.PubSub.broadcast(
          RpdReader.PubSub,
          "scrape:job:#{coordinator_id}",
          {:job_state, job.id, :discarded}
        )
    end
  end

  def handle_oban_exception(_event, _measurements, _metadata, _config), do: :ok

  @impl GenServer
  def terminate(_reason, _state) do
    :telemetry.detach(@handler_id)
    :ok
  end
end
