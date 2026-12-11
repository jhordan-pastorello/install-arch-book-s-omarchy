#!/usr/bin/env bash
# Instalação completa do Galaxy Book S no Omarchy (ou Arch):
#   UFS -> tampa/suspensão -> áudio -> digital -> câmera -> vídeo nativo (i915 + Mesa) -> manutenção automática
# Uso: sudo ./install-all.sh [--yes] [--lid-only] [--skip-video] [--skip-camera] [--skip-fingerprint]
#                            [--camera-fw ARQ] [--dsp-fw ARQ] [--kernel-src CAMINHO] [--workdir CAMINHO]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LID_ONLY=0 YES=0 SKIP_VIDEO=0 SKIP_CAMERA=0 SKIP_FP=0
CAMERA_FW="" DSP_FW=""
EXTRA_ARGS=()

log() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERRO: %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'USO'
Uso: sudo ./install-all.sh [opções]

  --yes                 Não pergunta nada (use só se você tem backup)
  --lid-only            Instala só a correção do UFS e a tampa/suspensão
  --skip-video          Pula o vídeo nativo (i915 + Mesa; o build do Mesa é demorado)
  --skip-camera         Pula a câmera
  --skip-fingerprint    Pula o leitor de digital
  --camera-fw ARQ       cpd_component_signed.bin do driver de câmera do Windows
  --dsp-fw ARQ          dsp_fw_release.bin do Intel SST do Windows (liga o microfone embutido)
  --kernel-src CAMINHO  Usa uma árvore local do kernel 7.3.6
  --workdir CAMINHO     Diretório de trabalho do build de vídeo
  --help                Mostra esta ajuda

Os firmwares podem ser baixados do Microsoft Update Catalog com: ./tools/fetch-windows-firmware.sh
USO
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes) YES=1; shift ;;
    --lid-only) LID_ONLY=1; shift ;;
    --skip-video) SKIP_VIDEO=1; shift ;;
    --skip-camera) SKIP_CAMERA=1; shift ;;
    --skip-fingerprint) SKIP_FP=1; shift ;;
    --camera-fw) CAMERA_FW="${2:?}"; shift 2 ;;
    --dsp-fw) DSP_FW="${2:?}"; shift 2 ;;
    --kernel-src|--workdir)
      [[ -n "${2:-}" ]] || die "$1 precisa de um valor"
      EXTRA_ARGS+=("$1" "$2"); shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) die "Opção desconhecida: $1" ;;
  esac
done

[[ $EUID -eq 0 ]] || die "Rode como root: sudo $0"
Y=(); [[ $YES -eq 1 ]] && Y=(--yes)

log "Etapa 1: correção do eUFS interno"
"$ROOT_DIR/ufs/install-ufs.sh"

log "Etapa 2: tampa e suspensão"
"$ROOT_DIR/install.sh"

log "Etapa 2b: bateria (EC-Lite do ISH)"
"$ROOT_DIR/battery/install-battery.sh"

if [[ $LID_ONLY -eq 1 ]]; then
  log "Somente UFS e tampa foram instalados"
  exit 0
fi

log "Etapa 3: áudio"
if [[ -n $DSP_FW ]]; then
  pacman -S --needed --noconfirm alsa-tools alsa-utils
  "$ROOT_DIR/audio/scripts/install-audio-dsp.sh" "$DSP_FW" "${Y[@]}"
else
  "$ROOT_DIR/audio/scripts/install-audio.sh" "${Y[@]}"
fi

if [[ $SKIP_FP -eq 0 ]]; then
  log "Etapa 4: leitor de digital"
  "$ROOT_DIR/fingerprint/scripts/install-fingerprint.sh" "${Y[@]}" --sudo
fi

if [[ $SKIP_CAMERA -eq 0 ]]; then
  log "Etapa 5: câmera"
  FW=/usr/lib/firmware/intel/ipu/ipu4p_fw.bin
  [[ -n $CAMERA_FW ]] && install -Dm644 "$CAMERA_FW" "$FW"
  if [[ -f $FW ]]; then
    "$ROOT_DIR/camera/scripts/install-camera.sh" "${Y[@]}"
  else
    echo "AVISO: sem firmware da câmera em $FW; pulando (use --camera-fw ou tools/fetch-windows-firmware.sh)."
  fi
fi

if [[ $SKIP_VIDEO -eq 0 ]]; then
  log "Etapa 6: vídeo e display nativo"
  "$ROOT_DIR/video/scripts/install-video.sh" "${Y[@]}" "${EXTRA_ARGS[@]}"
fi

log "Etapa 7: manutenção automática depois de atualizações"
"$ROOT_DIR/auto/install-auto.sh"

log "Instalação completa finalizada"
echo "Reinicie com: systemctl reboot"
echo "Verifique com: sudo ./video/scripts/verify.sh"
