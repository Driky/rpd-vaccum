## 1. Tests (RED)

- [x] 1.1 Write unit test: `WorkerHelper.log/4` coordinator-channel broadcast carries `coordinator_job_id` as `job_id` in payload
- [x] 1.2 Write unit test: `WorkerHelper.broadcast_state/3` coordinator-channel broadcast carries `coordinator_job_id` as `job_id` in payload
- [x] 1.3 Write unit test: own-topic broadcast still carries child `job_id` (no regression)

## 2. Fix (GREEN)

- [x] 2.1 In `WorkerHelper.log/4`: change coordinator-channel broadcast payload from `{:scrape_log, job_id, …}` to `{:scrape_log, coordinator_job_id, …}`
- [x] 2.2 In `WorkerHelper.broadcast_state/3`: change coordinator-channel broadcast payload from `{:job_state, job_id, state}` to `{:job_state, coordinator_job_id, state}`
- [x] 2.3 Run `mix precommit` — all tests green, no Credo warnings
