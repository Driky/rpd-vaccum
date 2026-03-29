defmodule RpdReaderWeb.UserSessionHTML do
  use RpdReaderWeb, :html

  embed_templates "user_session_html/*"

  defp local_mail_adapter? do
    Application.get_env(:rpd_reader, RpdReader.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end
