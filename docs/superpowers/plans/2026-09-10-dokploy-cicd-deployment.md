# Dokploy CI/CD Deployment Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Get this docker-compose stack from "local only, no git repo" to "pushed to a public GitHub repo with no leaked secrets, ready for Dokploy to auto-deploy on every push to `main`, with production seeded from the existing local Odoo/Supabase data."

**Architecture:** Template out every secret-bearing file (`.env` → `.env.example`, `etc/odoo.conf`'s `admin_passwd` → placeholder + runtime injection), harden `.gitignore` against business data and local tooling dirs, commit only what's safe for a public repo, and hand off every VPS/Dokploy/DNS action as a self-contained runbook — this plan's executor has no VPS or Dokploy access.

**Tech Stack:** bash, git, GitHub CLI (`gh`, already authenticated with push access to the target repo), Docker Compose (stack already running locally).

**Spec:** `docs/superpowers/specs/2026-09-10-dokploy-cicd-deployment-design.md`

## Global Constraints

- Target repo: `git@github.com:NibrasoftNet/gigasecure-management.git`, branch `main` (already exists, `SofienRogue` has push access; local repo is already `git init`'d on `main` with the spec as its only commits).
- The repo is **public** — no real secret value (from `.env` or `etc/odoo.conf`'s `admin_passwd`) may ever be written into a committed file. Every task that touches a secret-bearing file ends with a grep-based leak check before commit.
- No VPS/Dokploy/DNS action is executed by this plan's executor — anything requiring that access is written into `DEPLOY-RUNBOOK.local.md` for the user to run themselves, per the spec's "Dokploy configuration" and "Data migration" sections.
- No behavior change for local dev: after all tasks, `docker compose up -d` from this directory must still work exactly as it does today, using the same real secrets it uses today.
- Production must start from the existing local Postgres data directory and Odoo filestore (raw copy, not `pg_dump`), not a fresh/empty instance — see spec's "Data migration" section for why (Supabase Vault decryption requires the same `VAULT_ENC_KEY` the data was encrypted with).

---

## Task 1: Harden `.gitignore`

**Files:**
- Modify: `.gitignore`

**Interfaces:**
- Produces: a `.gitignore` that Task 7's `git add` relies on to keep secrets/business data/tooling dirs out of every commit in this plan.

- [ ] **Step 1: Add the new ignore entries**

Append to the end of `.gitignore`:

```
# secrets (real values live in Dokploy's env vars in production, and
# in this untracked .env locally — see .env.example for the template)
.env

# business data, not infra
ITOONER-Price-List-20260326.xlsx

# operational runbook — contains VPS/Dokploy specifics, not for a public repo
DEPLOY-RUNBOOK.local.md

# local editor/tooling config, unrelated to the Odoo/Supabase stack
.agents/
.claude/
.idea/
skills-lock.json
```

- [ ] **Step 2: Verify each path is now ignored**

Run:
```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
for p in .env ITOONER-Price-List-20260326.xlsx DEPLOY-RUNBOOK.local.md .agents .claude .idea skills-lock.json; do
  git check-ignore -q "$p" && echo "OK ignored: $p" || echo "FAIL not ignored: $p"
done
```
Expected: `OK ignored: <path>` for all seven paths, no `FAIL` lines.

- [ ] **Step 3: Commit**

```bash
git add .gitignore
git commit -m "chore: gitignore secrets, business data, and local tooling dirs"
```

---

## Task 2: Create `.env.example`

**Files:**
- Create: `.env.example`
- Read (not modified): `.env`

**Interfaces:**
- Produces: `.env.example` — every key that exists in `.env`, real secret values replaced with clearly-labeled placeholders, everything else (ports, feature flags, non-secret identifiers) kept identical to today's `.env` so local dev setup instructions stay accurate.

- [ ] **Step 1: Write `.env.example`**

Create `.env.example` with this exact content:

```
############
# Secrets
# YOU MUST CHANGE THESE BEFORE GOING INTO PRODUCTION
# (In this project: production values are set as environment variables
# in the Dokploy project UI, not committed here. Generate strong values
# for local dev too — see comments below.)
############

POSTGRES_PASSWORD=CHANGE_ME_STRONG_RANDOM_PASSWORD
JWT_SECRET=CHANGE_ME_40_CHAR_RANDOM_SECRET     # 40 chars
ANON_KEY=CHANGE_ME_GENERATE_WITH_JWT_SECRET_ABOVE
SERVICE_ROLE_KEY=CHANGE_ME_GENERATE_WITH_JWT_SECRET_ABOVE
DASHBOARD_USERNAME=admin
DASHBOARD_PASSWORD=CHANGE_ME_STRONG_RANDOM_PASSWORD
SECRET_KEY_BASE=CHANGE_ME_64_CHAR_RANDOM_SECRET
VAULT_ENC_KEY=CHANGE_ME_EXACTLY_32_CHARS     # exactly 32 chars
PG_META_CRYPTO_KEY=CHANGE_ME_32_CHAR_RANDOM_SECRET

# Access to Storage via S3 protocol endpoint
S3_PROTOCOL_ACCESS_KEY_ID=CHANGE_ME_S3_ACCESS_KEY_ID
S3_PROTOCOL_ACCESS_KEY_SECRET=CHANGE_ME_S3_ACCESS_KEY_SECRET


############
# Odoo master password (database manager) — not read from etc/odoo.conf
# directly in production; entrypoint.sh injects it from this var at
# container boot. Locally, set it to match whatever you put in
# etc/odoo.conf so behavior is unchanged; leave unset to use
# etc/odoo.conf's value as-is.
############
ODOO_MASTER_PASSWORD=CHANGE_ME_STRONG_RANDOM_PASSWORD


############
# Database - You can change these to any PostgreSQL database that has logical replication enabled.
############

POSTGRES_HOST=db
POSTGRES_DB=gigasecure_erp
POSTGRES_PORT=5432
# default user is postgres


############
# Supavisor -- Database pooler
############
# Port Supavisor listens on for transaction pooling connections
POOLER_PROXY_PORT_TRANSACTION=6543
# Maximum number of PostgreSQL connections Supavisor opens per pool
POOLER_DEFAULT_POOL_SIZE=20
# Maximum number of client connections Supavisor accepts per pool
POOLER_MAX_CLIENT_CONN=100
# Unique tenant identifier
POOLER_TENANT_ID=gigasecure-network-equipment
# Pool size for internal metadata storage used by Supavisor
# This is separate from client connections and used only by Supavisor itself
POOLER_DB_POOL_SIZE=5


############
# API Proxy - Configuration for the Kong Reverse proxy.
############

KONG_HTTP_PORT=8000
KONG_HTTPS_PORT=8443


############
# API - Configuration for PostgREST.
############

PGRST_DB_SCHEMAS=public,storage,graphql_public

# Max number of rows returned by a request
PGRST_DB_MAX_ROWS=1000

# Extra schemas added to the search_path of every request
PGRST_DB_EXTRA_SEARCH_PATH=public


############
# Auth - Configuration for the GoTrue authentication server.
############

## General
SITE_URL=http://localhost:3000
ADDITIONAL_REDIRECT_URLS=
JWT_EXPIRY=3600
DISABLE_SIGNUP=false
API_EXTERNAL_URL=http://localhost:8000

## Mailer Config
MAILER_URLPATHS_CONFIRMATION="/auth/v1/verify"
MAILER_URLPATHS_INVITE="/auth/v1/verify"
MAILER_URLPATHS_RECOVERY="/auth/v1/verify"
MAILER_URLPATHS_EMAIL_CHANGE="/auth/v1/verify"

## Email auth
ENABLE_EMAIL_SIGNUP=true
ENABLE_EMAIL_AUTOCONFIRM=false
SMTP_ADMIN_EMAIL=admin@example.com
SMTP_HOST=supabase-mail
SMTP_PORT=2500
SMTP_USER=fake_mail_user
SMTP_PASS=fake_mail_password
SMTP_SENDER_NAME=fake_sender
ENABLE_ANONYMOUS_USERS=false

## Phone auth
ENABLE_PHONE_SIGNUP=true
ENABLE_PHONE_AUTOCONFIRM=true


############
# Studio - Configuration for the Dashboard
############

STUDIO_DEFAULT_ORGANIZATION="My Organization"
STUDIO_DEFAULT_PROJECT="My Project"

STUDIO_PORT=3000
# replace if you intend to use Studio outside of localhost
SUPABASE_PUBLIC_URL=http://localhost:8000

# Enable webp support
IMGPROXY_ENABLE_WEBP_DETECTION=true

# Add your OpenAI API key to enable SQL Editor Assistant
OPENAI_API_KEY=


############
# Storage - Configuration for Storage
############

# S3 bucket when using S3 backend, directory name when using 'file'
GLOBAL_S3_BUCKET=stub

# Used for S3 protocol endpoint configuration
REGION=stub

# Used by MinIO when added via:
# docker compose -f docker-compose.yml -f docker-compose.s3.yml up -d
MINIO_ROOT_USER=admin
MINIO_ROOT_PASSWORD=CHANGE_ME_STRONG_RANDOM_PASSWORD

# Equivalent to project_ref as described here:
# https://supabase.com/docs/guides/storage/s3/authentication#session-token
STORAGE_TENANT_ID=stub


############
# Functions - Configuration for Functions
############
# NOTE: VERIFY_JWT applies to all functions. Per-function VERIFY_JWT is not supported yet.
FUNCTIONS_VERIFY_JWT=false


############
# Logs - Configuration for Analytics
# Please refer to https://supabase.com/docs/reference/self-hosting-analytics/introduction
############

# Change vector.toml sinks to reflect this change
# these cannot be the same value
LOGFLARE_PUBLIC_ACCESS_TOKEN=CHANGE_ME_RANDOM_TOKEN
LOGFLARE_PRIVATE_ACCESS_TOKEN=CHANGE_ME_RANDOM_TOKEN

# Docker socket location - this value will differ depending on your OS
DOCKER_SOCKET_LOCATION=/var/run/docker.sock

# Google Cloud Project details
GOOGLE_PROJECT_ID=GOOGLE_PROJECT_ID
GOOGLE_PROJECT_NUMBER=GOOGLE_PROJECT_NUMBER


############
# TLS Proxy - Optional Caddy or Nginx reverse proxy with Let's Encrypt
############

# Domain name for the proxy (must point to your server)
PROXY_DOMAIN=your-domain.example.com

# Email for Let's Encrypt certificate notifications (nginx only, Caddy uses PROXY_DOMAIN).
CERTBOT_EMAIL=admin@example.com
```

- [ ] **Step 2: Verify no real secret values leaked into the template**

Run (reads current real values out of `.env` at check time — never hardcode them anywhere in a plan or script):
```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
for key in POSTGRES_PASSWORD JWT_SECRET ANON_KEY SERVICE_ROLE_KEY DASHBOARD_PASSWORD \
           SECRET_KEY_BASE VAULT_ENC_KEY PG_META_CRYPTO_KEY S3_PROTOCOL_ACCESS_KEY_ID \
           S3_PROTOCOL_ACCESS_KEY_SECRET MINIO_ROOT_PASSWORD LOGFLARE_PUBLIC_ACCESS_TOKEN \
           LOGFLARE_PRIVATE_ACCESS_TOKEN; do
  real_val=$(grep "^${key}=" .env | cut -d= -f2-)
  if [ -n "$real_val" ] && grep -qF "$real_val" .env.example; then
    echo "LEAK: $key value found in .env.example"
  fi
done
echo "leak check done"
```
Expected: only `leak check done` printed — no `LEAK:` lines.

- [ ] **Step 3: Verify same key set (structure match)**

```bash
grep -oE '^[A-Z_][A-Z0-9_]*=' .env | sort -u > /tmp/env-keys.txt
grep -oE '^[A-Z_][A-Z0-9_]*=' .env.example | sort -u > /tmp/env-example-keys.txt
diff /tmp/env-keys.txt /tmp/env-example-keys.txt
```
Expected: no output except one added line, `ODOO_MASTER_PASSWORD=` (new key present only in `.env.example`/`.env`, not in the pre-migration `.env`) — see Task 3 Step 3 which adds this same key to the real `.env`.

- [ ] **Step 4: Commit**

```bash
git add .env.example
git commit -m "chore: add .env.example template with secrets placeholder'd out"
```

---

## Task 3: Template the Odoo master password out of `etc/odoo.conf`

**Files:**
- Modify: `etc/odoo.conf`
- Modify: `docker-compose.yml`
- Modify (not committed — gitignored): `.env`

**Interfaces:**
- Consumes: `ODOO_MASTER_PASSWORD` env var name, defined in Task 2's `.env.example`.
- Produces: `etc/odoo.conf` with a placeholder `admin_passwd`; `docker-compose.yml`'s `odoo19` service passes `ODOO_MASTER_PASSWORD` through to the container, for Task 4's entrypoint.sh logic to consume.

- [ ] **Step 1: Record today's real master password, then replace it with a placeholder in `etc/odoo.conf`**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
CURRENT_MASTER_PW=$(grep '^admin_passwd' etc/odoo.conf | sed 's/^admin_passwd *= *//')
echo "Captured current master password into \$CURRENT_MASTER_PW (not printed)"
sed -i "s|^admin_passwd = .*|admin_passwd = CHANGE_ME_VIA_ENV|" etc/odoo.conf
grep '^admin_passwd' etc/odoo.conf
```
Expected last line: `admin_passwd = CHANGE_ME_VIA_ENV`

- [ ] **Step 2: Add `ODOO_MASTER_PASSWORD` to `docker-compose.yml`'s `odoo19` service**

In `docker-compose.yml`, change:
```yaml
    environment:
      - HOST=${POSTGRES_HOST}
      - PORT=${POSTGRES_PORT}
      - USER=odoo
      - PASSWORD=${POSTGRES_PASSWORD}
      - PIP_BREAK_SYSTEM_PACKAGES=1
```
to:
```yaml
    environment:
      - HOST=${POSTGRES_HOST}
      - PORT=${POSTGRES_PORT}
      - USER=odoo
      - PASSWORD=${POSTGRES_PASSWORD}
      - PIP_BREAK_SYSTEM_PACKAGES=1
      - ODOO_MASTER_PASSWORD=${ODOO_MASTER_PASSWORD}
```

- [ ] **Step 3: Put the real master password into local `.env` so local dev is unaffected**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
echo "ODOO_MASTER_PASSWORD=${CURRENT_MASTER_PW}" >> .env
grep -c '^ODOO_MASTER_PASSWORD=' .env
```
Expected: `1` (still in the same shell session as Step 1, so `$CURRENT_MASTER_PW` is set — if running in a new shell, first re-run Step 1's capture line before this).

- [ ] **Step 4: Verify `docker compose config` resolves the new var and the file still parses**

```bash
docker compose config --services
docker compose config | grep -A1 'ODOO_MASTER_PASSWORD'
```
Expected: `docker compose config --services` lists all services with no error (confirms the compose file still parses); the second command shows `ODOO_MASTER_PASSWORD:` with a non-empty resolved value (confirms env wiring works) — this output is local-only, not written to any file.

- [ ] **Step 5: Verify no real secret value is present in the two files about to be committed**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
grep -qF "$CURRENT_MASTER_PW" etc/odoo.conf && echo "LEAK in etc/odoo.conf" || echo "OK etc/odoo.conf clean"
grep -qF "$CURRENT_MASTER_PW" docker-compose.yml && echo "LEAK in docker-compose.yml" || echo "OK docker-compose.yml clean"
```
Expected: `OK etc/odoo.conf clean` and `OK docker-compose.yml clean`.

- [ ] **Step 6: Commit**

```bash
git add etc/odoo.conf docker-compose.yml
git commit -m "chore: template Odoo master password out of odoo.conf, inject via env"
```
(`.env` is gitignored per Task 1 and is not staged here.)

---

## Task 4: Make `entrypoint.sh` inject `ODOO_MASTER_PASSWORD` at boot

**Files:**
- Modify: `entrypoint.sh`
- Test: `/tmp/claude-1000/-home-rogue-wave-digital-Desktop-Development-odoo-supabase/7b717cc0-f522-4592-8aec-06dccd5ff8a3/scratchpad/test_master_pw_injection.sh` (throwaway, not committed)

**Interfaces:**
- Consumes: `$ODOO_MASTER_PASSWORD` (from Task 3), `$ODOO_RC` (already set by the base `odoo:19` image to `/etc/odoo/odoo.conf`, already relied on by `entrypoint.sh`'s existing `check_config` function).
- Produces: `etc/odoo.conf`'s `admin_passwd` line is correct at every container boot, whether `ODOO_MASTER_PASSWORD` is set (production) or not (local, if a developer chooses to hand-edit `etc/odoo.conf` directly instead of using `.env`).

- [ ] **Step 1: Write an isolated test for the substitution logic**

Create `/tmp/claude-1000/-home-rogue-wave-digital-Desktop-Development-odoo-supabase/7b717cc0-f522-4592-8aec-06dccd5ff8a3/scratchpad/test_master_pw_injection.sh`:

```bash
#!/bin/bash
set -e

inject_master_password() {
    local rc_file="$1"
    local password="$2"
    if [ -n "$password" ]; then
        if ! grep -q '^admin_passwd[[:space:]]*=' "$rc_file"; then
            echo "ERROR: admin_passwd line not found in $rc_file; refusing to start with an unset master password." >&2
            return 1
        fi
        local escaped
        escaped=$(printf '%s' "$password" | sed -e 's/[\/&|]/\\&/g')
        sed -i "s|^admin_passwd[[:space:]]*=.*|admin_passwd = ${escaped}|" "$rc_file"
    fi
}

TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT

# Case 1: line present, password set with special chars -> replaced correctly
cat > "$TMPDIR/odoo.conf" <<'EOF'
[options]
admin_passwd = CHANGE_ME_VIA_ENV
data_dir = /etc/odoo
EOF
inject_master_password "$TMPDIR/odoo.conf" 'p@ss/word&with|specials'
result=$(grep '^admin_passwd' "$TMPDIR/odoo.conf")
expected='admin_passwd = p@ss/word&with|specials'
if [ "$result" = "$expected" ]; then
    echo "PASS: case 1 (replace with special chars)"
else
    echo "FAIL: case 1 — got: $result"
    exit 1
fi

# Case 2: line present, password unset -> file untouched
cat > "$TMPDIR/odoo2.conf" <<'EOF'
[options]
admin_passwd = unchanged
EOF
inject_master_password "$TMPDIR/odoo2.conf" ''
result=$(grep '^admin_passwd' "$TMPDIR/odoo2.conf")
if [ "$result" = "admin_passwd = unchanged" ]; then
    echo "PASS: case 2 (unset var leaves file alone)"
else
    echo "FAIL: case 2 — got: $result"
    exit 1
fi

# Case 3: line missing, password set -> fails loudly
cat > "$TMPDIR/odoo3.conf" <<'EOF'
[options]
data_dir = /etc/odoo
EOF
if inject_master_password "$TMPDIR/odoo3.conf" 'somepassword' 2>/tmp/err.txt; then
    echo "FAIL: case 3 — expected non-zero exit"
    exit 1
else
    if grep -q "admin_passwd line not found" /tmp/err.txt; then
        echo "PASS: case 3 (missing line fails loudly with a clear message)"
    else
        echo "FAIL: case 3 — wrong error message"
        exit 1
    fi
fi

echo "ALL PASS"
```

- [ ] **Step 2: Run it, confirm all three cases pass**

```bash
chmod +x /tmp/claude-1000/-home-rogue-wave-digital-Desktop-Development-odoo-supabase/7b717cc0-f522-4592-8aec-06dccd5ff8a3/scratchpad/test_master_pw_injection.sh
/tmp/claude-1000/-home-rogue-wave-digital-Desktop-Development-odoo-supabase/7b717cc0-f522-4592-8aec-06dccd5ff8a3/scratchpad/test_master_pw_injection.sh
```
Expected:
```
PASS: case 1 (replace with special chars)
PASS: case 2 (unset var leaves file alone)
PASS: case 3 (missing line fails loudly with a clear message)
ALL PASS
```

- [ ] **Step 3: Add the same logic to `entrypoint.sh`**

In `entrypoint.sh`, change:
```bash
check_config "db_host" "$HOST"
check_config "db_port" "$PORT"
check_config "db_user" "$USER"
check_config "db_password" "$PASSWORD"

case "$1" in
```
to:
```bash
check_config "db_host" "$HOST"
check_config "db_port" "$PORT"
check_config "db_user" "$USER"
check_config "db_password" "$PASSWORD"

# Inject the Odoo database-manager master password from the environment
# (Dokploy env var in production; optionally set in local .env for dev)
# so the real value never has to live in the committed odoo.conf.
if [ -n "$ODOO_MASTER_PASSWORD" ]; then
    if ! grep -q '^admin_passwd[[:space:]]*=' "$ODOO_RC"; then
        echo "ERROR: admin_passwd line not found in $ODOO_RC; refusing to start with an unset master password." >&2
        exit 1
    fi
    ESCAPED_MASTER_PASSWORD=$(printf '%s' "$ODOO_MASTER_PASSWORD" | sed -e 's/[\/&|]/\\&/g')
    sed -i "s|^admin_passwd[[:space:]]*=.*|admin_passwd = ${ESCAPED_MASTER_PASSWORD}|" "$ODOO_RC"
fi

case "$1" in
```

- [ ] **Step 4: Syntax-check the modified script**

```bash
bash -n /home/rogue-wave-digital/Desktop/Development/odoo-supabase/entrypoint.sh
echo "exit code: $?"
```
Expected: `exit code: 0`, no syntax error output.

- [ ] **Step 5: Verify against the live local container (entrypoint.sh is bind-mounted, no rebuild needed)**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
docker compose restart odoo19
sleep 15
docker exec odoo-supabase-odoo19-1 grep '^admin_passwd' /etc/odoo/odoo.conf
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:10019/web/login
```
Expected: the `grep` line shows `admin_passwd = <the same real password Task 3 captured>` (confirms the placeholder committed to git gets overwritten back to the real value at boot, from `.env`, so local dev is unaffected); `curl` prints `200` (confirms Odoo still boots healthy after the entrypoint change).

- [ ] **Step 6: Commit**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
git add entrypoint.sh
git commit -m "feat: inject Odoo master password from env at container boot"
rm -f /tmp/claude-1000/-home-rogue-wave-digital-Desktop-Development-odoo-supabase/7b717cc0-f522-4592-8aec-06dccd5ff8a3/scratchpad/test_master_pw_injection.sh
```

---

## Task 5: Update `README.MD` with the production deployment flow

**Files:**
- Modify: `README.MD`

**Interfaces:**
- Consumes: nothing from earlier tasks (documentation only), but references `DEPLOY-RUNBOOK.local.md` (Task 6) by name.

- [ ] **Step 1: Add a "Production Deployment" section**

In `README.MD`, immediately after the `## Access Points` table and its note (`> **Note**: Change / Expose ports...`) and before the `# Screenshots` heading, insert:

```markdown
## Production Deployment

This project deploys to production via [Dokploy](https://dokploy.com/)
on a self-hosted VPS, auto-redeploying on every push to `main`:

| Service | Production URL |
|---------|-----------------|
| Odoo | https://gigasecure.nibrasoft.com |
| Supabase Studio/API | https://sb-gigasecure.nibrasoft.com |

Real secrets are never committed — see `.env.example` for the variables
Dokploy's project Environment tab needs, and `etc/odoo.conf`'s
`admin_passwd` (templated; injected at container boot from
`ODOO_MASTER_PASSWORD`, see `entrypoint.sh`). Full Dokploy setup steps
(GitHub App install, domain config, initial data migration) live in
`DEPLOY-RUNBOOK.local.md`, kept out of this public repo.
```

- [ ] **Step 2: Verify the file still renders as valid markdown structure**

```bash
grep -n '^##' /home/rogue-wave-digital/Desktop/Development/odoo-supabase/README.MD
```
Expected: the heading list includes, in order, `## Quick Installation`, `## Usage`, `## Configuration`, `## Access Points`, `## Production Deployment`, then `# Screenshots` (a top-level heading, unchanged) — confirms the new section landed in the right place without breaking the existing ones.

- [ ] **Step 3: Commit**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
git add README.MD
git commit -m "docs: document production deployment flow in README"
```

---

## Task 6: Write `DEPLOY-RUNBOOK.local.md`

**Files:**
- Create: `DEPLOY-RUNBOOK.local.md` (repo root, gitignored — verified by Task 1)

**Interfaces:**
- Consumes: env var names from `.env.example` (Task 2), the `ODOO_MASTER_PASSWORD` variable (Task 3/4), the two domains and container ports from the spec.
- Produces: nothing consumed by later tasks — this is the terminal deliverable for the VPS/Dokploy side of the work, executed entirely by the user.

- [ ] **Step 1: Write the runbook**

Create `DEPLOY-RUNBOOK.local.md`:

```markdown
# Dokploy Deployment Runbook — gigasecure-management

Not committed to git (see `.gitignore`) — this file references your VPS
and Dokploy specifics. Work through it top to bottom; each step says
what to check before moving to the next.

## 0. Prerequisites

- [ ] SSH access to the Hostinger VPS confirmed: `ssh <VPS_SSH_USER>@<VPS_IP>`
- [ ] Dokploy dashboard reachable and you're logged in as an admin.
- [ ] DNS already points both domains at the VPS (done):
      `gigasecure.nibrasoft.com`, `sb-gigasecure.nibrasoft.com`.

## 1. Connect GitHub to Dokploy

1. In Dokploy: **Settings → Git Providers → GitHub → Install GitHub App**.
2. Authorize it for the `NibrasoftNet` organization, scoped to (at
   least) the `gigasecure-management` repository.

## 2. Create the Compose application (without deploying yet)

1. Dokploy: **Create Application → Compose**.
2. Repository: `NibrasoftNet/gigasecure-management`, branch: `main`.
3. Compose file path: `docker-compose.yml`.
4. Save, but do **not** click Deploy yet — this step only needs Dokploy
   to clone the repo onto the VPS.
5. Open the application's **General** (or **Advanced**) tab and note
   the absolute path Dokploy cloned the repo to on the VPS filesystem —
   write it down as `<APP_CODE_PATH>` for the next section (it typically
   looks like `/etc/dokploy/compose/<app-name>-<id>/code`, but confirm
   the exact value in your Dokploy version rather than assuming).

## 3. Data migration — seed production from local data (one-time)

This copies your current local Odoo database, Supabase schemas, and
Odoo attachments to the VPS, so production starts with today's data
instead of empty. See the spec's "Data migration" section for why a
raw directory copy is used instead of `pg_dump`/`pg_restore`.

On your **local machine**:

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase

# 1. Stop the local stack so the data directory isn't copied mid-write
docker compose down

# 2. Archive the three data directories
tar -czf /tmp/gigasecure-seed-data.tar.gz \
  postgresql etc/filestore volumes/storage

# 3. Copy the archive to the VPS
scp /tmp/gigasecure-seed-data.tar.gz <VPS_SSH_USER>@<VPS_IP>:/tmp/

# 4. Resume local dev
docker compose up -d
```

On the **VPS** (SSH in: `ssh <VPS_SSH_USER>@<VPS_IP>`):

```bash
cd <APP_CODE_PATH>     # the path you noted in step 2.5 above

# Extract into the compose app's directory, matching docker-compose.yml's
# bind-mount paths exactly
sudo tar -xzf /tmp/gigasecure-seed-data.tar.gz -C .

# Match local ownership (uid:gid 1000:1000) so the db/odoo19 containers
# can read/write the copied data
sudo chown -R 1000:1000 postgresql etc/filestore volumes/storage

rm /tmp/gigasecure-seed-data.tar.gz
```

Back on your **local machine**, clean up the archive:
```bash
rm /tmp/gigasecure-seed-data.tar.gz
```

## 4. Set environment variables in Dokploy

Dokploy application → **Environment** tab. For every key listed in this
repo's `.env.example`, set it to the **real value from your local
`.env`** (open `.env` locally to copy each value — never paste a real
secret into a chat, ticket, or any file that gets committed):

```
POSTGRES_PASSWORD
JWT_SECRET
ANON_KEY
SERVICE_ROLE_KEY
DASHBOARD_USERNAME
DASHBOARD_PASSWORD
SECRET_KEY_BASE
VAULT_ENC_KEY
PG_META_CRYPTO_KEY
S3_PROTOCOL_ACCESS_KEY_ID
S3_PROTOCOL_ACCESS_KEY_SECRET
ODOO_MASTER_PASSWORD
POSTGRES_HOST
POSTGRES_DB
POSTGRES_PORT
POOLER_PROXY_PORT_TRANSACTION
POOLER_DEFAULT_POOL_SIZE
POOLER_MAX_CLIENT_CONN
POOLER_TENANT_ID
POOLER_DB_POOL_SIZE
KONG_HTTP_PORT
KONG_HTTPS_PORT
PGRST_DB_SCHEMAS
PGRST_DB_MAX_ROWS
PGRST_DB_EXTRA_SEARCH_PATH
JWT_EXPIRY
DISABLE_SIGNUP
MAILER_URLPATHS_CONFIRMATION
MAILER_URLPATHS_INVITE
MAILER_URLPATHS_RECOVERY
MAILER_URLPATHS_EMAIL_CHANGE
ENABLE_EMAIL_SIGNUP
ENABLE_EMAIL_AUTOCONFIRM
SMTP_ADMIN_EMAIL
SMTP_HOST
SMTP_PORT
SMTP_USER
SMTP_PASS
SMTP_SENDER_NAME
ENABLE_ANONYMOUS_USERS
ENABLE_PHONE_SIGNUP
ENABLE_PHONE_AUTOCONFIRM
STUDIO_DEFAULT_ORGANIZATION
STUDIO_DEFAULT_PROJECT
STUDIO_PORT
IMGPROXY_ENABLE_WEBP_DETECTION
OPENAI_API_KEY
GLOBAL_S3_BUCKET
REGION
MINIO_ROOT_USER
MINIO_ROOT_PASSWORD
STORAGE_TENANT_ID
FUNCTIONS_VERIFY_JWT
LOGFLARE_PUBLIC_ACCESS_TOKEN
LOGFLARE_PRIVATE_ACCESS_TOKEN
DOCKER_SOCKET_LOCATION
GOOGLE_PROJECT_ID
GOOGLE_PROJECT_NUMBER
```

Then set these three to the **real production URLs** (different from
your local `.env`, which has `localhost` values — do not copy these
three from local):

```
SITE_URL=https://gigasecure.nibrasoft.com
API_EXTERNAL_URL=https://sb-gigasecure.nibrasoft.com
SUPABASE_PUBLIC_URL=https://sb-gigasecure.nibrasoft.com
```

## 5. Add the two domains

Dokploy application → **Domains** tab → **Add Domain**, twice:

| Domain | Service | Container Port | HTTPS |
|---|---|---|---|
| `gigasecure.nibrasoft.com` | `odoo19` | `8069` | on (Let's Encrypt) |
| `sb-gigasecure.nibrasoft.com` | `kong` | `8000` | on (Let's Encrypt) |

## 6. Enable auto-deploy

Dokploy application → **General** (or **Git**) tab → enable
**Auto Deploy** / **Watch Paths** for the `main` branch, so every push
triggers a redeploy automatically. This is the CI/CD loop — no
separate CI runner needed.

## 7. First deploy and verification checklist

Click **Deploy** in Dokploy, then:

- [ ] Deploy log shows all services (`db`, `auth`, `kong`, `odoo19`,
      `rest`, `storage`, `studio`, etc.) reaching a healthy state — if
      `db` fails, check for a permissions error first (see spec's
      "Error handling / rollback" section — it's almost always the
      `chown 1000:1000` step above).
- [ ] `https://gigasecure.nibrasoft.com` loads over HTTPS with a valid
      cert, and the Odoo login screen appears.
- [ ] Log into Odoo with the already-rotated admin credentials and
      confirm your existing records/attachments are present — **not**
      a fresh empty database.
- [ ] `https://sb-gigasecure.nibrasoft.com` loads over HTTPS with a
      valid cert, Supabase Studio login screen appears.
- [ ] Log into Studio with `DASHBOARD_USERNAME`/`DASHBOARD_PASSWORD`
      and confirm the existing schema/data is visible.
- [ ] Push a trivial commit (e.g. a README typo fix) to `main` and
      confirm Dokploy redeploys automatically without manual action.

Done — production is live and CI/CD is wired up.
```

- [ ] **Step 2: Verify it stays out of git and leaks no secrets**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
git check-ignore -q DEPLOY-RUNBOOK.local.md && echo "OK ignored" || echo "FAIL not ignored"
git status --porcelain | grep -F 'DEPLOY-RUNBOOK.local.md' || echo "OK not staged"
```
Expected: `OK ignored` and `OK not staged`.

No commit for this task — the file is intentionally never added to git.

---

## Task 7: Push the full repo to GitHub

**Files:**
- No new files — this task stages and pushes everything committed in Tasks 1–5 plus the remaining infra files not yet touched (`docker-compose.yml` from Task 3 already committed; `run.sh`, `update.sh`, `addons/`, `LICENSE`, `screenshots/`, `GigaSecure_logo_3.jpg`, `itooner.jpeg`, `template-landing.webp`, `docs/`).

**Interfaces:**
- Consumes: the `.gitignore` from Task 1 (relied on to exclude everything unsafe from `git add -A`).

- [ ] **Step 1: Stage everything and review what's staged**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
git add -A
git status
```
Expected: staged files include `run.sh`, `update.sh`, `addons/`, `LICENSE`, `screenshots/`, `GigaSecure_logo_3.jpg`, `itooner.jpeg`, `template-landing.webp`, `docs/superpowers/plans/2026-09-10-dokploy-cicd-deployment.md`. **Not** present anywhere in the output: `.env`, `ITOONER-Price-List-20260326.xlsx`, `DEPLOY-RUNBOOK.local.md`, `.agents/`, `.claude/`, `.idea/`, `skills-lock.json`, `postgresql/`, `etc/filestore/`, `etc/sessions/`, `etc/addons/`, `etc/odoo-server.log*`, `volumes/db/data`, `volumes/storage`.

- [ ] **Step 2: Leak-check the full staged diff against every real secret value**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
LEAK_FOUND=0
for key in POSTGRES_PASSWORD JWT_SECRET ANON_KEY SERVICE_ROLE_KEY DASHBOARD_PASSWORD \
           SECRET_KEY_BASE VAULT_ENC_KEY PG_META_CRYPTO_KEY S3_PROTOCOL_ACCESS_KEY_ID \
           S3_PROTOCOL_ACCESS_KEY_SECRET MINIO_ROOT_PASSWORD LOGFLARE_PUBLIC_ACCESS_TOKEN \
           LOGFLARE_PRIVATE_ACCESS_TOKEN ODOO_MASTER_PASSWORD; do
  real_val=$(grep "^${key}=" .env | cut -d= -f2-)
  if [ -n "$real_val" ] && git diff --cached | grep -qF "$real_val"; then
    echo "LEAK: $key found in staged diff"
    LEAK_FOUND=1
  fi
done
if [ "$LEAK_FOUND" = "0" ]; then
  echo "no leaks found in staged diff"
fi
```
Expected: `no leaks found in staged diff` only.

- [ ] **Step 3: Commit the remaining infra files**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
git commit -m "chore: add remaining infra files, addons, branding, and license"
```

- [ ] **Step 4: Add the remote and check for existing remote content**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
git remote add origin git@github.com:NibrasoftNet/gigasecure-management.git
git fetch origin
git log origin/main --oneline 2>&1 | head -20
```
Expected: either "fatal: couldn't find remote ref main" (repo is empty, nothing to reconcile) or a short list of existing commits — if the latter, stop and report back before pushing rather than force-pushing over it.

- [ ] **Step 5: Push**

```bash
cd /home/rogue-wave-digital/Desktop/Development/odoo-supabase
git push -u origin main
```
Expected: push succeeds, prints the new `main` branch tracking `origin/main`.

- [ ] **Step 6: Verify on GitHub**

```bash
gh repo view NibrasoftNet/gigasecure-management --web=false
gh api repos/NibrasoftNet/gigasecure-management/contents/.env 2>&1 | head -5
```
Expected: the repo view shows the pushed description/files; the `contents/.env` call returns a 404 (`.env` was never committed, confirming it's genuinely absent from the public repo, not just locally gitignored).

No further commit — this task's deliverable is the push itself.
