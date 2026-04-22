## 1. Worker defensive fix

- [ ] 1.1 Write a failing test: `OperationDispatcher` dispatched with `source_url: nil` and a parse operation does not crash
- [ ] 1.2 Guard `AdapterRegistry.for_url/1` in `OperationDispatcher.perform/1` — only call it when `source_url` is non-nil

## 2. LiveView state — `op_url_mode` assign

- [ ] 2.1 Write failing tests: `op_url_mode` defaults to `"saved"` when source URLs exist, `"new"` when empty
- [ ] 2.2 Add `op_url_mode` assign in `mount/3` (default `"saved"`)
- [ ] 2.3 Set `op_url_mode` to `"new"` in `handle_params` when `source_urls` is empty
- [ ] 2.4 Handle `url_mode` param in `op_change` event: switching to `"saved"` resets `op_source_url` to first saved URL; switching to `"new"` resets to `nil`

## 3. Run button disabled logic

- [ ] 3.1 Write failing tests: Run is disabled for fetch/full when `op_source_url` is nil; enabled when URL present; always enabled for parse
- [ ] 3.2 Extend `run_disabled?/2` → `run_disabled?/3`, adding `{op_operation, op_source_url}` check
- [ ] 3.3 Update all `run_disabled?` call sites in the template

## 4. Operations panel UI

- [ ] 4.1 Write failing tests: toggle rendered when saved URLs exist; no toggle + note when no saved URLs; correct control shown per mode
- [ ] 4.2 Add `op_url_mode` attr to `operations_panel` component
- [ ] 4.3 Render toggle ("Use saved URL" / "Enter new URL") when `source_urls != []` for fetch/full ops
- [ ] 4.4 Render `<select>` when mode is `"saved"`; text `<input>` when mode is `"new"` (for series with saved URLs)
- [ ] 4.5 Render note + text `<input>` (no toggle) when `source_urls == []` for fetch/full ops
- [ ] 4.6 Render red hint below Run button when disabled due to missing source URL
