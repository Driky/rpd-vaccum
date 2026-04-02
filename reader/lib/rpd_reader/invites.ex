defmodule RpdReader.Invites do
  @moduledoc """
  Context for managing single-use invite codes.

  Admins create codes; new users consume a code to self-register.
  """

  import Ecto.Query, warn: false

  alias Ecto.Multi
  alias RpdReader.Accounts.User
  alias RpdReader.Invites.InviteCode
  alias RpdReader.Repo

  @doc """
  Returns all invite codes, newest first, with `:created_by` and `:used_by` preloaded.
  """
  @spec list_invite_codes() :: [InviteCode.t()]
  def list_invite_codes do
    InviteCode
    |> order_by([ic], desc: ic.inserted_at)
    |> Repo.all()
    |> Repo.preload([:created_by, :used_by])
  end

  @doc """
  Gets an invite code by its string code (case-insensitive). Returns `nil` if not found.
  """
  @spec get_invite_code_by_code(String.t()) :: InviteCode.t() | nil
  def get_invite_code_by_code(raw_code) do
    Repo.get_by(InviteCode, code: String.upcase(raw_code))
  end

  @doc """
  Gets an invite code by its database ID. Raises `Ecto.NoResultsError` if not found.
  """
  @spec get_invite_code!(pos_integer()) :: InviteCode.t()
  def get_invite_code!(id), do: Repo.get!(InviteCode, id)

  @doc """
  Creates a new invite code associated with the given admin user.
  """
  @spec create_invite_code(User.t(), map()) ::
          {:ok, InviteCode.t()} | {:error, Ecto.Changeset.t()}
  def create_invite_code(admin, attrs) do
    %InviteCode{created_by_user_id: admin.id}
    |> InviteCode.creation_changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Invalidates an invite code by setting its `invalidated_at` timestamp.
  """
  @spec invalidate_invite_code(InviteCode.t()) ::
          {:ok, InviteCode.t()} | {:error, Ecto.Changeset.t()}
  def invalidate_invite_code(ic) do
    ic
    |> Ecto.Changeset.change(invalidated_at: DateTime.utc_now(:second))
    |> Repo.update()
  end

  @doc """
  Registers a new user using an invite code atomically.

  The invite code is consumed only if the user is successfully inserted.
  If the user insert fails (e.g. duplicate email), the code remains unused.

  Returns:
  - `{:ok, user}` on success
  - `{:error, :invalid_code}` — code not found
  - `{:error, :already_used}` — code was already redeemed
  - `{:error, :expired}` — code has passed its expiry date
  - `{:error, :invalidated}` — code was revoked by an admin
  - `{:error, :user, changeset}` — user validation failed (e.g. bad email/password)
  """
  @spec register_with_invite(String.t(), map()) ::
          {:ok, User.t()}
          | {:error, :invalid_code | :already_used | :expired | :invalidated}
          | {:error, :user, Ecto.Changeset.t()}
  def register_with_invite(raw_code, user_attrs) do
    code = String.upcase(raw_code)

    with %InviteCode{} = ic <- get_invite_code_by_code(code) || :not_found,
         :valid <- InviteCode.status(ic) do
      user_changeset =
        %User{}
        |> User.email_changeset(user_attrs)
        |> User.password_changeset(user_attrs)
        |> User.confirm_changeset()

      Multi.new()
      |> Multi.insert(:user, user_changeset)
      |> Multi.update(:invite, fn %{user: user} -> InviteCode.use_changeset(ic, user) end)
      |> Repo.transaction()
      |> case do
        {:ok, %{user: user}} -> {:ok, user}
        {:error, :user, cs, _} -> {:error, :user, cs}
      end
    else
      :not_found -> {:error, :invalid_code}
      :used -> {:error, :already_used}
      :expired -> {:error, :expired}
      :invalidated -> {:error, :invalidated}
    end
  end
end
