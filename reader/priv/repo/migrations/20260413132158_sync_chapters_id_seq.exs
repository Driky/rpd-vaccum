defmodule RpdReader.Repo.Migrations.SyncChaptersIdSeq do
  @moduledoc """
  Resets chapters_id_seq to max(id) so new inserts do not conflict with rows
  that were populated outside the sequence (e.g. via pg_restore or SeedFromFiles).
  Safe to run multiple times — setval/2 is idempotent.
  """
  use Ecto.Migration

  def up do
    execute "SELECT setval('chapters_id_seq', GREATEST(COALESCE((SELECT MAX(id) FROM chapters), 1), 1))"
  end

  def down, do: :ok
end
