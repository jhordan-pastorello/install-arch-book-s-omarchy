#!/usr/bin/env bash
# Desfaz a correção do eUFS. ATENÇÃO: nos kernels 7.3+ o disco interno volta a dar I/O error.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/boot.sh
source "$ROOT/lib/boot.sh"
[[ $EUID -eq 0 ]] || { echo "rode como root: sudo $0" >&2; exit 1; }
rm -f /etc/modprobe.d/books-ufs.conf /etc/udev/rules.d/99-books-ufs.rules /etc/mkinitcpio.conf.d/zz-books-ufs.conf
unset_cmdline books-ufs "ufshcd_core.retrieve_txeq_setting ufshcd_core.store_txeq_setting ufshcd_core.use_mcq_mode"
rebuild_boot
echo "Removido. Reinicie com: systemctl reboot"
