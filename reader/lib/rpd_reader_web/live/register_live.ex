defmodule RpdReaderWeb.RegisterLive do
  @moduledoc """
  Self-registration LiveView — lets a new user sign up using an invite code.

  ## Flow
  1. User opens `/register` (optionally with `?code=XXXX-XXXX` pre-filled).
  2. User fills in invite code, email, password, and confirm password.
  3. On submit, `Invites.register_with_invite/2` is called atomically.
  4. On success, a short-lived `Phoenix.Token` is signed and the browser is
     redirected to `GET /users/register-callback?token=...` which creates
     the session (same pattern as passkey login).
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Invites

  @impl Phoenix.LiveView
  def mount(params, _session, socket) do
    if socket.assigns.current_scope do
      {:ok, push_navigate(socket, to: ~p"/")}
    else
      code = Map.get(params, "code", "")

      form =
        to_form(
          %{
            "code" => code,
            "email" => "",
            "password" => "",
            "password_confirmation" => ""
          },
          as: :registration
        )

      {:ok,
       assign(socket,
         form: form,
         code_error: nil,
         field_errors: %{},
         hide_login_link: true
       )}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("submit", %{"registration" => params}, socket) do
    %{
      "code" => code,
      "email" => email,
      "password" => password,
      "password_confirmation" => password_confirmation
    } = params

    case Invites.register_with_invite(code, %{
           email: email,
           password: password,
           password_confirmation: password_confirmation
         }) do
      {:ok, user} ->
        token = Phoenix.Token.sign(RpdReaderWeb.Endpoint, "register_login", user.id)
        {:noreply, redirect(socket, to: "/users/register-callback?token=#{token}")}

      {:error, :user, changeset} ->
        field_errors = translate_changeset_errors(changeset)

        form =
          to_form(
            %{
              "code" => code,
              "email" => email,
              "password" => "",
              "password_confirmation" => ""
            },
            as: :registration
          )

        {:noreply, assign(socket, form: form, code_error: nil, field_errors: field_errors)}

      {:error, error_atom} ->
        msg = code_error_message(error_atom)

        form =
          to_form(
            %{
              "code" => code,
              "email" => email,
              "password" => "",
              "password_confirmation" => ""
            },
            as: :registration
          )

        {:noreply, assign(socket, form: form, code_error: msg, field_errors: %{})}
    end
  end

  defp code_error_message(:invalid_code), do: "Invite code not found."
  defp code_error_message(:already_used), do: "This invite code has already been used."
  defp code_error_message(:expired), do: "This invite code has expired."
  defp code_error_message(:invalidated), do: "This invite code has been revoked."

  defp translate_changeset_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, &translate_error_tuple/1)
  end

  defp translate_error_tuple({msg, opts}) do
    Regex.replace(~r/%{(\w+)}/, msg, fn _, key ->
      opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
    end)
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div
        class="min-h-screen flex items-center justify-center"
        style="background-color: var(--reader-bg)"
      >
        <div
          class="w-full max-w-sm rounded-xl p-8 shadow-lg"
          style="background-color: var(--reader-surface); border: 1px solid var(--reader-border)"
        >
          <h1 class="text-2xl font-bold mb-2" style="color: var(--reader-fg)">Create account</h1>
          <p class="text-sm mb-6" style="color: var(--reader-fg-muted)">
            Enter your invite code and choose a password.
          </p>

          <.form for={@form} id="registration-form" phx-submit="submit">
            <div class="mb-4">
              <.input
                name="registration[code]"
                id="registration_code"
                value={@form[:code].value}
                type="text"
                label="Invite Code"
                placeholder="XXXX-XXXX"
                autocomplete="off"
                errors={if @code_error, do: [@code_error], else: []}
              />
            </div>
            <div class="mb-4">
              <.input
                name="registration[email]"
                id="registration_email"
                value={@form[:email].value}
                type="email"
                label="Email"
                autocomplete="username"
                errors={@field_errors[:email] || []}
              />
            </div>
            <div class="mb-4">
              <.input
                name="registration[password]"
                id="registration_password"
                value={@form[:password].value}
                type="password"
                label="Password"
                autocomplete="new-password"
                errors={@field_errors[:password] || []}
              />
            </div>
            <div class="mb-6">
              <.input
                name="registration[password_confirmation]"
                id="registration_password_confirmation"
                value={@form[:password_confirmation].value}
                type="password"
                label="Confirm password"
                autocomplete="new-password"
                errors={@field_errors[:password_confirmation] || []}
              />
            </div>
            <.button
              class="w-full"
              style="background-color: var(--reader-accent); color: #fff; border: none; padding: 0.6rem 1rem; border-radius: 0.5rem; font-weight: 600; cursor: pointer;"
            >
              Create account
            </.button>
          </.form>

          <p class="mt-6 text-center text-sm" style="color: var(--reader-fg-muted)">
            Already have an account?
            <.link
              href={~p"/users/log-in"}
              class="hover:underline font-medium"
              style="color: var(--reader-accent)"
            >
              Log in
            </.link>
          </p>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
