#!/usr/bin/env bash
# Baixa do Microsoft Update Catalog os firmwares do Windows que a câmera e o microfone precisam.
# Eles não são redistribuíveis, por isso não estão no repositório: este script baixa direto da Microsoft.
# Uso: ./tools/fetch-windows-firmware.sh [DIRETÓRIO_DE_SAÍDA]   (padrão: ./windows-firmware)
#
# Gera:
#   cpd_component_signed.bin  -> câmera (IPU Lakefield); instale em /usr/lib/firmware/intel/ipu/ipu4p_fw.bin
#   dsp_fw_release.bin        -> DSP de áudio (microfone embutido); use com audio/scripts/install-audio-dsp.sh
set -euo pipefail

OUT="${1:-$PWD/windows-firmware}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
CATALOG=https://www.catalog.update.microsoft.com

die() { printf '\nERRO: %s\n' "$*" >&2; exit 1; }
for c in curl bsdtar sha1sum; do command -v "$c" >/dev/null || die "falta o comando $c (pacman -S curl libarchive coreutils)"; done
mkdir -p "$OUT"

# IDs das atualizações no catálogo e a URL que cada uma publica.
links() {
  local id=$1
  curl -fsSL "$CATALOG/DownloadDialog.aspx" \
    --data-urlencode "updateIDs=[{\"size\":0,\"languages\":\"\",\"uidInfo\":\"$id\",\"updateID\":\"$id\"}]" |
    grep -oE "url = '[^']+'" | sed "s/^url = '//; s/'$//"
}
search_ids() {
  curl -fsSL "$CATALOG/Search.aspx?q=$(printf %s "$1" | sed 's/ /%20/g')" |
    grep -oE "id='[0-9a-f-]{36}_link'" | grep -oE '[0-9a-f-]{36}' | sort -u
}

# Câmera: "Intel Corporation - System - 50.18362.4.1914" (SHA1 do CAB fixado no README da câmera)
CAM_SHA1=c109e8f659dbb1ed5fb097052351bcbeb5046448
echo "==> Câmera (Intel IPU, 50.18362.4.1914)"
url=""
for id in $(search_ids "50.18362.4.1914"); do
  url=$(links "$id" | grep "$CAM_SHA1" | head -1) && [[ -n $url ]] && break
done
[[ -n $url ]] || die "não achei o CAB da câmera no catálogo"
curl -fL --retry 3 -o "$WORK/cam.cab" "$url"
[[ $(sha1sum "$WORK/cam.cab" | cut -d' ' -f1) == "$CAM_SHA1" ]] || die "SHA1 do CAB da câmera não confere"
mkdir -p "$WORK/cam" && bsdtar -xf "$WORK/cam.cab" -C "$WORK/cam"
f=$(find "$WORK/cam" -iname cpd_component_signed.bin | head -1)
[[ -n $f ]] || die "cpd_component_signed.bin não está no CAB"
install -m644 "$f" "$OUT/cpd_component_signed.bin"
echo "   ok: $OUT/cpd_component_signed.bin"

# Áudio: Intel SST 10.28.0.9174 com suporte a VEN_8086&DEV_98C8 (Lakefield)
echo "==> DSP de áudio (Intel SST 10.28.0.9174, DEV_98C8)"
achou=0
for id in $(search_ids "10.28.0.9174"); do
  for u in $(links "$id"); do
    n=$WORK/sst-$(basename "$u")
    [[ -f $n ]] || curl -fsSL --retry 3 -o "$n" "$u" || continue
    d=${n%.cab}; mkdir -p "$d"; bsdtar -xf "$n" -C "$d" 2>/dev/null || continue
    grep -rqil 'DEV_98C8' "$d" --include='*.inf' || continue
    f=$(find "$d" -ipath '*fw*' -iname dsp_fw_release.bin | head -1)
    [[ -n $f ]] || continue
    install -m644 "$f" "$OUT/dsp_fw_release.bin"
    echo "   ok: $OUT/dsp_fw_release.bin (de $(basename "$u"))"
    achou=1; break 2
  done
done
[[ $achou -eq 1 ]] || die "não achei o dsp_fw_release.bin para DEV_98C8 no catálogo"

echo
echo "Pronto. Instale com:"
echo "  sudo install -Dm644 $OUT/cpd_component_signed.bin /usr/lib/firmware/intel/ipu/ipu4p_fw.bin"
echo "  sudo ./audio/scripts/install-audio-dsp.sh $OUT/dsp_fw_release.bin"
echo "ou: sudo ./install-all.sh --camera-fw $OUT/cpd_component_signed.bin --dsp-fw $OUT/dsp_fw_release.bin"
