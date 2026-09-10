# Dokploy CI/CD Deployment — Design

Date: 2026-09-10
Status: Approved

## Goal

Deploy the local `odoo-supabase` docker-compose stack to a Hostinger VPS
running Dokploy, with automatic redeploy on every push to `main`, and
production domains:

- `gigasecure.nibrasoft.com` → Odoo (`odoo19` service, container port 8069)
- `sb-gigasecure.nibrasoft.com` → Supabase Studio/API (`kong` service,
  container port 8000)

Both DNS records already exist and point at the VPS.

Production must start from the **existing local data** (Odoo database,
attachments, already-rotated admin credentials, addon configuration) —
not a fresh/empty instance the user has to reconfigure by hand.

## Non-goals

- No staging environment — production only, matching the current
  single-environment usage.
- No GitHub Actions pipeline — Dokploy's own GitHub App watch-and-redeploy
  is the entire CI/CD loop (per user decision).
- No changes to VPS OS/firewall config, Dokploy installation, or DNS —
  those are already done or are the user's to execute via the runbook.
- Supabase Studio gets a subdomain (already provisioned by the user) but
  is not otherwise hardened in this pass (still relies on
  `DASHBOARD_USERNAME`/`DASHBOARD_PASSWORD`).

## Repository

- Git repo: `git@github.com:NibrasoftNet/gigasecure-management.git`
  (public, already created; `SofienRogue` has push access).
- Branch: `main`.
- Local project directory becomes the git repo root (`git init` here,
  first commit is this spec).

### What gets committed

- All infra files: `docker-compose.yml`, `entrypoint.sh`, `run.sh`,
  `update.sh`, `addons/` (both `muk_web_theme` and `om_account_accountant`
  packs — verified `LGPL-3`, redistribution-safe), `etc/odoo.conf`
  (secret placeholder — see below), `README.MD`.
- Branding assets: `GigaSecure_logo_3.jpg`, `itooner.jpeg`,
  `template-landing.webp`.
- `.env.example` — template of `.env` with placeholder values, comments
  preserved, so anyone cloning the repo knows what to set.

### What stays out of git (gitignored)

- `.env` (real secrets).
- `ITOONER-Price-List-20260326.xlsx` (34MB internal business data).
- Existing ignores stay: `postgresql/`, `etc/odoo-server.log*`,
  `etc/addons/`, `etc/sessions/`, `etc/filestore/`, `volumes/db/data`,
  `volumes/storage`, `volumes/snippets/*.sql`.
- `DEPLOY-RUNBOOK.local.md` (repo root) — the runbook described below;
  operational detail with domain/infra specifics not meant for a public
  repo.
- Local editor/tooling directories not related to the Odoo/Supabase
  stack: `.agents/`, `.claude/`, `.idea/`, `skills-lock.json`.

## Secrets handling

The repo is public, so no real secret value is ever committed.

1. `.env` → `.env.example` checked in with placeholders; real `.env`
   gitignored locally and recreated as environment variables in
   Dokploy's project Environment tab (same variable names, real values).
2. `etc/odoo.conf`'s `admin_passwd` line changes from the current real
   value to a placeholder (`admin_passwd = CHANGE_ME_VIA_ENV`).
   `entrypoint.sh` gains one step, run before `odoo` starts: if
   `$ODOO_MASTER_PASSWORD` is set, `sed`-replace the `admin_passwd` line
   in `/etc/odoo/odoo.conf` with that value. Locally, developers can
   still hand-edit `odoo.conf` directly and leave the env var unset.
   In Dokploy, `ODOO_MASTER_PASSWORD` is set to the real master password
   value that already exists today.
3. No secret value is written into `docs/`, the README, or the runbook —
   the runbook references env var *names* only and tells the user to
   copy values from their local `.env` by hand.

## Data migration (seed production from local, one-time)

Since production must not start empty, the local Postgres data
directory and Odoo filestore are copied to the VPS **before** the
stack's first start there — not recreated via `pg_dump`/`pg_restore`,
because production runs the exact same Postgres image
(`supabase/postgres:15.8.1.085`) as local, so a raw data-directory copy
is safe, simpler, and preserves everything byte-for-byte: roles,
extensions, and — critically — the Supabase Vault-encrypted secrets in
the DB, which only decrypt correctly with the *same* `VAULT_ENC_KEY`
the data was encrypted with (another reason the Dokploy env vars must
mirror today's real `.env` values exactly, not be regenerated).

What gets copied (all currently gitignored, so `git push` never carries
them — they move via `rsync`/`scp` instead):

| Local path | Size | Purpose | Container mount |
|---|---|---|---|
| `postgresql/` | ~205MB | Postgres data dir (Odoo + Supabase schemas, single shared DB) | `db` service → `/var/lib/postgresql/data` |
| `etc/filestore/` | ~34MB | Odoo attachments | `odoo19` service → `/etc/odoo/filestore` |
| `volumes/storage/` | ~8KB (stub only today) | Supabase Storage objects | `storage` service |

Ownership: locally these are owned by uid:gid `1000:1000`. The copy
onto the VPS must preserve (or be `chown`'d back to) `1000:1000` inside
the Dokploy app's compose directory, or the `db`/`odoo19` containers
will fail to read/write the data on first start.

Sequencing (this is the part that must happen in order, and is the
reason the Dokploy app is created *before* its first deploy is
triggered):

1. Locally: `docker compose down` (stop writes so the data-dir copy
   isn't taken mid-write — a running Postgres data directory copied
   live risks corruption).
2. Locally: `tar`/`rsync` the three paths above into an archive.
3. Create the Dokploy Compose app (see below) pointing at the repo, but
   **do not deploy yet** — this makes Dokploy clone the repo onto the
   VPS at a known path without starting containers.
4. `rsync`/`scp` the archive to the VPS, extract it into that cloned
   repo directory at the matching relative paths (`postgresql/`,
   `etc/filestore/`, `volumes/storage/`), `chown -R 1000:1000`.
5. Set env vars and domains in Dokploy (below), *then* trigger the
   first deploy — Postgres finds an existing (non-empty) data
   directory and skips its normal fresh-init scripts, coming up with
   all current local data intact.
6. Locally: `docker compose up -d` again to resume local dev.

This is a one-time seed. After it, `main` pushes only carry code/config
(step 5 of "Deployment flow" below) — the database is not re-synced by
CI/CD; local and production diverge into two independent databases
from that point forward, same as any normal local-vs-production setup.

## Dokploy configuration (executed by the user via runbook)

1. Install/authorize the Dokploy GitHub App on the `NibrasoftNet` org,
   scoped to (at least) the `gigasecure-management` repo.
2. Create a Dokploy "Compose" application pointing at that repo,
   branch `main`, compose file path `docker-compose.yml` — **without**
   triggering a deploy yet (see Data migration above).
3. Perform the data migration copy onto the VPS.
4. Set environment variables in the Environment tab: every key from
   `.env.example` (real values from local `.env`) plus
   `ODOO_MASTER_PASSWORD`.
5. Add two Domains in the Dokploy UI:
   - `gigasecure.nibrasoft.com` → service `odoo19`, container port
     `8069`, HTTPS on (Let's Encrypt via Dokploy's Traefik).
   - `sb-gigasecure.nibrasoft.com` → service `kong`, container port
     `8000`, HTTPS on.
6. Enable auto-deploy (redeploy on push to `main`) — this is the CI/CD
   trigger; no separate CI runner.
7. Trigger first deploy, verify both URLs load, TLS certs issue, and
   the existing local data (Odoo login, records, attachments) is
   present.

## Deployment flow

One-time seed (data migration, above), then steady state:

```
local commit → git push origin main → Dokploy webhook fires
  → docker compose pull/build → docker compose up -d
  → Traefik routes gigasecure.nibrasoft.com / sb-gigasecure.nibrasoft.com
```

Steady-state pushes never touch `postgresql/`, `etc/filestore/`, or
`volumes/storage/` (gitignored) — only code/config changes redeploy.

## Error handling / rollback

- Dokploy keeps previous container images; a failed deploy (health
  check failure on `db`, `auth`, `kong`, etc. — all already defined in
  `docker-compose.yml`) is visible in the Dokploy deploy log, and the
  user can roll back to the prior deploy from the Dokploy UI.
- `entrypoint.sh`'s new secret-injection step fails loudly (non-zero
  exit) if `sed` can't find the `admin_passwd` line, rather than
  silently booting with a placeholder password in production.
- If the `db` container fails to start after the migration copy, the
  near-certain cause is ownership/permissions on the copied
  `postgresql/` directory — the runbook's verification checklist
  checks Dokploy's container logs for this specifically before moving
  on. The local `postgresql/`, `etc/filestore/`, `volumes/storage/`
  directories are only ever copied, never moved, so a failed first
  deploy is retryable without any local data loss.

## Testing / verification

- Local: `docker compose config` to confirm the compose file still
  parses after any edits; local stack still boots against `.env`
  exactly as before (no behavior change for local dev).
- After first Dokploy deploy: confirm both domains resolve over HTTPS,
  Odoo login works with the already-rotated admin credentials **and**
  shows the existing local records/attachments (not a fresh empty
  database), Supabase Studio login works with
  `DASHBOARD_USERNAME`/`DASHBOARD_PASSWORD` and shows the existing
  schema/data.
- Local: after `docker compose down`/`up -d` around the migration copy,
  confirm the local stack still boots normally and local data is
  unaffected (we copy, never move, the local directories).

## Deliverables

1. Git repo initialized, `.gitignore` updated, secrets scrubbed,
   `.env.example` added, `entrypoint.sh` patched, pushed to `main`.
2. `README.MD` updated to describe the deploy flow (repo → Dokploy →
   domains) alongside the existing local quick-start instructions.
3. A step-by-step Dokploy runbook at `DEPLOY-RUNBOOK.local.md` —
   **not committed to git** (gitignored) — covering GitHub App install,
   Compose app creation, the data migration copy (exact `rsync`/`tar`
   commands, ownership fix), exact env var names to paste, the two
   domain entries with ports, auto-deploy toggle, and first-deploy
   verification checklist (including confirming existing data is
   present, not a fresh instance).
