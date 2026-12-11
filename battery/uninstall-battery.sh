#!/usr/bin/env bash
# Remove o ishtp_eclite com o ID do Lakefield (a bateria some de novo depois de reiniciar).
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "rode como root: sudo $0" >&2; exit 1; }
dkms remove -m book-s-eclite -v 1.0 --all 2>/dev/null || true
rm -rf /usr/src/book-s-eclite-1.0
depmod -a
echo "Removido. Reinicie para voltar ao driver original."
