#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------------------------
# Enable Ollama for LAN access on Linux with systemd
# - Sets OLLAMA_HOST=0.0.0.0:11434 in a systemd override
# - Reloads and restarts the ollama service
# - Opens TCP port 11434 in ufw or firewalld (if installed)
# - Verifies the service is listening and prints a curl test command
# ------------------------------------------------------------------------------

# Require root privileges
if [[ $EUID -ne 0 ]]; then
  echo "Please run as root (e.g., sudo $0)"
  exit 1
fi

SERVICE="ollama.service"
PORT="11434"
HOST_BIND="0.0.0.0:${PORT}"

echo "==> Checking that ${SERVICE} exists..."
if ! systemctl status "${SERVICE}" >/dev/null 2>&1; then
  echo "ERROR: ${SERVICE} not found. Install Ollama first:"
  echo "  curl -fsSL https://ollama.com/install.sh | sh"
  exit 1
fi

echo "==> Creating/Updating systemd override to bind on ${HOST_BIND}..."
# Use systemctl edit to place override in /etc/systemd/system/ollama.service.d/override.conf
OVERRIDE_DIR="/etc/systemd/system/ollama.service.d"
OVERRIDE_FILE="${OVERRIDE_DIR}/override.conf"

mkdir -p "${OVERRIDE_DIR}"
cat > "${OVERRIDE_FILE}" <<'EOF'
[Service]
Environment="OLLAMA_HOST=0.0.0.0:11434"
EOF

echo "==> Reloading systemd and restarting Ollama..."
systemctl daemon-reload
systemctl restart ollama
systemctl enable ollama >/dev/null 2>&1 || true

# Open firewall if ufw or firewalld is present
echo "==> Checking firewall (ufw/firewalld) and opening TCP ${PORT} if needed..."
if command -v ufw >/dev/null 2>&1; then
  # Ensure ufw is enabled before allowing; if not enabled, we still add the rule
  ufw allow "${PORT}/tcp" || true
  echo "   ufw rule added: allow ${PORT}/tcp"
elif command -v firewall-cmd >/dev/null 2>&1; then
  firewall-cmd --add-port="${PORT}/tcp" --permanent || true
  firewall-cmd --reload || true
  echo "   firewalld rule added: port ${PORT}/tcp (permanent)"
else
  echo "   No ufw or firewalld detected. If you use another firewall, open TCP ${PORT} manually."
fi

# Verify listening on 0.0.0.0
echo "==> Verifying Ollama is listening on ${HOST_BIND}..."
if ss -tunlp | grep -E ":${PORT}\s" >/dev/null 2>&1; then
  echo "   ✓ Ollama appears to be listening on port ${PORT}"
else
  echo "   WARNING: Could not confirm listening on ${PORT}. Check logs: journalctl -u ollama -f"
fi

# Show server IPs and a test command
echo "==> Network interfaces detected (candidate LAN IPs):"
ip -4 -o addr show | awk '{print $2, $4}' | sed 's#/.*##' | column -t

SERVER_IP=$(ip -4 route get 8.8.8.8 2>/dev/null | awk '/src/ {print $7; exit}')
SERVER_IP=${SERVER_IP:-"your_server_ip"}

cat <<EOF

==> Test from another LAN machine:
    curl http://${SERVER_IP}:${PORT}/api/tags

==> Client usage example:
    export OLLAMA_HOST="http://${SERVER_IP}:${PORT}"
    ollama list

# If you get connection refused:
#  - Confirm the service:  systemctl status ollama
#  - Check logs:           journalctl -u ollama -f
#  - Check firewall:       ufw status   OR   firewall-cmd --list-ports
EOF

echo "All done."
