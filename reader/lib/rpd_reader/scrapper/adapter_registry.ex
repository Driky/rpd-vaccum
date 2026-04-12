defmodule RpdReader.Scrapper.AdapterRegistry do
  @moduledoc """
  Resolves the correct site adapter module for a given URL.

  The domain map is configurable via application config:

      config :rpd_reader, RpdReader.Scrapper.AdapterRegistry,
        domain_map: %{
          "webnoveltranslations.com" => RpdReader.Scrapper.Adapters.Madara
        }

  Domains not found in the map default to `RpdReader.Scrapper.Adapters.Rapid`.
  """

  @default_domain_map %{
    "webnoveltranslations.com" => RpdReader.Scrapper.Adapters.Madara
  }

  @default_adapter RpdReader.Scrapper.Adapters.Rapid

  @doc """
  Returns the adapter module for the given URL.

  Extracts the host from the URL and looks it up in the configured domain map.
  Falls back to the Rapid adapter for unknown domains.
  """
  @spec for_url(String.t()) :: module()
  def for_url(url) do
    uri = URI.parse(url)
    host = uri.host || ""

    domain_map = Application.get_env(:rpd_reader, __MODULE__, [])
    map = Keyword.get(domain_map, :domain_map, @default_domain_map)

    Map.get(map, host, @default_adapter)
  end
end
