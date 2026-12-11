#!/usr/bin/env bash
# Reconstrói o pacote Mesa do Arch com o patch Lakefield e instala.
# Usa o PKGBUILD oficial da MESMA versão do mesa instalado (testado em 26.3.1-3);
# MESA_TAG=1-26.3.1-3 fixa outra versão. O patch só adiciona o ID 0x9840.
set -euo pipefail

VIDEO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKDIR="${WORKDIR:-/var/tmp/install-arch-book-s-video}"
MESA_VER="$(pacman -Q mesa 2>/dev/null | awk '{print $2}')"
TAG="${MESA_TAG:-${MESA_VER/:/-}}"
[[ -n $TAG ]] || TAG="1-26.3.1-3"
PKGDIR="$PKGDIR-$TAG"
URL="https://gitlab.archlinux.org/archlinux/packaging/packages/mesa/-/archive/${TAG}/${TAG}.tar.gz"
PATCH_ORIGEM="$VIDEO_DIR/patches/0008-mesa-iris-add-lakefield-9840.patch"
PATCH_DESTINO="0008-mesa-iris-add-lakefield-9840.patch"

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERRO: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "Rode como root: sudo $0"
[[ -f "$PATCH_ORIGEM" ]] || die "Patch não encontrado: $PATCH_ORIGEM"

for cmd in curl tar patch python3 makepkg pacman; do
  command -v "$cmd" >/dev/null 2>&1 || die "Ferramenta ausente: $cmd"
done

log "Preparando diretório de trabalho: $WORKDIR"
install -d -m 700 "$WORKDIR"

if [[ ! -d "$PKGDIR" ]]; then
  log "Baixando o PKGBUILD oficial do Mesa ($TAG)"
  curl -fL --retry 3 -o "$WORKDIR/mesa-${TAG}.tar.gz" "$URL"
  rm -rf "$PKGDIR" "$WORKDIR/mesa-extract"
  mkdir -p "$WORKDIR/mesa-extract"
  tar -xf "$WORKDIR/mesa-${TAG}.tar.gz" -C "$WORKDIR/mesa-extract"
  mv "$WORKDIR"/mesa-extract/*/ "$PKGDIR"
  rm -rf "$WORKDIR/mesa-extract"
else
  log "Reaproveitando $PKGDIR"
fi

cp -a "$PATCH_ORIGEM" "$PKGDIR/$PATCH_DESTINO"

log "Adicionando o patch ao PKGBUILD"
python3 - "$PKGDIR/PKGBUILD" "$PKGDIR/$PATCH_DESTINO" <<'PY'
import hashlib
import sys

pkgbuild, patch = sys.argv[1], sys.argv[2]
text = open(pkgbuild, encoding="utf-8").read()
dados = open(patch, "rb").read()
digest_sha = hashlib.sha256(dados).hexdigest()
digest_b2 = hashlib.blake2b(dados).hexdigest()


# Acrescenta no FIM do PKGBUILD: o PKGBUILD atual adiciona as crates do Rust a source+=() depois
# do bloco source=(), então inserir dentro do bloco desalinha os hashes. O prepare() aplica todo
# *.patch de source[], em qualquer posição.
marcador = "# --- install-arch-book-s: patch Lakefield 0x9840 ---"
if marcador not in text:
    text = text.rstrip() + "\n\n" + marcador + "\n" + \
        "source+=(0008-mesa-iris-add-lakefield-9840.patch)\n" + \
        "sha256sums+=('" + digest_sha + "')\n" + \
        "b2sums+=('" + digest_b2 + "')\n"
open(pkgbuild, "w", encoding="utf-8").write(text)
PY

bash -n "$PKGDIR/PKGBUILD" || die "PKGBUILD gerado inválido"

LIBGALLIUM="$(find /usr/lib -maxdepth 1 -name 'libgallium-*.so' -print -quit)"
if [[ -n "$LIBGALLIUM" && ! -e "${LIBGALLIUM}.orig" ]]; then
  log "Fazendo backup de $LIBGALLIUM"
  cp -a "$LIBGALLIUM" "${LIBGALLIUM}.orig"
fi

log "Instalando dependências de build"
pacman -S --needed --noconfirm base-devel >/dev/null
cd "$PKGDIR"
# O makepkg não roda como root: as dependências são instaladas aqui e o build roda como "nobody".
BUILD_USER="${BUILD_USER:-nobody}"
chown -R "$BUILD_USER:" "$PKGDIR"
chmod 755 "$WORKDIR"
asbuild() { runuser -u "$BUILD_USER" -- env HOME="$PKGDIR" GNUPGHOME="$PKGDIR/.gnupg" "$@"; }
mapfile -t DEPS < <(asbuild makepkg --printsrcinfo | awk -F' = ' '/^\t(make|check)?depends(_x86_64)? = /{print $2}' | sort -u)
mapfile -t FALTAM < <(pacman -T "${DEPS[@]}" || true)
if ((${#FALTAM[@]})); then
  pacman -S --needed --noconfirm --asdeps "${FALTAM[@]}"
fi

log "Reconstruindo o Mesa (pode demorar bastante no Lakefield)"
asbuild makepkg --nocheck --skippgpcheck --noconfirm -f

log "Instalando os pacotes gerados"
mapfile -t PKGS < <(ls "$PKGDIR"/*.pkg.tar.zst | grep -v -- '-debug-')
INSTALADOS=()
for p in "${PKGS[@]}"; do
  nome=$(pacman -Qqp "$p")
  pacman -Qq "$nome" >/dev/null 2>&1 && INSTALADOS+=("$p")
done
((${#INSTALADOS[@]})) || die "nenhum pacote do Mesa gerado corresponde a um pacote instalado"
pacman -U --noconfirm "${INSTALADOS[@]}"

log "Mesa reconstruído e instalado"
echo "Verifique com: strings /usr/lib/libgallium-*.so | grep 'LKF GT2'"
echo "Reinicie com: systemctl reboot"
