defmodule RpdReader.AppSettings do
  @moduledoc """
  Simple key-value store for application-level configuration, backed by SQLite.

  Used for persisting OAuth tokens and other settings that should not live
  in environment variables or be reset on deploy.
  """

  import Ecto.Query

  alias RpdReader.Repo

  @doc "Returns the value stored under `key`, or `nil` if not set."
  @spec get(String.t()) :: String.t() | nil
  def get(key) do
    Repo.one(from(s in "app_settings", where: s.key == ^key, select: s.value))
  end

  @doc "Stores `value` under `key`. Inserts or replaces any existing row."
  @spec put(String.t(), String.t()) :: :ok
  def put(key, value) do
    Repo.insert_all(
      "app_settings",
      [%{key: key, value: value}],
      on_conflict: {:replace, [:value]},
      conflict_target: :key
    )

    :ok
  end

  @doc "Deletes the entry for `key`. No-op if the key does not exist."
  @spec delete(String.t()) :: :ok
  def delete(key) do
    Repo.delete_all(from(s in "app_settings", where: s.key == ^key))
    :ok
  end
end
