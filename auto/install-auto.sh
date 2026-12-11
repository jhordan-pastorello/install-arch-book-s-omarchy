#!/usr/bin/env bash
# Deixa o Galaxy Book S se manter sozinho depois de atualizações (pacman -Syu / omarchy-update).
# Uso: sudo ./auto/install-auto.sh
#
#   kernel novo -> recompila o i915 com os patches Lakefield para ele (gancho do pacman)
#   mesa novo   -> recompila o Mesa com o ID 0x9840 (gancho do pacman; demora horas, em segundo plano)
#   câmera      -> o cam-load.sh recompila os módulos se o kernel mudou (no boot)
#   a cada boot -> checagem 3 min depois de ligar, caso algum gancho tenha sido perdido
# Já eram automáticos: acpi_call (DKMS), libfprint (gancho próprio), UFS e ISH (não dependem da versão).
# Falhas aparecem como notificação na tela e em /var/log/book-s-auto.log.
# Desligar: sudo touch /etc/book-s-auto.disable    Remover: sudo ./auto/uninstall-auto.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST=/opt/book-s-auto

[[ $EUID -eq 0 ]] || { echo "rode como root: sudo $0" >&2; exit 1; }

echo "==> Copiando scripts e patches para $DEST"
rm -rf "$DEST.new"
mkdir -p "$DEST.new"
cp -a "$ROOT/video" "$ROOT/lib" "$DEST.new/"
install -m755 "$ROOT/auto/book-s-auto.sh" "$DEST.new/book-s-auto.sh"
rm -rf "$DEST"; mv "$DEST.new" "$DEST"

echo "==> Serviços, timer e ganchos do pacman"
for u in book-s-auto.service book-s-auto.timer book-s-auto-kernel.service book-s-auto-mesa.service; do
  install -Dm644 "$ROOT/auto/$u" "/etc/systemd/system/$u"
done
install -Dm644 "$ROOT/auto/95-book-s-kernel.hook" /etc/pacman.d/hooks/95-book-s-kernel.hook
install -Dm644 "$ROOT/auto/95-book-s-mesa.hook" /etc/pacman.d/hooks/95-book-s-mesa.hook
pacman -S --needed --noconfirm libnotify >/dev/null 2>&1 || true
systemctl daemon-reload
systemctl enable --now book-s-auto.timer

echo "==> Pronto"
echo "Log: /var/log/book-s-auto.log    Rodar agora: sudo systemctl start book-s-auto.service"
