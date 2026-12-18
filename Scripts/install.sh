#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET_USER="${SUDO_USER:-$USER}"
HELPER_DST="/usr/local/libexec/luciole-power-helper"
SUDOERS_FILE="/etc/sudoers.d/luciole"
APP_SRC="$ROOT_DIR/build/Luciole.app"
APP_DST="/Applications/Luciole.app"

if [[ ! -d "$APP_SRC" ]]; then
  "$ROOT_DIR/Scripts/bundle.sh"
fi

echo "==> Installing hardened root power helper..."
sudo mkdir -p /usr/local/libexec
sudo cp "$ROOT_DIR/Scripts/luciole-power-helper" "$HELPER_DST"
sudo chown root:wheel "$HELPER_DST"
sudo chmod 755 "$HELPER_DST"

echo "==> Installing restricted sudoers rule for user '$TARGET_USER'..."
TMP_SUDOERS="$(mktemp)"
cat > "$TMP_SUDOERS" <<EOF
$TARGET_USER ALL=(root) NOPASSWD: $HELPER_DST sleep disable, $HELPER_DST sleep enable, $HELPER_DST battery-mode 0, $HELPER_DST battery-mode 1, $HELPER_DST battery-mode 2
EOF
sudo visudo -cf "$TMP_SUDOERS"
sudo cp "$TMP_SUDOERS" "$SUDOERS_FILE"
sudo chown root:wheel "$SUDOERS_FILE"
sudo chmod 440 "$SUDOERS_FILE"
rm -f "$TMP_SUDOERS"

echo "==> Installing $APP_DST..."
pkill -x Luciole 2>/dev/null || true
rm -rf "$APP_DST"
cp -R "$APP_SRC" "$APP_DST"

echo "==> Installation complete. Launch with: open -a Luciole"
