## ADDED Requirements

### Requirement: scrapper selects adapter from URL domain
The scrapper CLI SHALL inspect the domain of the given URL and select the appropriate site adapter. `webnoveltranslations.com` SHALL use `MadaraClient`. All other URLs SHALL fall back to `RapidClient`.

#### Scenario: RAPID URL routes to RapidClient
- **WHEN** `scrapper scrape https://t87p34ahr7i09lm.live/series/some-slug` is called
- **THEN** `RapidClient` is used to fetch series metadata and chapters

#### Scenario: Madara URL routes to MadaraClient
- **WHEN** `scrapper scrape https://webnoveltranslations.com/novel/some-slug/` is called
- **THEN** `MadaraClient` is used to fetch series metadata and chapters

### Requirement: scrapper scrape accepts --slug to override derived slug
The `scrapper scrape` command SHALL accept an optional `--slug <value>` flag. When provided, the effective slug SHALL be the given value rather than the last path segment of the URL. The effective slug SHALL be used in the emitted `{"type":"series","slug":"..."}` JSONL event and as the output directory name under `chapters/`. The adapter SHALL use the URL for fetching and SHALL NOT receive the slug override.

#### Scenario: --slug overrides URL-derived slug in JSONL output
- **WHEN** `scrapper scrape https://webnoveltranslations.com/novel/traigs/ --slug my-series` is called
- **THEN** the emitted series event contains `"slug": "my-series"` (not `"traigs"`)

#### Scenario: --slug overrides output directory
- **WHEN** `scrapper scrape <url> --slug my-series` is called and a chapter is downloaded
- **THEN** the cover (if any) is written to `chapters/my-series/`

#### Scenario: Without --slug, slug is derived from URL
- **WHEN** `scrapper scrape https://webnoveltranslations.com/novel/traigs/` is called without `--slug`
- **THEN** the effective slug is `traigs`

### Requirement: MadaraClient fetches series metadata from the series page
`MadaraClient` SHALL fetch the series page at `GET /novel/{slug}/` and extract `title`, `synopsis`, and `cover_url` from OG meta tags and Madara-specific HTML elements (`.post-title h1`, `.summary_image img`).

#### Scenario: Title extracted from series page
- **WHEN** `MadaraClient` fetches a valid series page
- **THEN** `get_series_meta` returns a dict with a non-empty `title`

#### Scenario: Cover URL extracted when present
- **WHEN** the series page has a cover image in `.summary_image img`
- **THEN** `get_series_meta` returns a dict with a non-empty `cover_url`

#### Scenario: Missing cover returns None
- **WHEN** the series page has no cover image
- **THEN** `get_series_meta` returns `cover_url: None`

### Requirement: MadaraClient lists chapters from the series page DOM
`MadaraClient` SHALL parse `li.wp-manga-chapter` elements from the series page to build the chapter list. Each entry SHALL include `chapter_number` (integer, extracted from the chapter URL path), `title`, and `url`. All chapters SHALL be treated as free (`access_type: "FREE"`). Chapter list SHALL be sorted ascending by `chapter_number`.

#### Scenario: Chapter list extracted from series page
- **WHEN** `MadaraClient.list_chapters` is called for a series with chapters in the DOM
- **THEN** it returns a list of dicts with `chapter_number`, `title`, and `url`, sorted ascending

#### Scenario: Chapter number extracted from URL path
- **WHEN** the chapter link href is `/novel/traigs/chapter-989/`
- **THEN** `chapter_number` is `989`

#### Scenario: All chapters treated as free
- **WHEN** any chapter is listed
- **THEN** its `access_type` is `"FREE"`

### Requirement: MadaraClient fetches chapter content from the chapter page
`MadaraClient` SHALL fetch the chapter page URL and extract all `<p>` elements inside `.reading-content .text-left`. Paragraph text SHALL be joined with `\n\n`. Inline `<em>` tags SHALL be converted to `*text*` and `<strong>` tags to `**text**`.

#### Scenario: Paragraphs joined with double newline
- **WHEN** `MadaraClient.get_chapter_content` is called for a chapter with 3 paragraphs
- **THEN** the returned string contains the paragraph texts separated by `\n\n`

#### Scenario: Italic markup converted
- **WHEN** a paragraph contains `<em>word</em>`
- **THEN** the returned string contains `*word*`

#### Scenario: Bold markup converted
- **WHEN** a paragraph contains `<strong>word</strong>`
- **THEN** the returned string contains `**word**`

#### Scenario: Empty paragraphs omitted
- **WHEN** the chapter page contains `<p></p>` or whitespace-only paragraphs
- **THEN** they are not included in the returned content
