## 1. ObanJobNotifier — coordinator fallback + exception message + DB persistence

- [x] 1.1 Write failing tests: discard with no coordinator_job_id broadcasts to own channel and writes a log row
- [x] 1.2 Write failing tests: discard message contains Exception.message(reason), not just "discarded after N attempts"
- [x] 1.3 Refactor `handle_oban_exception/4` to determine target_id as `coordinator_job_id || job.id`
- [x] 1.4 Replace the bare PubSub broadcast with a `WorkerHelper.log/4` call (which writes to DB then broadcasts)
- [x] 1.5 Format the message as `"[WorkerShortName] job <id> discarded: <Exception.message(reason) or inspect(reason)>"`
- [x] 1.6 Run tests green; run `mix precommit`

## 2. OperationDispatcher — rescue belt-and-suspenders

- [ ] 2.1 Write failing test: unplanned exception in `perform/2` writes a log row before Oban sees the failure
- [ ] 2.2 Wrap `perform/2` body in `rescue e -> WorkerHelper.log(...); reraise e, __STACKTRACE__`
- [ ] 2.3 Run tests green; run `mix precommit`

## 3. Update spec

- [ ] 3.1 Sync `openspec/specs/oban-discard-notifier/spec.md` with the delta spec (apply MODIFIED + ADDED requirements)
