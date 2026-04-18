defmodule RpdReader.Auth.UserPasskey do
  @moduledoc "Schema for WebAuthn (passkey) credentials registered by a user."

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:credential_id, :binary, autogenerate: false}
  schema "user_passkeys" do
    field(:public_key, :binary)
    field(:sign_count, :integer, default: 0)
    field(:label, :string, default: "Passkey")

    belongs_to(:user, RpdReader.Accounts.User)

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(passkey, attrs) do
    passkey
    |> cast(attrs, [:user_id, :credential_id, :public_key, :sign_count, :label])
    |> validate_required([:user_id, :credential_id, :public_key])
  end
end
