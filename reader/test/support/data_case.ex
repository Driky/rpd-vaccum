defmodule RpdReader.DataCase do
  @moduledoc """
  This module defines the setup for tests requiring
  access to the application's data layer.

  You may define functions here to be used as helpers in
  your tests. See `errors_on/1` for example.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      alias RpdReader.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import RpdReader.DataCase
    end
  end

  setup tags do
    RpdReader.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  Sets up the sandbox based on the test tags.
  """
  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(RpdReader.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert errors_on(changeset) == %{age: ["is invalid"], name: ["can't be blank"]}
  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
