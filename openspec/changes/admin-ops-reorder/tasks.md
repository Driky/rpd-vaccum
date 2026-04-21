## 1. Reorder render sections

- [ ] 1.1 In `render/1`, move the `<.operations_panel ...>` call above `<.chapter_list_section ...>` and above the volumes `<.live_component>` block

## 2. Move PDF import link

- [ ] 2.1 Remove the `+ Import chapter from PDF` `.link` from `danger_zone/1`
- [ ] 2.2 Add the `+ Import chapter from PDF` `.link` inside `operations_panel/1`, below the Run button row, styled as a secondary text link (small, muted colour)

## 3. Verify

- [ ] 3.1 Run `mix precommit` — compile, format, credo, tests all pass
- [ ] 3.2 Visually confirm: operations panel appears before chapter list; import link appears in operations panel and is absent from danger zone
