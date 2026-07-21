#!/bin/sh
set -eu

: "${BIND_IP:?BIND_IP must be set (the IP this server should bind to, e.g. your Tailscale/VPN address)}"
MU_PORT="${MU_PORT:-7000}"
WAIT_IFACE="${WAIT_IFACE:-}"
MAX_WAIT="${MAX_WAIT:-60}"

if [ -n "$WAIT_IFACE" ]; then
  echo "[entrypoint] waiting for ${WAIT_IFACE} (${BIND_IP})..."
  waited=0
  while ! ip -4 addr show "$WAIT_IFACE" 2>/dev/null | grep -q "$BIND_IP"; do
    waited=$((waited + 1))
    if [ "$waited" -ge "$MAX_WAIT" ]; then
      echo "[entrypoint] ERROR: ${WAIT_IFACE}/${BIND_IP} not up after ${MAX_WAIT}s" >&2
      exit 1
    fi
    sleep 1
  done
  echo "[entrypoint] ${WAIT_IFACE} up, starting Multi-User Server"
fi

exec /app/Engine/Binaries/Linux/UnrealMultiUserServer \
  "-UDPMESSAGING_TRANSPORT_UNICAST=${BIND_IP}:${MU_PORT}" \
  -ConcertIgnore -unattended -stdout "$@"
