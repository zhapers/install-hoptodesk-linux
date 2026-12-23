# Install HopToDesk Linux — satu file, bisa offline

Satu file installer bash untuk Ubuntu/Debian/Linux Mint. Paket `.deb` HopToDesk
**tertanam di dalam file script ini** (base64, terverifikasi SHA-256 saat
diekstrak), jadi tidak perlu download apa pun lagi untuk paket aplikasinya —
cukup salin satu file ini ke mesin tujuan (USB, shared folder, `curl`, dll)
lalu jalankan.

## Cara pakai (terminal)

```bash
bash install-hoptodesk-linux.sh
```

atau unduh dulu dari sini lalu jalankan:

```bash
curl -fsSL https://raw.githubusercontent.com/zhapers/install-hoptodesk-linux/main/install-hoptodesk-linux.sh -o ~/install-hoptodesk-linux.sh
bash ~/install-hoptodesk-linux.sh
```

Lalu ikuti prompt-nya: password sudo Ubuntu, lalu password permanen HopToDesk
(min. 6 karakter, tidak pernah ditulis di file).

Syarat offline: dependensi apt (library GUI) harus sudah ada di sistem —
umumnya sudah terinstall di Ubuntu Desktop. Tanpa internet sama sekali tetap
bisa selama dependensinya terpenuhi.

Versi tertanam saat ini: **HopToDesk 1.46.99**
(`sha256 9be6db6d791b374462579d84f9254210e838765053199bc8d45675c66b8045bc`).

## Uninstall (kembalikan seperti semula)

```bash
curl -fsSL https://raw.githubusercontent.com/zhapers/install-hoptodesk-linux/main/uninstall-hoptodesk-linux.sh -o ~/uninstall-hoptodesk-linux.sh
bash ~/uninstall-hoptodesk-linux.sh
```

Uninstaller membalik semuanya: service dimatikan, paket di-purge, config
root+user dibersihkan, parameter mode paksa dicabut dari GRUB + `update-grub`.
Tambahkan `--dry-run` untuk melihat rencananya tanpa mengubah apa pun.
Uninstaller tidak butuh internet untuk bekerja.

## Default preset (semua bisa di-ON/OFF-kan di bagian atas file script)

- Mode password **both** (permanen + one-time), unattended access ON
- Clipboard, file transfer, keyboard/mouse, audio, remote restart **ON**
- Remote Terminal **ON** (login administrator dipilih dari sisi pengontrol)
- Autostart service saat boot (systemd)
- LAN discovery + direct connection ON
- **Headless force mode ON**: `video=<konektor>:1920x1080@60e` di GRUB
  (konektor terdeteksi otomatis dari `/sys/class/drm`, prioritas HDMI-A-1)
- Remote printing, Wake-on-LAN, auto-record sesi: OFF

Urutan sumber paket `.deb` di script: `LOCAL_DEB` → payload tertanam →
file `hoptodesk.deb` di folder yang sama → download dari
`dl.hoptodesk.com` (semua otomatis, checksum payload diverifikasi).

## Catatan headless (hasil uji ThinkCentre M710q, Intel HD 630, kernel 7.0)

Di kombinasi kernel/GPU itu parameter `video=` diabaikan driver: konektor tetap
terbaca *connected* secara virtual, tapi resolusi jatuh ke fallback 1024x768.
Remote tanpa monitor tetap bisa penuh — cukup untuk administrasi. Untuk
1920x1080 beneran tanpa monitor, pasang HDMI dummy plug (EDID emulator) di port
kosong; tidak perlu mengubah apa pun lagi.

## Launcher klik-2x (opsional)

Taruh `install-hoptodesk-linux.sh` dan `Install-HopToDesk.desktop` di Desktop
Ubuntu tujuan, klik kanan file `.desktop` → **Allow Launching** (sekali saja),
setelah itu double-click untuk menjalankan. Hal yang sama berlaku untuk
`Uninstall-HopToDesk.desktop`. Launcher hanya menjalankan file script yang
berdampingan dengannya di Desktop, jadi payload offline ikut terbawa.
