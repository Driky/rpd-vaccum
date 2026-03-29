defmodule RpdReaderWeb.SetupLive do
  @moduledoc """
  First-run setup LiveView — creates the admin account.

  Only accessible when no users exist. If users already exist,
  redirects to `/`.
  """

  use RpdReaderWeb, :live_view

  alias RpdReader.Accounts

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    if Accounts.user_count() > 0 do
      {:ok, push_navigate(socket, to: ~p"/")}
    else
      form = to_form(%{"email" => "", "password" => "", "password_confirmation" => ""}, as: :user)
      {:ok, assign(socket, form: form, error: nil)}
    end
  end

  @impl Phoenix.LiveView
  def handle_event("save", %{"user" => params}, socket) do
    case Accounts.register_admin(params) do
      {:ok, _user} ->
        {:noreply,
         socket
         |> put_flash(:info, "Admin account created. Please log in.")
         |> push_navigate(to: ~p"/users/log-in")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: :user))}
    end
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
          <h1 class="text-2xl font-bold mb-2" style="color: var(--reader-fg)">
            Welcome to RPD Reader
          </h1>
          <p class="text-sm mb-6" style="color: var(--reader-fg-muted)">
            Create your admin account to get started.
          </p>

          <.form for={@form} id="setup-form" phx-submit="save">
            <div class="mb-4">
              <.input
                field={@form[:email]}
                type="email"
                label="Email"
                autocomplete="username"
                required
              />
            </div>
            <div class="mb-4">
              <.input
                field={@form[:password]}
                type="password"
                label="Password"
                autocomplete="new-password"
                required
              />
            </div>
            <div class="mb-6">
              <.input
                field={@form[:password_confirmation]}
                type="password"
                label="Confirm password"
                autocomplete="new-password"
                required
              />
            </div>
            <.button
              class="w-full"
              style="background-color: var(--reader-accent); color: #fff; border: none; padding: 0.6rem 1rem; border-radius: 0.5rem; font-weight: 600; cursor: pointer;"
            >
              Create admin account
            </.button>
          </.form>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
