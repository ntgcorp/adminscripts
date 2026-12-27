#!/bin/bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OLLAMA_HOME="$(dirname "$SCRIPT_DIR")"
TS_DIR="$OLLAMA_HOME/tools/tailscale"
TS_DATA="$OLLAMA_HOME/data/tailscale"
TS_SOCK="$TS_DATA/tailscaled.sock"

mkdir -p "$TS_DATA"

# Carica il modulo TUN richiesto da Tailscale
sudo modprobe tun

# Avvia tailscaled in background se non già attivo
if ! pgrep -x "tailscaled" > /dev/null; then
  echo "[INFO] Avvio demone tailscaled (stato in $TS_DATA)..."
  sudo nohup "$TS_DIR/tailscaled" \
    --statedir="$TS_DATA" \
    --socket="$TS_SOCK" \
    > "$TS_DATA/tailscaled.log" 2>&1 &
  sleep 2
fi

# Connette il nodo alla tailnet (al primo avvio mostra il link di login)
sudo "$TS_DIR/tailscale" --socket="$TS_SOCK" up --hostname="geekom-mx"

echo -n "[OK] IP Tailscale del Geekom A6: "
"$TS_DIR/tailscale" --socket="$TS_SOCK" ip -4
