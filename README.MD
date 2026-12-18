# Gigasecure Network Equipment — Odoo × Supabase

Gigasecure Network Equipment's internal digital structure: Odoo ERP integrated with Supabase's full feature set (Table/SQL editor, database management).

Maintained by Gigasecure Network Equipment — contact: service.gigasecure@gmail.com

> This deployment is based on the open-source [minhng92/odoo-supabase](https://github.com/minhng92/odoo-supabase) template.

## Quick Installation

Install [docker](https://docs.docker.com/get-docker/) and [docker-compose](https://docs.docker.com/compose/install/) yourself, then run the following to set up an **Odoo-Supabase** instance.

### Default setup

Deploy to `odoo-supabase` with Odoo at `localhost:10019`, live chat at `localhost:20019`, and Supabase Studio at `localhost:8000`. Credentials:
- Odoo:
    - Email: admin
    - Password: admin
    - Master Password (DB): supplied via `ODOO_MASTER_PASSWORD` in `.env` (or Dokploy's Environment tab). `etc/odoo.conf` contains only the `CHANGE_ME_VIA_ENV` placeholder; `entrypoint.sh` injects the real value into a runtime copy at container boot and refuses to start if it is missing.
- Supabase Studio:
    - Username: set via `DASHBOARD_USERNAME` in `.env` (e.g. `your_admin_username`)
    - Password: set via `DASHBOARD_PASSWORD` in `.env` (a strong, non-default value)

```bash
# Require available ports: 10019, 20019, 8000
curl -s https://raw.githubusercontent.com/minhng92/odoo-supabase/master/run.sh | bash -s -- --destination odoo-supabase --port 10019 --chat 20019
```

### Custom ports and options

Deploy to a custom destination with custom ports:

```bash
curl -s https://raw.githubusercontent.com/minhng92/odoo-supabase/master/run.sh | bash -s -- --destination odoo-supabase --port 11019 --chat 21019 --kong-port 9000
```

All available arguments:

| Flag | Required | Default | Description |
|------|----------|---------|-------------|
| `--destination` | Yes | | Target folder to deploy |
| `--port` | Yes | | Odoo port |
| `--chat` | Yes | | Odoo live chat port |
| `--kong-port` | No | `8000` | Supabase Studio dashboard port |
| `--password` | No | (from `ODOO_MASTER_PASSWORD` / `etc/odoo.conf`) | Odoo master password |
| `--db-password` | No | (from `.env`) | PostgreSQL password |

If `curl` is not found, install it:

```bash
$ sudo apt-get install curl
# or
$ sudo yum install curl
```

## Usage

```bash
git clone git@github.com:minhng92/odoo-supabase.git
cd odoo-supabase
docker-compose up -d
```

## Configuration

- **Database**: Initializes `POSTGRES_DB=gigasecure_erp` for both Odoo and Supabase by default. Change the database name in `.env` if needed.
- **Database password in URLs**: `docker-compose.yml` uses `POSTGRES_PASSWORD_URLENCODED` (RFC 3986 percent-encoded form of `POSTGRES_PASSWORD`) inside connection-string URLs. If you change `POSTGRES_PASSWORD`, update both values; prefer URL-safe characters for new passwords.
- **Demo Data**: To set up Odoo with demo data, uncomment the second `command` in `docker-compose.yml`.
- **Limitation**: Multiple databases are not supported.

## Access Points

| Service | Credential | URL | Notes |
|---------|-----|-----|-------|
| Odoo | (fresh install default — set your own after first login) | http://localhost:10019 | Main application. |
| Odoo Live Chat | | http://localhost:20019 | Chat service |
| Supabase Studio | Defined by `DASHBOARD_USERNAME` / `DASHBOARD_PASSWORD` in `.env` | http://localhost:8000 | Port defined by `KONG_HTTP_PORT` in `.env` |

> **Note**: Change / Expose ports in configuration files (docker-compose.yml) if needed.

## Production Deployment

This project deploys to production via [Dokploy](https://dokploy.com/)
on a self-hosted VPS, auto-redeploying on every push to `main`:

| Service | Production URL |
|---------|-----------------|
| Odoo | https://gigasecure.io |
| Supabase Studio/API | https://supabase.gigasecure.io |

Real secrets are never committed — see `.env.example` for the variables
Dokploy's project Environment tab needs, and `etc/odoo.conf`'s
`admin_passwd` (templated; injected at container boot from
`ODOO_MASTER_PASSWORD`, see `entrypoint.sh`). Full Dokploy setup steps
(GitHub App install, domain config, initial data migration) live in
`DEPLOY-RUNBOOK.local.md`, kept out of this public repo.

# Screenshots

<p>
<img src="/screenshots/odoo-19-apps-screenshot.jpg" width="100%">
</p>

<p>
<img src="/screenshots/table-editor.jpg" width="100%">
</p>

<p>
<img src="/screenshots/sql-editor.jpg" width="100%">
</p>

<p>
<img src="/screenshots/database-table.jpg" width="100%">
</p>
