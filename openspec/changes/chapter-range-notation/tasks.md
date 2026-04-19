## 1. ChapterRange Module

- [ ] 1.1 Create `RpdReader.Scrapper.ChapterRange` module
- [ ] 1.2 Implement `parse/1`: tokenize comma-separated terms, expand N-M ranges, return sorted deduplicated list
- [ ] 1.3 Return `{:error, reason}` for empty string
- [ ] 1.4 Return `{:error, reason}` for non-integer terms
- [ ] 1.5 Return `{:error, reason}` for reversed ranges (start > end)
- [ ] 1.6 Return `{:error, reason}` for zero or negative numbers
- [ ] 1.7 Implement `parse/2` with `max:` keyword option: reject any number exceeding max with informative error

## 2. Tests

- [ ] 2.1 Test `parse("1-4")` returns `{:ok, [1, 2, 3, 4]}`
- [ ] 2.2 Test `parse("1-4, 6, 9-13")` returns correct merged list
- [ ] 2.3 Test `parse("1-3, 2-4")` deduplicates to `[1, 2, 3, 4]`
- [ ] 2.4 Test `parse("  1 - 3 , 5  ")` handles whitespace
- [ ] 2.5 Test `parse("5-5")` returns `{:ok, [5]}`
- [ ] 2.6 Test `parse("")` returns `{:error, _}`
- [ ] 2.7 Test `parse("abc")` returns `{:error, _}`
- [ ] 2.8 Test `parse("5-3")` returns `{:error, _}` (reversed)
- [ ] 2.9 Test `parse("0-3")` returns `{:error, _}` (non-positive)
- [ ] 2.10 Test `parse("1-5", max: 10)` returns `{:ok, [1,2,3,4,5]}`
- [ ] 2.11 Test `parse("10", max: 10)` returns `{:ok, [10]}` (equal to cap accepted)
- [ ] 2.12 Test `parse("1-12", max: 10)` returns `{:error, _}` mentioning cap
