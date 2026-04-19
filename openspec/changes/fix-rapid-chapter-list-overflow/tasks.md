## 1. HttpClient :auto backend

- [x] 1.1 Write tests for `get(:auto)`: returns direct result on 200; falls back to FlareSolverr on 403; falls back on 503; no fallback on 404; no fallback on 500
- [x] 1.2 Implement `HttpClient.get(:auto, url, opts)`: try `:direct`, fallback to `:flaresolverr` on `{:error, {:http_error, 403 | 503}}` or non-HTTP error
- [x] 1.3 Add `@doc` and `@spec` for `get(:auto)` in `HttpClient`
- [x] 1.4 Run `mix precommit` — green

## 2. Chapter list: strip content from query and parse output

- [ ] 2.1 Write test: `fetch_chapter_list` second call `select` does not contain `content`
- [ ] 2.2 Change `fetch_chapter_list` chapters URL from `select=*` to `select=title,slug,chapter_number,free_at`
- [ ] 2.3 Write test: `parse_chapter_list` output maps do NOT contain `content` key
- [ ] 2.4 Remove `content: ch["content"]` from `parse_chapter_list` output map
- [ ] 2.5 Update existing test `"includes content field in returned map"` → `"does not include content field in returned map"`
- [ ] 2.6 Update existing test `"each chapter has required fields"` — remove `content` assertion
- [ ] 2.7 Run `mix precommit` — green

## 3. Chapter content: per-chapter PostgREST fetch

- [ ] 3.1 Write tests for `fetch_chapter_content/1`: calls `/api/db/rest/v1/chapters?slug=eq.{slug}&select=content`; includes apikey header; uses `:auto` backend (falls back on 403)
- [ ] 3.2 Rewrite `fetch_chapter_content/1`: extract slug from last URL path segment; build PostgREST API URL; call `HttpClient.get(:auto, url, api_opts(opts))`; add `opts \\ []` second argument
- [ ] 3.3 Update `@doc` and `@spec` for `fetch_chapter_content`
- [ ] 3.4 Run `mix precommit` — green

## 4. Chapter content: versioned parse (v1 HTML + v2 JSON)

- [ ] 4.1 Write tests for `parse_chapter_content/1` v2 (JSON): extracts content from `[{"content":"..."}]`; returns `{:error, :chapter_not_found}` for `[]`; returns `{:error, :invalid_input}` for bad JSON
- [ ] 4.2 Write tests for `parse_chapter_content/1` v1 (HTML): existing HTML fixture tests — keep and label as legacy v1
- [ ] 4.3 Write test: format detection — input starting with `[` routes to JSON parser; HTML input routes to HTML parser
- [ ] 4.4 Add private `detect_raw_format/1` function: returns `:json` if trimmed input starts with `[`, `:html` otherwise
- [ ] 4.5 Extract existing HTML parsing logic into private `parse_html_content/1`
- [ ] 4.6 Add private `parse_json_content/1` that decodes PostgREST JSON array
- [ ] 4.7 Update `parse_chapter_content/1` to dispatch via `detect_raw_format/1`
- [ ] 4.8 Update `@doc` and `@spec` for `parse_chapter_content`
- [ ] 4.9 Run full test suite (`mix test`) and fix any regressions
- [ ] 4.10 Run `mix precommit` — green
