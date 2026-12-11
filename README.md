# Install Arch Book S — Omarchy

Versão para **Omarchy** do [install-arch-book-s](https://github.com/jhordan-pastorello/install-arch-book-s):
setup completo do **Samsung Galaxy Book S** (Intel Lakefield, NP767XCM) no Omarchy, com kernel
`7.3.6-N-omarchy`. Também continua funcionando no Arch puro com GRUB.

O README original (Arch, kernel `7.3.6-arch1-1`) está em [README-ARCH.md](README-ARCH.md), com os
diagnósticos e os detalhes de cada parte.

## O que muda em relação ao original

| Parte | Original (Arch) | Esta versão |
| --- | --- | --- |
| Disco interno (eUFS) | dependia do DKMS `books-ufs`, que não está no repositório | **nova correção em `ufs/`**, sem DKMS (veja abaixo) |
| Kernel | só `7.3.6-arch1-1` | qualquer `7.3.6-*` (testado em `7.3.6-17-omarchy`) |
| Headers | instalar à mão | instalados sozinhos (`<pkgbase>-headers`) |
| Linha do kernel | edita o GRUB | `omarchy-boot-cmdline` no Omarchy; GRUB no Arch |
| initramfs | `mkinitcpio -p linux` | `omarchy-boot-rebuild` no Omarchy; `mkinitcpio -P` no Arch |
| Mesa | `makepkg --asroot` (o makepkg atual recusa root) | build como usuário `nobody`, dependências instaladas antes |
| Patch do Mesa no PKGBUILD | inserido dentro de `source=()`, desalinha os hashes das crates do Rust | acrescentado no fim do PKGBUILD |
| Hub de sensores (ISH) | não tratado | regra de udev ensina `8086:98fc` ao `intel_ish_ipc` (sem isso a tampa não funciona) |
| Bateria | não aparecia (sem ícone; o Omarchy achava que estava na tomada e ficava em "desempenho") | `ishtp_eclite` por DKMS aceita o EC-Lite `INT3538` do Lakefield |
| Câmera | módulos prontos só para `arch1-1` | compila para o kernel em uso |
| Firmwares do Windows | copiar de uma instalação do Windows | `tools/fetch-windows-firmware.sh` baixa do Microsoft Update Catalog |
| `install-all.sh` | tampa + vídeo | UFS + tampa + áudio + digital + câmera + vídeo + manutenção automática |
| Atualizações | rodar os scripts de novo à mão | ganchos do pacman e checagem no boot refazem i915, Mesa e câmera sozinhos |

## Disco interno: por que o Omarchy quebrava

Sem correção, o Omarchy instala, mas depois o sistema perde arquivos: `sudo` diz
`unable to open /var/db: Input/output error` e `not in the sudoers file`, comandos somem, o
`pacman -Q` fica vazio e a senha do login passa a ser recusada. O `dmesg` mostra
`I/O error, dev sda`, `NOP OUT failed -12` e `link recovery failed`.

No kernel 7.3.6 o controlador UFS do Lakefield (`8086:98fa`) tem dois problemas:

1. a equalização TX nova do `ufshcd_core` (`retrieve_txeq_setting` / `store_txeq_setting`) derruba o
   link do eUFS (`dme-peer-get: attr-id 0x15aa failed`);
2. o eUFS não volta do runtime suspend (`ufshcd_wl_runtime_resume` → reset falha).

O `ufs/install-ufs.sh` desliga a TX-EQ e o MCQ, mantém o UFS sempre ativo (`rpm_lvl=0`,
`spm_lvl=0`, `power/control=on`), leva tudo para o initramfs e repete os parâmetros na linha do
kernel. Resultado medido: link em `HS_GEAR4`, ~950 MB/s de leitura, zero erros de I/O.
Custo: o UFS não economiza energia (um pouco mais de consumo, inclusive suspenso).

### Se o Omarchy já está instalado e quebrado

1. Dê boot pelo pendrive do Omarchy e aperte **Espaço** (modo de teste).
2. Destrave e monte o sistema instalado, copie a correção e reconstrua o boot:

```bash
# recarrega o driver do UFS já corrigido (o disco interno não pode estar montado)
sudo modprobe -r ufshcd_pci ufshcd_core
sudo modprobe ufshcd_core retrieve_txeq_setting=N store_txeq_setting=N use_mcq_mode=N
sudo modprobe ufshcd_pci
sleep 2
echo on | sudo tee /sys/bus/pci/devices/0000:00:12.5/power/control
echo 0  | sudo tee /sys/bus/pci/devices/0000:00:12.5/rpm_lvl
for d in /sys/bus/scsi/devices/*/power/control; do echo on | sudo tee $d; done

sudo cryptsetup open /dev/sda2 bookroot
sudo mount -o subvol=@ /dev/mapper/bookroot /mnt
sudo mount /dev/sda1 /mnt/boot
sudo mount -o subvol=@omarchy-boot /dev/mapper/bookroot /mnt/var/lib/omarchy/boot
for m in proc sys dev run; do sudo mount --rbind /$m /mnt/$m; done
sudo cp -r install-arch-book-s-omarchy /mnt/root/
sudo chroot /mnt /root/install-arch-book-s-omarchy/ufs/install-ufs.sh
```

Depois reinicie sem o pendrive.

## Instalação

```bash
curl -fsSL https://github.com/jhordan-pastorello/install-arch-book-s-omarchy/archive/refs/heads/main.tar.gz | tar xz
cd install-arch-book-s-omarchy-main

# firmwares da câmera e do microfone (baixados da Microsoft, não ficam no repositório)
./tools/fetch-windows-firmware.sh

sudo ./install-all.sh --yes \
  --camera-fw windows-firmware/cpd_component_signed.bin \
  --dsp-fw windows-firmware/dsp_fw_release.bin
systemctl reboot
```

Partes separadas, na ordem recomendada:

```bash
sudo ./ufs/install-ufs.sh                                   # 1. disco interno (obrigatório no 7.3+)
sudo ./install.sh                                           # 2. tampa / suspensão
sudo ./battery/install-battery.sh                           # 2b. bateria (ícone e perfis de energia)
sudo ./audio/scripts/install-audio-dsp.sh windows-firmware/dsp_fw_release.bin   # 3. áudio + microfone
#   (ou sem microfone: sudo ./audio/scripts/install-audio.sh)
sudo ./fingerprint/scripts/install-fingerprint.sh --sudo    # 4. digital; depois: fprintd-enroll
sudo install -Dm644 windows-firmware/cpd_component_signed.bin /usr/lib/firmware/intel/ipu/ipu4p_fw.bin
sudo ./camera/scripts/install-camera.sh                     # 5. câmera
sudo ./video/scripts/install-video.sh                       # 6. vídeo nativo (o Mesa demora horas)
sudo ./auto/install-auto.sh                                 # 7. manutenção automática depois de atualizações
```

## Status no Omarchy (7.3.6-17-omarchy), testado depois do reboot

| Parte | Status | Como foi verificado |
| --- | --- | --- |
| Disco interno (eUFS) | ✅ | 0 `I/O error` no `dmesg`, `HS_GEAR4`, `sudo`/`pacman` normais |
| Vídeo nativo (i915) | ✅ | `fb0 = i915drmfb`, `card1-DSI-1 = connected`, i915 com patches carregado (srcversion confere) |
| Brilho | ✅ | `intel_backlight` 6400/6400 |
| GPU (Mesa) | ✅ | Hyprland: `Renderer: Mesa Intel(R) UHD Graphics (LKF GT2)` |
| Tampa / suspensão | ✅ serviço ativo | ISH carregado, `galaxybook-lidd`: sensor `HID-SENSOR-2000e1` ativo, `_DSM` responde |
| Bateria | ✅ | `BAT1` (SAMSUNG, 34,6 Wh, saúde 87%) no UPower; ícone e painel de energia do Omarchy |
| Perfis de energia | ✅ | `power-profiles-daemon` (intel_pstate): o Omarchy troca sozinho entre tomada e bateria |
| Alto-falantes / fone / microfone (DSP) | ✅ | placas `avs_dmic` + `avs_hdaudio`; PipeWire mostra saída e entradas; `book-s-audio-init` ok |
| Câmera | ✅ | sobe sozinha no boot; `cam -l` lista "Internal front camera"; captura a 24 fps |
| Digital | ✅ instalado | libfprint com `canvasbio_spi`, `fprintd` acha o CB2100; cadastre com `fprintd-enroll` |
| Display externo DP/HDMI | ⚠️ não testado | `card1-DP-1 = disconnected` (nada conectado) |

## Bateria e perfis de energia

Sem correção a bateria não aparece: só existe o carregador (`ADP1`). No ACPI a bateria
(`\_SB.BAT1`) depende do `ECLT`, o "EC-Lite" que roda no hub de sensores; o driver `ishtp_eclite`
do kernel só procura o EC-Lite pelo ID `INTC1035`, e no Lakefield ele é `INT3538`. O
`battery/install-battery.sh` instala por DKMS uma cópia do driver que aceita os dois.

Efeito colateral importante: sem bateria o Omarchy acha que o notebook está na tomada e usa o
perfil **desempenho** o tempo todo. Num notebook sem ventoinha isso esquenta muito.

Com a bateria detectada, o painel de energia da barra do Omarchy mostra a carga e troca o perfil
(economia / equilibrado / desempenho). O Omarchy lembra um perfil para a tomada e outro para a
bateria. Pelo terminal:

```bash
omarchy-powerprofiles-set battery power-saver   # perfil usado na bateria
omarchy-powerprofiles-set ac balanced           # perfil usado na tomada
powerprofilesctl get                            # perfil atual
```

O `intel_idle.max_cstate=1` da etapa de vídeo segura o processador nos estados de descanso rasos
(o próprio pendrive do Omarchy faz o mesmo no Lakefield com `intel_idle.states_off`); por isso o
perfil **economia** faz mais diferença aqui que em outros notebooks.

## Hub de sensores (ISH): outra correção nova

O `intel_ish_ipc` do kernel não conhece o ISH do Lakefield (`8086:98fc`). Sem ele o sensor
"Lid Closed Detection" não aparece e o `galaxybook-lidd` fica em laço com
`sensor de tampa não encontrado`. O `install.sh` agora instala
`/etc/udev/rules.d/60-galaxybook-ish.rules`, que ensina o ID ao driver em todo boot (o mesmo
truque que o áudio usa com o `snd_hda_intel`).

## Atualizações: tudo automático

O `install-all.sh` instala no final o `auto/install-auto.sh` (dá para rodar sozinho também). Depois
disso, um `omarchy-update` / `pacman -Syu` não quebra nada:

| O que atualizou | O que acontece sozinho |
| --- | --- |
| Kernel (`linux-omarchy`) | gancho do pacman recompila o i915 com os patches para o kernel **novo** e refaz a imagem de boot; a câmera se recompila no primeiro boot nele; o `acpi_call` e o `ishtp_eclite` (bateria) vêm pelo DKMS |
| `mesa` | gancho do pacman recompila o Mesa com o ID `0x9840` em segundo plano (algumas horas; até lá sem aceleração) |
| `libfprint` | gancho próprio recompila com o driver CB2100 |
| Qualquer coisa | 3 min depois de cada boot, uma checagem confere i915 e Mesa e conserta o que faltar |

Os avisos aparecem como notificação na tela ("Vídeo atualizado, reinicie quando puder", ou o erro).
Log: `/var/log/book-s-auto.log`. Se uma versão nova do kernel ou do Mesa não aceitar os patches, o
pacote oficial continua instalado (tela no modo básico ou GPU sem aceleração) e a notificação avisa.

```bash
sudo touch /etc/book-s-auto.disable     # pausa a manutenção automática
sudo ./auto/uninstall-auto.sh           # remove
```

A correção do UFS e a do ISH não dependem da versão. Nunca reinicie por sysrq neste aparelho; use
`systemctl reboot`.

## Desinstalação

```bash
sudo ./uninstall-all.sh      # vídeo + tampa (mantém a correção do UFS)
sudo ./ufs/uninstall-ufs.sh  # só se o kernel não precisar mais: sem ela o disco volta a falhar
```

## Licença

MIT — veja [LICENSE](LICENSE). Os patches de kernel/Mesa mantêm as licenças upstream (GPL-2.0-only).
Os firmwares do Windows não são redistribuídos: o script baixa direto da Microsoft.
