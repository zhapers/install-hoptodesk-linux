# Install HopToDesk Linux — satu script, langsung jalan

Installer bash untuk Ubuntu/Debian/Linux Mint: download `.deb` resmi HopToDesk,
terapkan preset config sekaligus (tanpa setting manual satu per satu), aktifkan
service autostart, dan — opsional — mode paksa headless via GRUB supaya bisa
remote tanpa monitor.

## Cara pakai (terminal)

```bash
curl -fsSL https://raw.githubusercontent.com/zhapers/install-hoptodesk-linux/main/install-hoptodesk-linux.sh -o ~/install-hoptodesk-linux.sh
bash ~/install-hoptodesk-linux.sh
```

Lalu ikuti prompt-nya: password sudo Ubuntu, lalu password permanen HopToDesk
(min. 6 karakter, tidak pernah ditulis di file).

## Uninstall (kembalikan seperti semula)

```bash
curl -fsSL https://raw.githubusercontent.com/zhapers/install-hoptodesk-linux/main/uninstall-hoptodesk-linux.sh -o ~/uninstall-hoptodesk-linux.sh
bash ~/uninstall-hoptodesk-linux.sh
```

Uninstaller membalik semuanya: service dimatikan, paket di-purge, config
root+user dibersihkan, parameter mode paksa dicabut dari GRUB + `update-grub`.
Tambahkan `--dry-run` untuk melihat rencananya tanpa mengubah apa pun.

## Default preset (semua bisa di-ON/OFF-kan di bagian atas file script)

- Mode password **both** (permanen + one-time), unattended access ON
- Clipboard, file transfer, keyboard/mouse, audio, remote restart **ON**
- Remote Terminal **ON** (login administrator dipilih dari sisi pengontrol)
- Autostart service saat boot (systemd)
- LAN discovery + direct connection ON
- **Headless force mode ON**: `video=<konektor>:1920x1080@60e` di GRUB
  (konektor terdeteksi otomatis dari `/sys/class/drm`, prioritas HDMI-A-1)
- Remote printing, Wake-on-LAN, auto-record sesi: OFF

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
`Uninstall-HopToDesk.desktop`.
