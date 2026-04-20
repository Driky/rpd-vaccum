defmodule RpdReader.Scrapper.ChapterRange do
  @moduledoc false

  @spec parse(String.t(), keyword()) :: {:ok, [pos_integer()]} | {:error, String.t()}
  def parse(input, opts \\ []) do
    max = Keyword.get(opts, :max, nil)

    with {:ok, numbers} <- parse_input(input),
         :ok <- check_max(numbers, max) do
      {:ok, numbers}
    end
  end

  defp parse_input(""), do: {:error, "empty range string"}

  defp parse_input(input) do
    input
    |> String.split(",")
    |> Enum.reduce_while([], fn term, acc ->
      case parse_term(String.trim(term)) do
        {:ok, nums} -> {:cont, acc ++ nums}
        {:error, _} = err -> {:halt, err}
      end
    end)
    |> case do
      {:error, _} = err -> err
      nums -> {:ok, nums |> Enum.sort() |> Enum.uniq()}
    end
  end

  defp parse_term(term) do
    case String.split(term, "-") do
      [single] -> parse_single(String.trim(single), term)
      [start_str, end_str] -> parse_range(String.trim(start_str), String.trim(end_str), term)
      _ -> {:error, "invalid term: #{term}"}
    end
  end

  defp parse_single(str, term) do
    case parse_number(str, term) do
      {:ok, n} -> {:ok, [n]}
      err -> err
    end
  end

  defp parse_range(start_str, end_str, term) do
    with {:ok, s} <- parse_number(start_str, term),
         {:ok, e} <- parse_number(end_str, term),
         :ok <- check_order(s, e) do
      {:ok, Enum.to_list(s..e)}
    end
  end

  defp check_order(s, e) when s > e, do: {:error, "reversed range: #{s}-#{e}"}
  defp check_order(_s, _e), do: :ok

  defp parse_number(str, term) do
    case Integer.parse(str) do
      {n, ""} when n > 0 -> {:ok, n}
      {0, ""} -> {:error, "non-positive number in: #{term}"}
      {n, ""} when n < 0 -> {:error, "non-positive number in: #{term}"}
      _ -> {:error, "invalid term: #{term}"}
    end
  end

  defp check_max(_numbers, nil), do: :ok

  defp check_max(numbers, max) do
    case Enum.find(numbers, fn n -> n > max end) do
      nil -> :ok
      n -> {:error, "chapter #{n} exceeds max #{max}"}
    end
  end
end
