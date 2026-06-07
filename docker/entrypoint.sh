#!/usr/bin/env bash
# Entrypoint for the FiveM k8s image. Env:
#   TXADMIN_ENABLED    true = txAdmin web panel, false = direct boot (default)
#   FIVEM_LICENSE_KEY  Cfx.re key, injected as +set sv_licenseKey (direct mode)
#   DATABASE_URL       exposed to resources as the `database_url` ConVar
#   SERVER_CFG         server.cfg path (default /server-data/server.cfg)
set -euo pipefail

DATA_DIR=/server-data

# Ensure the expected layout exists in the (possibly fresh) volume.
mkdir -p "$DATA_DIR/resources" "$DATA_DIR/cache"

# Seed the baked-in skeleton resources only when the volume is still empty —
# never overwrite resources a user (or git-sync) already put there.
if [ -d /opt/fivem-skel/resources ] && [ -z "$(ls -A "$DATA_DIR/resources" 2>/dev/null)" ]; then
  echo "[entrypoint] Seeding skeleton resources into empty data volume..."
  cp -a /opt/fivem-skel/resources/. "$DATA_DIR/resources/"
fi

cd "$DATA_DIR"

if [ "${TXADMIN_ENABLED:-false}" = "true" ]; then
  echo "[entrypoint] Booting FXServer WITH txAdmin web panel (port ${TXHOST_TXA_PORT:-40120})."
  exec /opt/cfx-server/run.sh
fi

# Direct mode: pass license + DB on the command line (kept out of the ConfigMap),
# then exec the rendered server.cfg.
ARGS=()
if [ -n "${FIVEM_LICENSE_KEY:-}" ]; then
  ARGS+=(+set sv_licenseKey "${FIVEM_LICENSE_KEY}")
else
  echo "[entrypoint] WARNING: FIVEM_LICENSE_KEY is empty — the server will refuse"
  echo "[entrypoint]          to start. Set license.key / license.existingSecret."
fi

# Expose the DB URL as a ConVar — Lua: GetConvar('database_url', '').
if [ -n "${DATABASE_URL:-}" ]; then
  ARGS+=(+set database_url "${DATABASE_URL}")
fi

CFG="${SERVER_CFG:-/server-data/server.cfg}"
echo "[entrypoint] Booting FXServer directly from ${CFG} (no txAdmin)."
exec /opt/cfx-server/run.sh "${ARGS[@]}" +exec "${CFG}"
