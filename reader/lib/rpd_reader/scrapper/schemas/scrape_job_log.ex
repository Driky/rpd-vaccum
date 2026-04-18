defmodule RpdReader.Scrapper.Schemas.ScrapeJobLog do
  @moduledoc "Ecto schema for per-job log lines."

  use Ecto.Schema
  import Ecto.Changeset

  @type t() :: %__MODULE__{}

  schema "scrape_job_logs" do
    field(:oban_job_id, :integer)
    field(:level, :string)
    field(:message, :string)
    field(:logged_at, :utc_datetime_usec)
  end

  @doc "Changeset for inserting a log line."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(log, attrs) do
    log
    |> cast(attrs, [:oban_job_id, :level, :message, :logged_at])
    |> validate_required([:oban_job_id, :level, :message, :logged_at])
    |> validate_inclusion(:level, ["info", "success", "warn", "error"])
  end
end
