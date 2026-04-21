# Spec: Admin Routing

## Purpose

Defines the access control requirements for admin routes and the `/admin/series` route namespace.

## Requirements

### Requirement: All admin routes require admin user
The routes `/scrapper`, `/jobs`, `/admin/series`, and `/admin/series/:slug` SHALL be placed under the `require_admin_user` live_session. Non-admin authenticated users attempting to access these routes SHALL be redirected.

#### Scenario: Admin accesses /admin/series
- **WHEN** an admin user navigates to `/admin/series`
- **THEN** the page loads successfully

#### Scenario: Non-admin redirected from /admin/series
- **WHEN** a non-admin authenticated user navigates to `/admin/series`
- **THEN** they are redirected away from the page

#### Scenario: Non-admin redirected from /jobs
- **WHEN** a non-admin authenticated user navigates to `/jobs`
- **THEN** they are redirected away from the page

### Requirement: Deprecated URLs redirect to /admin/series
Navigating to `/scrapper` SHALL redirect to `/admin/series`. Navigating to `/series-management` SHALL redirect to `/admin/series`.

#### Scenario: /scrapper redirects
- **WHEN** an admin user navigates to `/scrapper`
- **THEN** they are redirected to `/admin/series`

#### Scenario: /series-management redirects
- **WHEN** an admin user navigates to `/series-management`
- **THEN** they are redirected to `/admin/series`

### Requirement: New admin routes render as navigable shells
`/admin/series` SHALL render a page with a title and link. `/admin/series/:slug` SHALL render a page with the series slug displayed and a back link to `/admin/series`. Both SHALL render without error for admin users.

#### Scenario: /admin/series shell renders
- **WHEN** an admin navigates to `/admin/series`
- **THEN** a page renders with a heading and no error

#### Scenario: /admin/series/:slug shell renders
- **WHEN** an admin navigates to `/admin/series/some-series`
- **THEN** a page renders showing the slug and a back link
