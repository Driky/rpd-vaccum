## Context

The operations panel needs validated chapter targeting. Without a parser, the UI would need to either enumerate chapters individually (poor UX for 511 chapters) or send an unvalidated string to the worker (unsafe). The notation `"1-4, 6, 9-13"` is familiar from common tooling and unambiguous.

## Goals / Non-Goals

**Goals:**
- Correct, well-tested parser with useful error messages
- Cap enforcement via `parse/2` (caller supplies the max)

**Non-Goals:**
- UI (that's in `series-operations-panel`)
- DB queries (module stays pure)

## Decisions

### 1. Error on reversed ranges

`"5-3"` returns `{:error, "reversed range: 5-3"}` rather than auto-reversing. Silently fixing input is surprising; admins should correct their input.

### 2. Deduplication and sorting always applied

`"3, 1-4, 2"` → `[1, 2, 3, 4]`. Output is always canonical regardless of input order.

### 3. Cap is a separate arity (`parse/2`) with `max:` keyword

The cap value comes from the database (caller's responsibility). Keeping it out of `parse/1` maintains the module's purity and makes the default case (no cap) the simpler API.

### 4. Numbers ≤ 0 are errors

Chapter numbers are 1-indexed positive integers. Zero and negative inputs indicate a mistake.

## Risks / Trade-offs

- [Large ranges without cap] `parse/1` with `"1-10000"` produces a 10,000-element list. The caller (OperationDispatcher) is responsible for not passing absurdly large lists. With cap enforcement this is bounded in practice.
