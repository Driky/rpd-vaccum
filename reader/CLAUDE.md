# Project reader

## Code quality

- Follow Elixir community conventions (`mix format`, Credo, Dialyzer).
- Use `@moduledoc` and `@doc` on all public modules and functions.
- Use typespecs (`@spec`) on all public functions.
- `Taniwha.Commands` is the only public API for interacting with rtorrent. State and API layers must go through Commands, never calling `Taniwha.RPC.Client` directly.
- Use PubSub for all cross-layer communication (State → API). No direct function calls from the state layer into the web layer.

## Accessibility

- Accessibility is a first-class concern from the start.
- All public-facing HTML output must target WCAG 2.2 AA compliance.
- Use semantic HTML5 elements, proper heading hierarchy, ARIA landmarks.
- axe-core should be added to the test pipeline.