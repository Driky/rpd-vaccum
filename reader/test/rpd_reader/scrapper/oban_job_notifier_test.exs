defmodule RpdReader.Scrapper.ObanJobNotifierTest do
  use RpdReader.DataCase, async: false

  alias RpdReader.Scrapper.ObanJobNotifier

  defp emit_oban_exception(job, state) do
    :telemetry.execute(
      [:oban, :job, :exception],
      %{duration: 100},
      %{job: job, state: state, kind: :error, reason: "boom", stacktrace: []}
    )
  end

  defp make_job(args) do
    %Oban.Job{
      id: System.unique_integer([:positive]),
      worker: "Elixir.RpdReader.Scrapper.Workers.FetchChapterList",
      args: args
    }
  end

  setup do
    {:ok, pid} = start_supervised(ObanJobNotifier)
    {:ok, pid: pid}
  end

  describe "telemetry handler" do
    # task 3.1 scenario 1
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

    # task 3.1 scenario 2
    test "non-discard exception event (failure) does not broadcast" do
      coordinator_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      job = make_job(%{"coordinator_job_id" => coordinator_id})

      emit_oban_exception(job, :failure)

      refute_receive {:scrape_log, _, _}
      refute_receive {:job_state, _, _}
    end

    # task 3.1 scenario 3
    test "discard event without coordinator_job_id does not broadcast" do
      job = make_job(%{})

      topic = "scrape:job:orphan-test"
      Phoenix.PubSub.subscribe(RpdReader.PubSub, topic)

      emit_oban_exception(job, :discard)

      refute_receive {:scrape_log, _, _}
      refute_receive {:job_state, _, _}
    end

    # task 3.1 scenario 4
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
