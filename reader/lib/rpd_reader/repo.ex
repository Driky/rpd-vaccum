defmodule RpdReader.Repo do
  @moduledoc "Ecto repository backed by SQLite3."

  use Ecto.Repo, otp_app: :rpd_reader, adapter: Ecto.Adapters.SQLite3
end
