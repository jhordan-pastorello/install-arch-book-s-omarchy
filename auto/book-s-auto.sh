#!/usr/bin/env bash
# Manutenção automática do Galaxy Book S depois de atualizações do sistema.
# Chamado pelos ganchos do pacman (via systemd) e uma vez a cada boot.
#
#   book-s-auto.sh --kernel   i915 com os patches Lakefield para todo kernel instalado que não tiver
#   book-s-auto.sh --mesa     Mesa com o ID 0x9840, se o mesa instalado não tiver
#   book-s-auto.sh --all      os dois
#
# Nada aqui é destrutivo: se um build falhar, o pacote oficial continua instalado (a tela cai para o
# simpledrm / renderização por software) e o erro fica em /var/log/book-s-auto.log, com aviso na tela.
# Desligar: sudo touch /etc/book-s-auto.disable
set -uo pipefail

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # /opt/book-s-auto (cópia de video/ e lib/)
WORK=/var/tmp/book-s-auto
LOG=/var/log/book-s-auto.log
exec >>"$LOG" 2>&1
echo "=== $(date '+%F %T') $* ==="

[[ -e /etc/book-s-auto.disable ]] && { echo "desligado por /etc/book-s-auto.disable"; exit 0; }

# Um build por vez (gancho do pacman e checagem do boot podem coincidir).
exec 9>/run/book-s-auto.lock
flock 9

avisar() {
  # Notificação na sessão gráfica de cada usuário logado (mako/notify-send no Omarchy).
  local u uid
  for u in $(loginctl list-users --no-legend 2>/dev/null | awk '{print $2}'); do
    uid=$(id -u "$u" 2>/dev/null) || continue
    [[ -S /run/user/$uid/bus ]] || continue
    runuser -u "$u" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
      notify-send -a "Galaxy Book S" "$1" "$2" 2>/dev/null || true
  done
  echo "AVISO: $1 - $2"
}

esperar_pacman() {
  for _ in $(seq 1800); do
    [[ -e /var/lib/pacman/db.lck ]] || return 0
    sleep 1
  done
  echo "pacman ainda travado; desisto"; return 1
}

i915_ok() {  # o i915 do kernel $1 já tem o ID 0x9840?  (BOOK_S_FORCE=1 força recompilar, para teste)
  [[ ${BOOK_S_FORCE:-0} == 1 ]] && return 1
  modinfo -k "$1" -F alias i915 2>/dev/null | grep -qi 'd00009840'
}

kernel_base() {  # 7.3.6 a partir do Makefile dos headers
  awk -F' = ' '/^VERSION =/{v=$2} /^PATCHLEVEL =/{p=$2} /^SUBLEVEL =/{s=$2} END{ if (s=="" || s=="0") print v"."p; else print v"."p"."s }' "$1/Makefile"
}

fazer_kernel() {
  local mudou=0 k b ver src tb
  for d in /usr/lib/modules/*/; do
    k=$(basename "$d")
    b=$d/build
    [[ -f $d/modules.builtin && -d $b ]] || continue
    i915_ok "$k" && { echo "i915 de $k: ok"; continue; }
    echo "i915 de $k: sem os patches Lakefield, compilando"
    ver=$(kernel_base "$b")
    src=$WORK/linux-$ver
    if [[ ! -d $src/drivers/gpu/drm/i915 ]]; then
      mkdir -p "$WORK"
      tb=$WORK/linux-$ver.tar.xz
      curl -fL --retry 3 -o "$tb" "https://cdn.kernel.org/pub/linux/kernel/v${ver%%.*}.x/linux-$ver.tar.xz" || {
        avisar "Vídeo: falha ao baixar o kernel $ver" "Veja $LOG"; continue; }
      rm -rf "$src"; tar -xf "$tb" -C "$WORK" && rm -f "$tb"
    fi
    if [[ ! -e $src/.install-arch-book-s-patched ]]; then
      local p falhou=0
      for p in "$BASE"/video/patches/000[1-7]-*.patch; do
        (cd "$src" && patch -p1 --forward --silent < "$p") || { falhou=1; echo "patch falhou: $(basename "$p")"; }
      done
      if ((falhou)); then
        avisar "Vídeo: os patches do i915 não aplicam no kernel $ver" "A tela usa o modo básico. Veja $LOG"
        rm -rf "$src"; continue
      fi
      touch "$src/.install-arch-book-s-patched"
    fi
    if KVER=$k ALLOW_OTHER_KERNEL=1 "$BASE/video/scripts/build-install-i915.sh" "$src"; then
      mudou=1
      # fontes de versões antigas não servem mais
      find "$WORK" -maxdepth 1 -name 'linux-*' ! -name "linux-$ver" -exec rm -rf {} + 2>/dev/null || true
    else
      avisar "Vídeo: falha ao compilar o i915 para $k" "A tela usa o modo básico. Veja $LOG"
    fi
  done
  ((mudou)) && avisar "Vídeo atualizado" "O i915 do Galaxy Book S foi recompilado. Reinicie quando puder."
  return 0
}

fazer_mesa() {
  local lib
  lib=$(find /usr/lib -maxdepth 1 -name 'libgallium-*.so' -print -quit)
  if [[ -n $lib ]] && grep -aq 'LKF GT2' "$lib"; then
    echo "mesa: já tem o ID 0x9840"; return 0
  fi
  echo "mesa $(pacman -Q mesa | awk '{print $2}'): sem o ID 0x9840, recompilando (demora)"
  avisar "Recompilando o Mesa" "Leva algumas horas; até lá a GPU fica sem aceleração."
  if WORKDIR=$WORK "$BASE/video/scripts/build-install-mesa.sh"; then
    find "$WORK" -maxdepth 1 -name 'mesa-*' -mtime +1 -exec rm -rf {} + 2>/dev/null || true
    avisar "Mesa atualizado" "Aceleração da GPU de volta. Reinicie a sessão ou o notebook."
  else
    avisar "Mesa: falha ao recompilar" "A GPU fica sem aceleração. Veja $LOG"
  fi
}

esperar_pacman || exit 1
case "${1:---all}" in
  --kernel) fazer_kernel ;;
  --mesa) fazer_mesa ;;
  --all) fazer_kernel; fazer_mesa ;;
  *) echo "uso: $0 --kernel|--mesa|--all"; exit 2 ;;
esac
exit 0
