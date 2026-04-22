defmodule RpdReader.Scrapper.ObanJobNotifierTest do
  use RpdReader.DataCase, async: false

  import Ecto.Query

  alias RpdReader.Scrapper.Schemas.ScrapeJobLog

  defp emit_oban_exception(job, state) do
    :telemetry.execute(
      [:oban, :job, :exception],
      %{duration: 100},
      %{job: job, state: state, kind: :error, reason: "boom", stacktrace: []}
    )
  end

  defp emit_oban_exception_with_reason(job, state, reason) do
    :telemetry.execute(
      [:oban, :job, :exception],
      %{duration: 100},
      %{job: job, state: state, kind: :error, reason: reason, stacktrace: []}
    )
  end

  defp make_job(args) do
    %Oban.Job{
      id: System.unique_integer([:positive]),
      worker: "Elixir.RpdReader.Scrapper.Workers.FetchChapterList",
      args: args
    }
  end

  # ObanJobNotifier is started by the Application; no setup needed

  describe "telemetry handler" do
    # scenario: child job with coordinator_job_id
    test "discard event with coordinator_job_id broadcasts scrape_log and job_state" do
      coordinator_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = make_job(%{"coordinator_job_id" => coordinator_id})

      emit_oban_exception(job, :discard)

      assert_receive {:scrape_log, ^coordinator_id, %{level: "error", message: message}}
      assert message =~ "FetchChapterList"
      assert message =~ "discarded"

      job_id = job.id
      assert_receive {:job_state, ^job_id, :discarded}
    end

    # scenario: non-discard is ignored
    test "non-discard exception event (failure) does not broadcast" do
      coordinator_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = make_job(%{"coordinator_job_id" => coordinator_id})

      emit_oban_exception(job, :failure)

      refute_receive {:scrape_log, _, _}
      refute_receive {:job_state, _, _}
    end

    # task 1.1 — coordinator-level job (no coordinator_job_id) uses own channel
    test "discard without coordinator_job_id broadcasts to own channel and writes log row" do
      job = make_job(%{})
      job_id = job.id
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      emit_oban_exception(job, :discard)

      assert_receive {:scrape_log, ^job_id, %{level: "error", message: _}}
      assert_receive {:job_state, ^job_id, :discarded}

      log_count =
        Repo.aggregate(from(l in ScrapeJobLog, where: l.oban_job_id == ^job_id), :count)

      assert log_count == 1
    end

    # task 1.2 — exception message in broadcast, not just "discarded after N attempts"
    test "discard message contains Exception.message(reason)" do
      coordinator_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = make_job(%{"coordinator_job_id" => coordinator_id})
      reason = %FunctionClauseError{module: SomeModule, function: :foo, arity: 1}

      emit_oban_exception_with_reason(job, :discard, reason)

      assert_receive {:scrape_log, ^coordinator_id, %{level: "error", message: message}}
      assert message =~ Exception.message(reason)
      refute message =~ "discarded after"
    end

    # scenario: worker short name in log message
    test "worker short name appears in log message" do
      coordinator_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = %Oban.Job{
        id: System.unique_integer([:positive]),
        worker: "Elixir.RpdReader.Scrapper.Workers.FetchChapterList",
        args: %{"coordinator_job_id" => coordinator_id}
      }

      emit_oban_exception(job, :discard)

      assert_receive {:scrape_log, _, %{message: message}}
      assert message =~ "FetchChapterList"
    end
  end
end
