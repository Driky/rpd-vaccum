defmodule RpdReaderWeb.CoverController do
  @moduledoc """
  Serves cover images from the chapters filesystem.

  Validates the series slug to prevent path traversal. Looks for
  cover.jpg, cover.png, or cover.webp in the series directory and
  streams the file with the appropriate content type.
  """

  use RpdReaderWeb, :controller

  @chapters_dir Application.compile_env(:rpd_reader, :chapters_dir)

  @cover_filenames ["cover.jpg", "cover.png", "cover.webp"]
  @content_types %{"jpg" => "image/jpeg", "png" => "image/png", "webp" => "image/webp"}

  @doc "Serve the cover image for a series slug."
  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{"series" => series}) do
    if valid_slug?(series) do
      serve_cover(conn, series)
    else
      conn |> send_resp(400, "Invalid series identifier") |> halt()
    end
  end

  # ── Private ──────────────────────────────────────────────────────────────

  @spec valid_slug?(String.t()) :: boolean()
  defp valid_slug?(slug), do: Regex.match?(~r/\A[a-z0-9][a-z0-9\-]*\z/, slug)

  @spec serve_cover(Plug.Conn.t(), String.t()) :: Plug.Conn.t()
  defp serve_cover(conn, series) do
    dir = Path.join(@chapters_dir, series)

    case find_cover(dir) do
      {path, ext} ->
        content_type = Map.get(@content_types, ext, "application/octet-stream")

        conn
        |> put_resp_header("content-type", content_type)
        |> put_resp_header("cache-control", "public, max-age=86400")
        |> send_file(200, path)

      nil ->
        send_resp(conn, 404, "Cover not found")
    end
  end

  @spec find_cover(String.t()) :: {String.t(), String.t()} | nil
  defp find_cover(dir) do
    Enum.find_value(@cover_filenames, fn filename ->
      path = Path.join(dir, filename)
      ext = Path.extname(filename) |> String.trim_leading(".")
      if File.exists?(path), do: {path, ext}
    end)
  end
end
