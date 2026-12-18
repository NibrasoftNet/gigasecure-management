#!/bin/bash

set -e

# set the postgres database host, port, user and password according to the environment
# and pass them as arguments to the odoo process if not present in the config file
: ${HOST:=${DB_PORT_5432_TCP_ADDR:='db'}}
: ${PORT:=${DB_PORT_5432_TCP_PORT:=5432}}
: ${USER:=${DB_ENV_POSTGRES_USER:=${POSTGRES_USER:='odoo'}}}
: ${PASSWORD:=${DB_ENV_POSTGRES_PASSWORD:=${POSTGRES_PASSWORD:='odoo19@2025'}}}

# install python packages
# pip3 install pip --upgrade                # may cause errors
pip3 install -r /etc/odoo/requirements.txt

# Install logrotate if not already installed
if ! dpkg -l | grep -q logrotate; then
    apt-get update && apt-get install -y logrotate
fi

# Copy logrotate config
cp /etc/odoo/logrotate /etc/logrotate.d/odoo

# Start cron daemon (required for logrotate)
cron

# Build a runtime copy of odoo.conf with the master password injected from the
# environment. We never edit the source config (baked into the image or mounted),
# so the secret cannot leak back into etc/odoo.conf or git.
SOURCE_ODOO_RC="${ODOO_RC:-/etc/odoo/odoo.conf}"
RUNTIME_ODOO_RC="/tmp/odoo-runtime.conf"

if [ ! -f "$SOURCE_ODOO_RC" ]; then
    echo "ERROR: Odoo config not found at $SOURCE_ODOO_RC" >&2
    exit 1
fi

if [ -z "${ODOO_MASTER_PASSWORD:-}" ] || [ "$ODOO_MASTER_PASSWORD" = "CHANGE_ME_VIA_ENV" ] || [ "$ODOO_MASTER_PASSWORD" = "CHANGE_ME_STRONG_RANDOM_PASSWORD" ]; then
    echo "ERROR: ODOO_MASTER_PASSWORD must be set to a real value (see .env.example / Dokploy environment)." >&2
    exit 1
fi

OLD_UMASK="$(umask)"
umask 077
found_admin_passwd=0
while IFS= read -r line || [ -n "$line" ]; do
    if [[ "$line" =~ ^[[:space:]]*admin_passwd[[:space:]]*= ]]; then
        printf 'admin_passwd = %s\n' "$ODOO_MASTER_PASSWORD"
        found_admin_passwd=1
    else
        printf '%s\n' "$line"
    fi
done < "$SOURCE_ODOO_RC" > "$RUNTIME_ODOO_RC"
umask "$OLD_UMASK"

if [ "$found_admin_passwd" -ne 1 ]; then
    rm -f "$RUNTIME_ODOO_RC"
    echo "ERROR: admin_passwd line not found in $SOURCE_ODOO_RC; refusing to start with an unset master password." >&2
    exit 1
fi

chmod 600 "$RUNTIME_ODOO_RC"
export ODOO_RC="$RUNTIME_ODOO_RC"

DB_ARGS=()
function check_config() {
    param="$1"
    value="$2"
    if grep -q -E "^\s*\b${param}\b\s*=" "$ODOO_RC" ; then       
        value=$(grep -E "^\s*\b${param}\b\s*=" "$ODOO_RC" |cut -d " " -f3|sed 's/["\n\r]//g')
    fi;
    DB_ARGS+=("--${param}")
    DB_ARGS+=("${value}")
}
check_config "db_host" "$HOST"
check_config "db_port" "$PORT"
check_config "db_user" "$USER"
check_config "db_password" "$PASSWORD"

case "$1" in
    -- | odoo)
        shift
        if [[ "$1" == "scaffold" ]] ; then
            exec odoo "$@"
        else
            wait-for-psql.py "${DB_ARGS[@]}" --timeout=30
            exec odoo --config="$ODOO_RC" "$@" "${DB_ARGS[@]}" "-i base"
        fi
        ;;
    -*)
        wait-for-psql.py "${DB_ARGS[@]}" --timeout=30
        exec odoo --config="$ODOO_RC" "$@" "${DB_ARGS[@]}" "-i base"
        ;;
    *)
        exec "$@"
esac

exit 1
