#!/usr/bin/env bash
# Remove a manutenção automática. O i915 e o Mesa já instalados continuam como estão.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "rode como root: sudo $0" >&2; exit 1; }
systemctl disable --now book-s-auto.timer 2>/dev/null || true
rm -f /etc/systemd/system/book-s-auto{,-kernel,-mesa}.service /etc/systemd/system/book-s-auto.timer
rm -f /etc/pacman.d/hooks/95-book-s-kernel.hook /etc/pacman.d/hooks/95-book-s-mesa.hook
rm -rf /opt/book-s-auto /var/tmp/book-s-auto
systemctl daemon-reload
echo "Removido."
