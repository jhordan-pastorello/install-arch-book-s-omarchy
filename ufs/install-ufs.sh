#!/usr/bin/env bash
# Correção do eUFS interno do Galaxy Book S (controlador Lakefield UFS 8086:98fa) para kernels 7.3+.
# Uso: sudo ./ufs/install-ufs.sh
#
# Sintoma sem a correção: "I/O error, dev sda", "NOP OUT failed -12", "link recovery failed";
# o sistema instalado perde arquivos (sudo, pacman e comandos somem com Input/output error).
#
# Causas encontradas no 7.3.6:
#   1. a equalização TX nova do ufshcd_core (retrieve/store_txeq_setting) derruba o link do eUFS;
#   2. o eUFS não volta do runtime suspend (ufshcd_wl_runtime_resume -> reset falha).
#
# O que faz:
#   - /etc/modprobe.d/books-ufs.conf: desliga TX-EQ e MCQ no ufshcd_core;
#   - /etc/udev/rules.d/99-books-ufs.rules: mantém o controlador e os dispositivos UFS sempre ativos
#     (rpm_lvl=0, spm_lvl=0, power/control=on);
#   - leva os dois arquivos e o ufshcd_pci para o initramfs;
#   - repete os parâmetros na linha do kernel (grupo "books-ufs");
#   - reconstrói a imagem de boot.
# Custo: o UFS não entra em economia de energia (um pouco mais de consumo, inclusive em s2idle).
# Para desfazer: sudo ./ufs/uninstall-ufs.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../lib/boot.sh
source "$ROOT/lib/boot.sh"
PARAMS="ufshcd_core.retrieve_txeq_setting=N ufshcd_core.store_txeq_setting=N ufshcd_core.use_mcq_mode=N"

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERRO: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "rode como root: sudo $0"
lspci -nn | grep -q '8086:98fa' || die "controlador UFS 8086:98fa (Lakefield) não encontrado: isto é só para o Galaxy Book S"

log "modprobe e udev"
install -Dm644 "$ROOT/ufs/books-ufs.conf" /etc/modprobe.d/books-ufs.conf
install -Dm644 "$ROOT/ufs/99-books-ufs.rules" /etc/udev/rules.d/99-books-ufs.rules
udevadm control --reload || true

log "initramfs"
if [[ -d /etc/mkinitcpio.conf.d ]] || [[ -f /etc/mkinitcpio.conf ]]; then
  install -Dm644 "$ROOT/ufs/zz-books-ufs.conf" /etc/mkinitcpio.conf.d/zz-books-ufs.conf
fi

log "Linha do kernel"
set_cmdline books-ufs "$PARAMS"

log "Aplicando agora no UFS em uso (sem recarregar o driver)"
H=/sys/bus/pci/devices/0000:00:12.5
echo on > "$H/power/control" 2>/dev/null || true
echo 0 > "$H/rpm_lvl" 2>/dev/null || true
echo 0 > "$H/spm_lvl" 2>/dev/null || true
for d in /sys/bus/pci/devices/0000:00:12.5/host*/target*/*/power/control; do echo on > "$d" 2>/dev/null || true; done

log "Reconstruindo a imagem de boot"
rebuild_boot

log "Pronto. Reinicie com: systemctl reboot"
echo "Depois confira: cat /proc/cmdline | grep -o 'ufshcd_core[^ ]*'  e  cat /sys/block/sda/device/ioerr_cnt"
