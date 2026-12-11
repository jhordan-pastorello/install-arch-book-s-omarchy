# Funções de boot compartilhadas. Use com: source "$ROOT/lib/boot.sh"
# Funciona no Omarchy (systemd-boot ou Limine, via omarchy-boot-*) e no Arch com GRUB.

is_omarchy() { command -v omarchy-boot-rebuild >/dev/null 2>&1; }

# Reconstrói o initramfs / a imagem de boot do kernel em uso.
rebuild_boot() {
  if is_omarchy; then
    omarchy-boot-rebuild
  elif compgen -G "/etc/mkinitcpio.d/*.preset" >/dev/null; then
    mkinitcpio -P
  else
    echo "AVISO: não sei reconstruir o initramfs neste sistema; faça isso à mão." >&2
    return 1
  fi
}

# Define um grupo de parâmetros do kernel. Uso: set_cmdline NOME "param1 param2 ..."
# No Omarchy cada grupo é um arquivo separado; no GRUB os parâmetros entram em
# GRUB_CMDLINE_LINUX_DEFAULT (substituindo valores antigos das mesmas chaves).
set_cmdline() {
  local name=$1 params=$2
  if is_omarchy; then
    # shellcheck disable=SC2086
    omarchy-boot-cmdline set "$name" $params
  elif [[ -f /etc/default/grub ]]; then
    [[ -e /etc/default/grub.bak-book-s ]] || cp -a /etc/default/grub /etc/default/grub.bak-book-s
    python3 - "$params" <<'PY'
import re, sys
caminho = "/etc/default/grub"
desejadas = sys.argv[1].split()
conteudo = open(caminho, encoding="utf-8").read()
m = re.search(r'^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"', conteudo, re.M)
if m:
    atual = m.group(1).split()
    for op in desejadas:
        chave = op.split("=")[0]
        atual = [i for i in atual if not (i == chave or i.startswith(chave + "="))]
        atual.append(op)
    conteudo = conteudo[:m.start()] + 'GRUB_CMDLINE_LINUX_DEFAULT="%s"' % " ".join(atual) + conteudo[m.end():]
else:
    conteudo += '\nGRUB_CMDLINE_LINUX_DEFAULT="%s"\n' % " ".join(desejadas)
open(caminho, "w", encoding="utf-8").write(conteudo)
PY
    grub-mkconfig -o /boot/grub/grub.cfg >/dev/null
  else
    echo "AVISO: bootloader não reconhecido; adicione à linha do kernel: $params" >&2
    return 1
  fi
}

# Remove um grupo de parâmetros. No GRUB, remove as chaves listadas.
unset_cmdline() {
  local name=$1 params=${2:-}
  if is_omarchy; then
    omarchy-boot-cmdline unset "$name"
  elif [[ -f /etc/default/grub && -n $params ]]; then
    python3 - "$params" <<'PY'
import re, sys
caminho = "/etc/default/grub"
chaves = {p.split("=")[0] for p in sys.argv[1].split()}
conteudo = open(caminho, encoding="utf-8").read()
m = re.search(r'^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"', conteudo, re.M)
if m:
    atual = [i for i in m.group(1).split() if i.split("=")[0] not in chaves]
    conteudo = conteudo[:m.start()] + 'GRUB_CMDLINE_LINUX_DEFAULT="%s"' % " ".join(atual) + conteudo[m.end():]
    open(caminho, "w", encoding="utf-8").write(conteudo)
PY
    grub-mkconfig -o /boot/grub/grub.cfg >/dev/null
  fi
}

# Instala os headers do kernel em uso se faltarem (linux-omarchy-headers, linux-headers...).
ensure_headers() {
  local kver pkgbase
  kver=$(uname -r)
  [[ -d /lib/modules/$kver/build ]] && return 0
  pkgbase=$(cat "/lib/modules/$kver/pkgbase" 2>/dev/null || echo linux)
  echo "==> Instalando ${pkgbase}-headers"
  pacman -S --needed --noconfirm "${pkgbase}-headers"
  [[ -d /lib/modules/$kver/build ]] || {
    echo "ERRO: headers de $kver não ficaram disponíveis (o pacote pode ser de outra versão; atualize e reinicie)." >&2
    return 1
  }
}
