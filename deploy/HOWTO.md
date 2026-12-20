# Production deployment

`https://homere.driky.lol` runs on [Coolify](https://coolify.io). It builds this
repository's `Dockerfile` on the server, runs the container and routes the
domain to it. Postgres 16 is a database that Coolify manages. This page is the
contract the Coolify application must honour. The server itself is documented
in the private repository `Driky/homelab`.

## How a deploy happens

1. A commit lands on `main` and the `CI` workflow runs.
2. If CI is green, the `CD` workflow runs `.github/scripts/deploy.sh`. It checks
   that `main` still points at the tested commit, then asks Coolify's API to
   deploy.
3. Coolify clones `main`, builds the image and starts the new container next to
   the old one.
4. The new container runs the pending migrations, then starts the server.
5. Once `/health` answers inside it, Coolify stops the old container.

Coolify's own auto deploy stays off, because it would deploy a push before CI
has passed.

A failed migration ends the new container before it listens. It never turns
healthy, and the old one keeps serving.

The old code runs on the new schema for a moment, so a migration must not break
it. To remove a column, first deploy the code that no longer reads it.

A long migration counts towards the health check. Raise its start period in
Coolify before deploying one.

## Coolify settings

| Setting | Value |
| --- | --- |
| Repository | `git@github.com:Driky/rpd-vaccum.git`, branch `main`, with a read-only deploy key |
| Build pack | Dockerfile, `/Dockerfile` |
| Domain | `https://homere.driky.lol` |
| Ports exposes | `4000` |
| Ports mappings | none: a published port would answer on the public IP without HTTPS |
| Health check | HTTP, `GET http://localhost:4000/health`, expects 200 |
| Consistent container names | off, or the old container would stop first |
| Auto deploy | off |

The health check runs `curl` inside the container, which is why the image
installs it. It must use `localhost`: `force_ssl` redirects other hostnames to
HTTPS.

### Mount

| On the server | In the container | Holds |
| --- | --- | --- |
| `/srv/rpd-vaccum/chapters` | `/app/chapters` | covers, series metadata and the chapters scraped before the database held them |

The container runs as uid 1001, which owns that directory, so do not change the
uid in the Dockerfile. Create the directory before the first deploy. Docker
would create it as root, and the app could not write to it:

```bash
sudo install -d -o 1001 -g 1001 /srv/rpd-vaccum/chapters
```

### Environment variables

Set them as runtime variables only: the build needs none of them.

| Variable | Value |
| --- | --- |
| `SECRET_KEY_BASE` | secret, 64 characters or more (`mix phx.gen.secret`). A new value logs everyone out |
| `DATABASE_URL` | secret, `ecto://USER:PASSWORD@HOST/DATABASE` with the internal host of the Coolify database |
| `PHX_HOST` | `homere.driky.lol` |
| `PORT` | `4000` |
| `FLARESOLVERR_URL` | `http://flaresolverr:8191`, its alias on Coolify's network |
| `GDRIVE_OAUTH_CLIENT_ID` | secret |
| `GDRIVE_OAUTH_CLIENT_SECRET` | secret |
| `GDRIVE_FOLDER_ID` | the Drive folder backups go to |

**`PHX_HOST` must not change.** Every passkey is bound to it, and Google only
accepts the redirect address `https://homere.driky.lol/oauth/gdrive/callback`.

The Google Drive refresh token is not a variable. It is in the database, in
`app_settings`, and travels with a dump.

## GitHub settings

The workflow needs one repository secret, `COOLIFY_DEPLOY_TOKEN`: a Coolify API
token with the abilities `deploy` and `read` only. The address of Coolify and
the id of the application are not secret and are written in
`.github/workflows/cd.yml`.

## Rollback

In Coolify, open the application's Rollback page and choose an earlier image
that is still on the server. If it is gone, revert the commit on `main` and let
CD deploy it. Neither one reverts a migration.

## Commands in the container

Open the application's Terminal page in Coolify, or find the container's name
on the server with `docker ps`.

Seed series and chapters from the Markdown files, for a historical import or
after losing the database:

```bash
./bin/rpd_reader eval "RpdReader.Release.migrate_and_seed()"
```

## Troubleshooting

- **The deploy says "main moved on".** A newer commit arrived, and its own CD
  run deploys it.
- **The deployment failed and the site still works.** The new container never
  turned healthy. Read the deployment's log in Coolify: a failed migration
  shows there.
- **Scraping fails with Cloudflare's "Just a moment" page.** Check that
  FlareSolverr runs and answers from the container:
  `curl http://flaresolverr:8191/`.
