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

# Fail loud if the committed placeholder is still in effect, regardless of
# whether ODOO_MASTER_PASSWORD was set above (covers both "operator forgot
# to set the var" and "operator set it but the injection didn't take").
if grep -q '^admin_passwd[[:space:]]*=[[:space:]]*CHANGE_ME_VIA_ENV[[:space:]]*$' "$ODOO_RC"; then
    echo "ERROR: admin_passwd in $ODOO_RC is still the committed placeholder (CHANGE_ME_VIA_ENV). Set ODOO_MASTER_PASSWORD before starting." >&2
    exit 1
fi

case "$1" in
    -- | odoo)
        shift
        if [[ "$1" == "scaffold" ]] ; then
            exec odoo "$@"
        else
            wait-for-psql.py ${DB_ARGS[@]} --timeout=30
            exec odoo "$@" "${DB_ARGS[@]}" "-i base"
        fi
        ;;
    -*)
        wait-for-psql.py ${DB_ARGS[@]} --timeout=30
        exec odoo "$@" "${DB_ARGS[@]}" "-i base"
        ;;
    *)
        exec "$@"
esac

exit 1
