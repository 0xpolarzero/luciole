#!/usr/bin/env bash
set -euo pipefail

echo "==> Stopping Luciole and restoring normal sleep..."
pkill -x Luciole 2>/dev/null || true
sudo /usr/bin/pmset -a disablesleep 0

echo "==> Removing app, helper, and sudoers rule..."
rm -rf /Applications/Luciole.app
sudo rm -f /usr/local/libexec/luciole-power-helper
sudo rm -f /etc/sudoers.d/luciole

echo "==> Luciole uninstalled cleanly."
