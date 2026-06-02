## 1. Migration

- [x] 1.1 Generate an Ecto migration that sets `pdf_processor = "RpdReader.PdfProcessor.QuestAcademy"` on the `quest-academy` series row
- [x] 1.2 Run the migration locally and verify the series row is updated

## 2. QuestAcademy Processor — test shell

- [x] 2.1 Create `test/rpd_reader/pdf_processor/quest_academy_test.exs` with `describe "process/1"` block and failing tests for: blank input, non-map input
- [x] 2.2 Add failing tests for bold-title (old format): `<b>Chapter 30 (2,554 words)<br/></b>` → title correct, body starts after bold tag
- [x] 2.3 Add failing tests for plain-text title (new format): `Chapter 61 (2,167 words)<br/>` → title correct, body does not include title
- [x] 2.4 Add failing tests for body content: italic → `*...*`, bold body span → `**...**`, paragraph separation, soft-wrap joining, anchor/hr stripping

## 3. QuestAcademy Processor — implementation

- [x] 3.1 Create `lib/rpd_reader/pdf_processor/quest_academy.ex` implementing `RpdReader.PdfProcessor`
- [x] 3.2 Implement `preprocess_html/1`: decode `&#160;`/`&nbsp;` → space, decode `&#NNN;` entities, strip `<head>`, strip `<style>`, replace `<br/>` → `"\n"`, strip `\f`, strip `<a name=…>` anchors, strip `<hr/>`
- [x] 3.3 Implement `split_title_and_body/1`: try first `<b>...</b>` match; if none, take text before first `\n` from plain-text content
- [x] 3.4 Implement `build_content/1`: `<i>` → `*...*`, `<b>` → `**...**`, strip remaining tags, join continuation lines (single `\n`) with space, preserve double `\n` as paragraph breaks, trim
- [x] 3.5 Implement `count_words/1`: strip `*` markers, split on whitespace
- [x] 3.6 Run tests — all green

## 4. Wire-up and verification

- [x] 4.1 Run `mix precommit` (compile + format + credo + test) — all pass
- [x] 4.2 Commit migration and processor together
- [ ] 4.3 Deploy to server (`docker compose pull && docker compose up -d`)
- [ ] 4.4 Re-upload Chapter 61 via the admin PDF import UI and confirm success

