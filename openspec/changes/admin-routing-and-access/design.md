## Context

The router currently has two live_sessions for protected routes: `require_authenticated_user` (covers `/scrapper`, `/jobs`, and reader pages) and `require_admin_user` (covers `/series-management`). Moving `/scrapper` and `/jobs` to admin-only requires splitting them out of the shared live_session. The new `/admin/series` namespace is established here as empty shells, so subsequent changes can land content without routing conflicts.

## Goals / Non-Goals

**Goals:**
- Close the security gap (non-admins cannot reach scrapper or jobs)
- Establish `/admin/series` and `/admin/series/:slug` routes with shell LiveViews
- Redirect deprecated URLs so existing bookmarks don't 404

**Non-Goals:**
- Any UI content in the shell LiveViews (that comes in subsequent changes)
- Merging reader routes into the admin live_session

## Decisions

### 1. Empty shell strategy over redirecting to existing pages

The new routes render minimal shells (page title + back link) rather than delegating to existing LiveViews. This keeps the routing clean and avoids entangling the new admin namespace with legacy pages during the transition.

### 2. Redirect via shell mount, not router-level redirect

`SeriesAdminLive.mount/3` redirects `/scrapper` visitors with `{:ok, push_navigate(socket, to: ~p"/admin/series")}` rather than using `Plug.Conn.halt` in the router. This keeps the router declarative and handles the redirect within the LiveView lifecycle.

### 3. `/jobs` moves to admin-only

Job monitoring exposes internal pipeline state (job args, error details, raw SQL). Non-admins should not have access regardless of whether they can trigger scrapes.

## Risks / Trade-offs

- [Bookmark breakage] Users with `/scrapper` bookmarked will be redirected. Single-admin app; one-time friction, acceptable.
- [Test updates] Any existing test that navigates to `/scrapper` as a non-admin user (expecting success) will need updating — those tests were testing incorrect behavior.
