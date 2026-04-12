defmodule RpdReader.Repo do
  @moduledoc "Ecto repository backed by Postgres."

  use Ecto.Repo, otp_app: :rpd_reader, adapter: Ecto.Adapters.Postgres
end
