defmodule RpdReader.InvitesFixtures do
  @moduledoc """
  Test helpers for creating invite code entities via `RpdReader.Invites`.
  """

  alias RpdReader.Invites
  alias RpdReader.Invites.InviteCode
  alias RpdReader.Repo

  @doc "Creates an admin user suitable for fixture use."
  def admin_fixture do
    {:ok, user} =
      RpdReader.Accounts.register_admin(%{
        email: "admin#{System.unique_integer()}@example.com",
        password: "hello world 123!"
      })

    user
  end

  @doc """
  Creates a valid invite code with a 7-day expiry.
  Accepts optional attribute overrides (e.g. `expires_in_days: 30`).
  """
  def invite_code_fixture(attrs \\ %{}) do
    admin = admin_fixture()
    {:ok, ic} = Invites.create_invite_code(admin, Map.merge(%{expires_in_days: 7}, attrs))
    ic
  end

  @doc "Creates an invite code whose `expires_at` is in the past."
  def expired_invite_code_fixture do
    {:ok, ic} = Invites.create_invite_code(admin_fixture(), %{expires_in_days: 1})
    past = DateTime.add(DateTime.utc_now(:second), -2, :day)
    Repo.update!(Ecto.Changeset.change(ic, expires_at: past))
  end

  @doc "Creates an invite code that has already been redeemed."
  def used_invite_code_fixture do
    admin = admin_fixture()
    {:ok, ic} = Invites.create_invite_code(admin, %{expires_in_days: 7})

    {:ok, _user} =
      Invites.register_with_invite(ic.code, %{
        email: "used_by#{System.unique_integer()}@example.com",
        password: "hello world 123!",
        password_confirmation: "hello world 123!"
      })

    Repo.get!(InviteCode, ic.id)
  end

  @doc "Creates a valid invite code and then invalidates it."
  def invalidated_invite_code_fixture do
    ic = invite_code_fixture()
    {:ok, invalidated} = Invites.invalidate_invite_code(ic)
    invalidated
  end
end
