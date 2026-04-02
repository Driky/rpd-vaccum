defmodule RpdReader.InvitesTest do
  use RpdReader.DataCase

  import RpdReader.InvitesFixtures

  alias RpdReader.Invites
  alias RpdReader.Invites.InviteCode

  describe "create_invite_code/2" do
    test "generates a code in XXXX-XXXX format" do
      admin = admin_fixture()
      {:ok, ic} = Invites.create_invite_code(admin, %{expires_in_days: 7})
      assert ic.code =~ ~r/^[A-Z2-9]{4}-[A-Z2-9]{4}$/
    end

    test "sets expires_at based on expires_in_days" do
      admin = admin_fixture()
      {:ok, ic} = Invites.create_invite_code(admin, %{expires_in_days: 7})
      expected = DateTime.add(DateTime.utc_now(:second), 7, :day)
      assert abs(DateTime.diff(ic.expires_at, expected, :minute)) < 1
    end

    test "associates the admin as creator" do
      admin = admin_fixture()
      {:ok, ic} = Invites.create_invite_code(admin, %{expires_in_days: 7})
      assert ic.created_by_user_id == admin.id
    end

    test "returns error changeset when expires_in_days is 0" do
      admin = admin_fixture()
      assert {:error, changeset} = Invites.create_invite_code(admin, %{expires_in_days: 0})
      assert %{expires_in_days: [_]} = errors_on(changeset)
    end

    test "returns error changeset when expires_in_days exceeds 365" do
      admin = admin_fixture()
      assert {:error, changeset} = Invites.create_invite_code(admin, %{expires_in_days: 366})
      assert %{expires_in_days: [_]} = errors_on(changeset)
    end

    test "returns error changeset when expires_in_days is missing" do
      admin = admin_fixture()
      assert {:error, changeset} = Invites.create_invite_code(admin, %{})
      assert %{expires_in_days: [_]} = errors_on(changeset)
    end
  end

  describe "register_with_invite/2" do
    test "creates user and marks code as used on success" do
      ic = invite_code_fixture()

      {:ok, user} =
        Invites.register_with_invite(ic.code, %{
          email: "new@example.com",
          password: "hello world 123!",
          password_confirmation: "hello world 123!"
        })

      assert user.email == "new@example.com"
      used = Invites.get_invite_code!(ic.id)
      assert used.used_by_user_id == user.id
    end

    test "returns :invalid_code for an unknown code" do
      assert {:error, :invalid_code} =
               Invites.register_with_invite("ZZZZ-ZZZZ", %{
                 email: "a@example.com",
                 password: "hello world 123!",
                 password_confirmation: "hello world 123!"
               })
    end

    test "returns :already_used for a used code" do
      ic = used_invite_code_fixture()

      assert {:error, :already_used} =
               Invites.register_with_invite(ic.code, %{
                 email: "a@example.com",
                 password: "hello world 123!",
                 password_confirmation: "hello world 123!"
               })
    end

    test "returns :expired for an expired code" do
      ic = expired_invite_code_fixture()

      assert {:error, :expired} =
               Invites.register_with_invite(ic.code, %{
                 email: "a@example.com",
                 password: "hello world 123!",
                 password_confirmation: "hello world 123!"
               })
    end

    test "returns :invalidated for an invalidated code" do
      ic = invalidated_invite_code_fixture()

      assert {:error, :invalidated} =
               Invites.register_with_invite(ic.code, %{
                 email: "a@example.com",
                 password: "hello world 123!",
                 password_confirmation: "hello world 123!"
               })
    end

    test "returns :user changeset error on duplicate email" do
      ic1 = invite_code_fixture()

      attrs = %{
        email: "dup@example.com",
        password: "hello world 123!",
        password_confirmation: "hello world 123!"
      }

      {:ok, _} = Invites.register_with_invite(ic1.code, attrs)

      ic2 = invite_code_fixture()

      assert {:error, :user, changeset} = Invites.register_with_invite(ic2.code, attrs)
      assert %{email: [_]} = errors_on(changeset)
    end

    test "does not consume the code when user insert fails" do
      ic = invite_code_fixture()

      # Password too short — user changeset fails
      assert {:error, :user, _changeset} =
               Invites.register_with_invite(ic.code, %{
                 email: "fail@example.com",
                 password: "short",
                 password_confirmation: "short"
               })

      reloaded = Invites.get_invite_code!(ic.id)
      assert InviteCode.status(reloaded) == :valid
    end

    test "accepts code in lowercase (case-insensitive)" do
      ic = invite_code_fixture()
      lowercase_code = String.downcase(ic.code)

      assert {:ok, _user} =
               Invites.register_with_invite(lowercase_code, %{
                 email: "lower@example.com",
                 password: "hello world 123!",
                 password_confirmation: "hello world 123!"
               })
    end
  end

  describe "invalidate_invite_code/1" do
    test "sets invalidated_at" do
      ic = invite_code_fixture()
      assert {:ok, invalidated} = Invites.invalidate_invite_code(ic)
      assert invalidated.invalidated_at != nil
    end

    test "status becomes :invalidated after invalidation" do
      ic = invite_code_fixture()
      {:ok, invalidated} = Invites.invalidate_invite_code(ic)
      assert InviteCode.status(invalidated) == :invalidated
    end
  end

  describe "InviteCode.status/1" do
    test ":valid for a fresh code" do
      ic = invite_code_fixture()
      assert InviteCode.status(ic) == :valid
    end

    test ":used for a used code" do
      ic = used_invite_code_fixture()
      assert InviteCode.status(ic) == :used
    end

    test ":expired for an expired code" do
      ic = expired_invite_code_fixture()
      assert InviteCode.status(ic) == :expired
    end

    test ":invalidated for an invalidated code" do
      ic = invalidated_invite_code_fixture()
      assert InviteCode.status(ic) == :invalidated
    end
  end
end
