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

## Dokploy configuration (executed by the user via runbook)

1. Install/authorize the Dokploy GitHub App on the `NibrasoftNet` org,
   scoped to (at least) the `gigasecure-management` repo.
2. Create a Dokploy "Compose" application pointing at that repo,
   branch `main`, compose file path `docker-compose.yml`.
3. Enable auto-deploy (redeploy on push to `main`) — this is the CI/CD
   trigger; no separate CI runner.
4. Set environment variables in the Environment tab: every key from
   `.env.example` (real values from local `.env`) plus
   `ODOO_MASTER_PASSWORD`.
5. Add two Domains in the Dokploy UI:
   - `gigasecure.nibrasoft.com` → service `odoo19`, container port
     `8069`, HTTPS on (Let's Encrypt via Dokploy's Traefik).
   - `sb-gigasecure.nibrasoft.com` → service `kong`, container port
     `8000`, HTTPS on.
6. Trigger first deploy, verify both URLs load and TLS certs issue.

## Deployment flow (steady state)

```
local commit → git push origin main → Dokploy webhook fires
  → docker compose pull/build → docker compose up -d
  → Traefik routes gigasecure.nibrasoft.com / sb-gigasecure.nibrasoft.com
```

## Error handling / rollback

- Dokploy keeps previous container images; a failed deploy (health
  check failure on `db`, `auth`, `kong`, etc. — all already defined in
  `docker-compose.yml`) is visible in the Dokploy deploy log, and the
  user can roll back to the prior deploy from the Dokploy UI.
- `entrypoint.sh`'s new secret-injection step fails loudly (non-zero
  exit) if `sed` can't find the `admin_passwd` line, rather than
  silently booting with a placeholder password in production.

## Testing / verification

- Local: `docker compose config` to confirm the compose file still
  parses after any edits; local stack still boots against `.env`
  exactly as before (no behavior change for local dev).
- After first Dokploy deploy: confirm both domains resolve over HTTPS,
  Odoo login works with the already-rotated admin credentials, Supabase
  Studio login works with `DASHBOARD_USERNAME`/`DASHBOARD_PASSWORD`.

## Deliverables

1. Git repo initialized, `.gitignore` updated, secrets scrubbed,
   `.env.example` added, `entrypoint.sh` patched, pushed to `main`.
2. `README.MD` updated to describe the deploy flow (repo → Dokploy →
   domains) alongside the existing local quick-start instructions.
3. A step-by-step Dokploy runbook at `DEPLOY-RUNBOOK.local.md` —
   **not committed to git** (gitignored) — covering GitHub App install,
   Compose app creation, exact env var names to paste, the two domain
   entries with ports, auto-deploy toggle, and first-deploy verification
   checklist.
