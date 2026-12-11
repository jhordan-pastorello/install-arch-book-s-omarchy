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
| Câmera | módulos prontos só para `arch1-1` | compila para o kernel em uso |
| Firmwares do Windows | copiar de uma instalação do Windows | `tools/fetch-windows-firmware.sh` baixa do Microsoft Update Catalog |
| `install-all.sh` | tampa + vídeo | UFS + tampa + áudio + digital + câmera + vídeo |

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
sudo ./audio/scripts/install-audio-dsp.sh windows-firmware/dsp_fw_release.bin   # 3. áudio + microfone
#   (ou sem microfone: sudo ./audio/scripts/install-audio.sh)
sudo ./fingerprint/scripts/install-fingerprint.sh --sudo    # 4. digital; depois: fprintd-enroll
sudo install -Dm644 windows-firmware/cpd_component_signed.bin /usr/lib/firmware/intel/ipu/ipu4p_fw.bin
sudo ./camera/scripts/install-camera.sh                     # 5. câmera
sudo ./video/scripts/install-video.sh                       # 6. vídeo nativo (o Mesa demora horas)
```

## Status no Omarchy (7.3.6-17-omarchy), testado depois do reboot

| Parte | Status | Como foi verificado |
| --- | --- | --- |
| Disco interno (eUFS) | ✅ | 0 `I/O error` no `dmesg`, `HS_GEAR4`, `sudo`/`pacman` normais |
| Vídeo nativo (i915) | ✅ | `fb0 = i915drmfb`, `card1-DSI-1 = connected`, i915 com patches carregado (srcversion confere) |
| Brilho | ✅ | `intel_backlight` 6400/6400 |
| GPU (Mesa) | ✅ | Hyprland: `Renderer: Mesa Intel(R) UHD Graphics (LKF GT2)` |
| Tampa / suspensão | ✅ serviço ativo | ISH carregado, `galaxybook-lidd`: sensor `HID-SENSOR-2000e1` ativo, `_DSM` responde |
| Alto-falantes / fone / microfone (DSP) | ✅ | placas `avs_dmic` + `avs_hdaudio`; PipeWire mostra saída e entradas; `book-s-audio-init` ok |
| Câmera | ✅ | sobe sozinha no boot; `cam -l` lista "Internal front camera"; captura a 24 fps |
| Digital | ✅ instalado | libfprint com `canvasbio_spi`, `fprintd` acha o CB2100; cadastre com `fprintd-enroll` |
| Display externo DP/HDMI | ⚠️ não testado | `card1-DP-1 = disconnected` (nada conectado) |

## Hub de sensores (ISH): outra correção nova

O `intel_ish_ipc` do kernel não conhece o ISH do Lakefield (`8086:98fc`). Sem ele o sensor
"Lid Closed Detection" não aparece e o `galaxybook-lidd` fica em laço com
`sensor de tampa não encontrado`. O `install.sh` agora instala
`/etc/udev/rules.d/60-galaxybook-ish.rules`, que ensina o ID ao driver em todo boot (o mesmo
truque que o áudio usa com o `snd_hda_intel`).

## Atenção ao atualizar

- **Kernel:** uma atualização do `linux-omarchy` troca o `i915.ko` e os headers. Depois dela, rode de
  novo `sudo ./video/scripts/install-video.sh` e `sudo ./camera/scripts/install-camera.sh --build`.
  O `acpi_call` se recompila sozinho pelo DKMS. A correção do UFS não depende da versão.
- **Mesa:** uma atualização do `mesa` volta para a versão sem o ID `0x9840`. Rode de novo
  `sudo ./video/scripts/build-install-mesa.sh` (ou segure o pacote com `IgnorePkg = mesa` no pacman.conf).
- **Digital:** o gancho do pacman recompila o libfprint sozinho.
- Nunca reinicie por sysrq neste aparelho; use `systemctl reboot`.

## Desinstalação

```bash
sudo ./uninstall-all.sh      # vídeo + tampa (mantém a correção do UFS)
sudo ./ufs/uninstall-ufs.sh  # só se o kernel não precisar mais: sem ela o disco volta a falhar
```

## Licença

MIT — veja [LICENSE](LICENSE). Os patches de kernel/Mesa mantêm as licenças upstream (GPL-2.0-only).
Os firmwares do Windows não são redistribuídos: o script baixa direto da Microsoft.
