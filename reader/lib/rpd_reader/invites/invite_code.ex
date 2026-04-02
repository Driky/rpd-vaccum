defmodule RpdReader.Invites.InviteCode do
  @moduledoc """
  Schema for invite codes used in user self-registration.

  Codes are single-use and have an expiry date set at creation.
  They can also be invalidated by an admin before use.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias RpdReader.Accounts.User

  @type t() :: %__MODULE__{}

  schema "invite_codes" do
    field(:code, :string)
    field(:expires_at, :utc_datetime)
    field(:invalidated_at, :utc_datetime)
    field(:expires_in_days, :integer, virtual: true)

    belongs_to(:created_by, User, foreign_key: :created_by_user_id)
    belongs_to(:used_by, User, foreign_key: :used_by_user_id)

    timestamps(type: :utc_datetime)
  end

  # Unambiguous alphabet: no 0/O, 1/I/L confusion
  @alphabet ~c"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

  @doc """
  Changeset for creating a new invite code.

  Expects `expires_in_days` (integer 1–365). Generates the code
  and computes `expires_at` automatically.
  """
  @spec creation_changeset(t(), map()) :: Ecto.Changeset.t()
  def creation_changeset(ic, attrs) do
    ic
    |> cast(attrs, [:expires_in_days])
    |> validate_required([:expires_in_days])
    |> validate_number(:expires_in_days, greater_than: 0, less_than_or_equal_to: 365)
    |> put_generated_code()
    |> put_expiry()
  end

  @doc """
  Changeset that marks the invite code as used by the given user.
  """
  @spec use_changeset(t(), User.t()) :: Ecto.Changeset.t()
  def use_changeset(ic, user) do
    change(ic, used_by_user_id: user.id)
  end

  @doc """
  Returns the current status of an invite code.

  Possible values: `:valid`, `:used`, `:expired`, `:invalidated`.
  Checks are in priority order: invalidated > used > expired > valid.
  """
  @spec status(t()) :: :valid | :used | :expired | :invalidated
  def status(ic) do
    cond do
      ic.invalidated_at != nil -> :invalidated
      ic.used_by_user_id != nil -> :used
      DateTime.before?(ic.expires_at, DateTime.utc_now(:second)) -> :expired
      true -> :valid
    end
  end

  defp put_generated_code(changeset) do
    put_change(changeset, :code, generate_code())
  end

  defp put_expiry(changeset) do
    case get_change(changeset, :expires_in_days) do
      nil ->
        changeset

      days ->
        expires_at = DateTime.add(DateTime.utc_now(:second), days, :day)
        put_change(changeset, :expires_at, expires_at)
    end
  end

  defp generate_code do
    part = fn -> Enum.map_join(1..4, fn _ -> <<Enum.random(@alphabet)>> end) end
    "#{part.()}-#{part.()}"
  end
end
