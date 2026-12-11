#!/usr/bin/env bash
# Bateria do Galaxy Book S: faz o Linux enxergar a bateria (ícone, porcentagem, tempo restante).
# Uso: sudo ./battery/install-battery.sh
#
# Causa: no ACPI a bateria (\_SB.BAT1) depende do ECLT, o "EC-Lite" que roda no hub de sensores (ISH).
# O driver ishtp_eclite do kernel só procura o EC-Lite pelo ID INTC1035 (Tiger/Elkhart Lake); no
# Lakefield ele se chama INT3538 (mesmas regiões ACPI 0x9E/0x9F). Sem o EC-Lite, a dependência
# nunca é liberada e o kernel não cria a bateria.
#
# O que faz: instala por DKMS uma cópia do ishtp_eclite (kernel 7.3.6) que aceita também o INT3538.
# O DKMS recompila sozinho a cada kernel novo. Precisa do ISH ligado (regra 60-galaxybook-ish.rules do install.sh).
# Para desfazer: sudo ./battery/uninstall-battery.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/boot.sh
source "$ROOT/lib/boot.sh"
NAME=book-s-eclite VER=1.0 SRC=/usr/src/book-s-eclite-1.0

[[ $EUID -eq 0 ]] || { echo "rode como root: sudo $0" >&2; exit 1; }
grep -q INT3538 /sys/bus/acpi/devices/*/hid 2>/dev/null || { echo "EC-Lite INT3538 não encontrado: isto é só para o Galaxy Book S" >&2; exit 1; }

ensure_headers
command -v dkms >/dev/null || pacman -S --needed --noconfirm dkms

echo "==> Instalando o ishtp_eclite com o ID do Lakefield (DKMS)"
dkms remove -m "$NAME" -v "$VER" --all >/dev/null 2>&1 || true
rm -rf "$SRC"; install -d "$SRC"
install -m644 "$ROOT"/battery/src/{ishtp_eclite.c,Kbuild,Makefile,dkms.conf} "$SRC/"
dkms add -m "$NAME" -v "$VER"
dkms build -m "$NAME" -v "$VER"
dkms install -m "$NAME" -v "$VER" --force

echo "==> Carregando agora"
if [[ ! -e /sys/bus/pci/devices/0000:00:12.0/driver ]]; then
  modprobe intel_ish_ipc
  echo "8086 98fc" > /sys/bus/pci/drivers/intel_ish_ipc/new_id 2>/dev/null || true
  sleep 3
fi
modprobe -r intel_ishtp_eclite 2>/dev/null || true
modprobe intel_ishtp_eclite
for _ in $(seq 20); do [[ -e /sys/class/power_supply/BAT1 ]] && break; sleep 0.5; done

if [[ -e /sys/class/power_supply/BAT1 ]]; then
  echo "==> Bateria: $(cat /sys/class/power_supply/BAT1/capacity)% ($(cat /sys/class/power_supply/BAT1/status))"
else
  echo "AVISO: a bateria ainda não apareceu; reinicie e confira /sys/class/power_supply/BAT1" >&2
fi
