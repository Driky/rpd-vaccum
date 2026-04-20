defmodule RpdReader.Scrapper.ChapterRangeTest do
  use ExUnit.Case, async: true

  alias RpdReader.Scrapper.ChapterRange

  # 2.1
  test "parse/1 simple range returns ok list" do
    assert ChapterRange.parse("1-4") == {:ok, [1, 2, 3, 4]}
  end

  # 2.2
  test "parse/1 mixed terms returns correct merged list" do
    assert ChapterRange.parse("1-4, 6, 9-13") == {:ok, [1, 2, 3, 4, 6, 9, 10, 11, 12, 13]}
  end

  # 2.3
  test "parse/1 overlapping ranges deduplicates" do
    assert ChapterRange.parse("1-3, 2-4") == {:ok, [1, 2, 3, 4]}
  end

  # 2.4
  test "parse/1 handles surrounding whitespace" do
    assert ChapterRange.parse("  1 - 3 , 5  ") == {:ok, [1, 2, 3, 5]}
  end

  # 2.5
  test "parse/1 single-element range is valid" do
    assert ChapterRange.parse("5-5") == {:ok, [5]}
  end

  # 2.6
  test "parse/1 empty string returns error" do
    assert {:error, _} = ChapterRange.parse("")
  end

  # 2.7
  test "parse/1 non-integer term returns error" do
    assert {:error, _} = ChapterRange.parse("abc")
  end

  # 2.8
  test "parse/1 reversed range returns error" do
    assert {:error, _} = ChapterRange.parse("5-3")
  end

  # 2.9
  test "parse/1 non-positive number returns error" do
    assert {:error, _} = ChapterRange.parse("0-3")
  end

  # 2.10
  test "parse/2 number within cap is accepted" do
    assert ChapterRange.parse("1-5", max: 10) == {:ok, [1, 2, 3, 4, 5]}
  end

  # 2.11
  test "parse/2 number equal to cap is accepted" do
    assert ChapterRange.parse("10", max: 10) == {:ok, [10]}
  end

  # 2.12
  test "parse/2 number exceeding cap returns error mentioning cap" do
    assert {:error, reason} = ChapterRange.parse("1-12", max: 10)
    assert reason =~ "10"
  end
end
