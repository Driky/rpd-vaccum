defmodule RpdReader.Scrapper.WorkerHelperTest do
  use RpdReader.DataCase, async: false

  alias RpdReader.Scrapper.WorkerHelper

  describe "log/3 (own channel only)" do
    test "broadcasts on own job channel" do
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      WorkerHelper.log(job_id, "info", "hello")

      assert_receive {:scrape_log, ^job_id, %{message: "hello"}}
    end
  end

  describe "log/4 (coordinator propagation)" do
    test "also broadcasts on coordinator channel when coordinator_job_id differs" do
      job_id = System.unique_integer([:positive])
      coordinator_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      WorkerHelper.log(job_id, "info", "from child", coordinator_id)

      assert_receive {:scrape_log, ^coordinator_id, %{message: "from child"}}
    end

    test "coordinator-channel payload uses coordinator_job_id as job_id" do
      job_id = System.unique_integer([:positive])
      coordinator_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      WorkerHelper.log(job_id, "info", "from child", coordinator_id)

      assert_receive {:scrape_log, ^coordinator_id, %{message: "from child"}}
    end

    test "still broadcasts on own channel when coordinator_job_id differs" do
      job_id = System.unique_integer([:positive])
      coordinator_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      WorkerHelper.log(job_id, "info", "own channel", coordinator_id)

      assert_receive {:scrape_log, ^job_id, %{message: "own channel"}}
    end

    test "does not double-broadcast when coordinator_job_id equals job_id" do
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      WorkerHelper.log(job_id, "info", "same id", job_id)

      assert_receive {:scrape_log, ^job_id, %{message: "same id"}}
      refute_receive {:scrape_log, ^job_id, %{message: "same id"}}
    end
  end

  describe "broadcast_state/3 (coordinator propagation)" do
    test "broadcasts on own channel only when called with job_id alone" do
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      WorkerHelper.broadcast_state(job_id, :completed)

      assert_receive {:job_state, ^job_id, :completed}
    end

    test "also broadcasts on coordinator channel when coordinator_job_id differs (task 15.5)" do
      job_id = System.unique_integer([:positive])
      coordinator_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      WorkerHelper.broadcast_state(job_id, :completed, coordinator_id)

      assert_receive {:job_state, ^coordinator_id, :completed}
    end

    test "coordinator-channel payload uses coordinator_job_id as job_id" do
      job_id = System.unique_integer([:positive])
      coordinator_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{coordinator_id}")

      WorkerHelper.broadcast_state(job_id, :completed, coordinator_id)

      assert_receive {:job_state, ^coordinator_id, :completed}
    end

    test "still broadcasts on own channel when coordinator_job_id differs (task 15.5)" do
      job_id = System.unique_integer([:positive])
      coordinator_id = System.unique_integer([:positive])

      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      WorkerHelper.broadcast_state(job_id, :completed, coordinator_id)

      assert_receive {:job_state, ^job_id, :completed}
    end

    test "does not double-broadcast on own channel when coordinator_job_id == job_id (task 15.5)" do
      job_id = System.unique_integer([:positive])
      Phoenix.PubSub.subscribe(RpdReader.PubSub, "scrape:job:#{job_id}")

      WorkerHelper.broadcast_state(job_id, :completed, job_id)

      assert_receive {:job_state, ^job_id, :completed}
      refute_receive {:job_state, ^job_id, :completed}
    end
  end
end
