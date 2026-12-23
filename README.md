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

## Alur klik-install (disarankan)

Taruh `install-hoptodesk-linux.sh` dan `Install-HopToDesk.desktop` di Desktop
Ubuntu tujuan, klik kanan file `.desktop` → **Allow Launching** (sekali saja),
lalu double-click. Sesudahnya tidak ada lagi tanya-jawab selain password:

1. Password sudo Ubuntu (prompt terminal biasa)
2. Password permanen HopToDesk — **cukup sekali ketik**
   (`PASSWORD_CONFIRM="OFF"`; set `"ON"` untuk mode ketik-dua-kali)
3. Semua berjalan otomatis; apt dipaksa non-interaktif (`force-confold`)
4. Di akhir: **reboot otomatis dengan hitung mundur 10 detik**
   (`AUTO_REBOOT="ON"`, tekan Ctrl+C untuk membatalkan)

## Uninstall (kembalikan seperti semula)

```bash
curl -fsSL https://raw.githubusercontent.com/zhapers/install-hoptodesk-linux/main/uninstall-hoptodesk-linux.sh -o ~/uninstall-hoptodesk-linux.sh
bash ~/uninstall-hoptodesk-linux.sh
```

Uninstaller membalik semuanya: service dimatikan, paket di-purge, config
root+user dibersihkan, parameter mode paksa dicabut dari GRUB + `update-grub`,
unit Wake-on-LAN dicabut, dan autologin dikembalikan dari backupnya.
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
- Remote printing, Wake-on-LAN (fitur HopToDesk), auto-record sesi: OFF
- Wake-on-LAN di NIC: **ON** (unit systemd `enable-wakeonlan.service`)
- Autologin user utama: **OFF** (opt-in; lihat bawah)
- Password HopToDesk cukup sekali ketik; reboot akhir otomatis hitung mundur
  (`PASSWORD_CONFIRM="OFF"`, `AUTO_REBOOT="ON"` — keduanya bisa diubah)

Urutan sumber paket `.deb` di script: `LOCAL_DEB` → payload tertanam →
file `hoptodesk.deb` di folder yang sama → download dari
`dl.hoptodesk.com` (semua otomatis, checksum payload diverifikasi).

## Auto-boot saat adaptor/listrik terhubung

Boot otomatis ketika listrik kembali itu **setting BIOS** (`After Power Loss`),
bukan sesuatu yang bisa dinyalakan dari OS — di ThinkCentre M710q tidak ada
API OS yang andal untuk itu. Yang script lakukan:

1. **Mendeteksi + melaporkan**: mencetak variabel UEFI terkait bila ada dan
   langkah BIOS persisnya (restart → F1 saat logo Lenovo → **Power → After
   Power Loss → Power On** → F10).
2. **Wake-on-LAN di sisi NIC**: mengaktifkan `wol g` permanen via systemd
   unit, supaya mesin bisa dinyalakan dari perangkat lain di LAN yang sama
   (tetap butuh WoL seri-S5 aktif di BIOS).
3. **Autologin opsional** (`AUTOLOGIN="ON"`): sesi desktop langsung jalan saat
   boot tanpa login manual — cocok untuk mesin headless khusus, dengan risiko
   siapa pun yang memegang fisik langsung masuk desktop. Backup config login
   manager disimpan sebagai `custom.conf.bak` dan dikembalikan oleh uninstaller.

Setelah BIOS diset sekali (`Power On` setelah power loss), mencolokkan
adaptor/listrik = mesin menyala otomatis, dan dengan autostart service +
autologin, HopToDesk langsung siap dijangkau dari mana pun.

Deteksi perangkatnya otomatis: script membaca vendor/model/versi BIOS dari
DMI (`/sys/devices/virtual/dmi/id`) dan mengenali keluarga perangkatnya
(Lenovo ThinkCentre/ThinkStation, Dell OptiPlex, HP EliteDesk/ProDesk, Intel
NUC, ASUS PN) untuk mencetak langkah BIOS yang persis per merek — termasuk
fallback pencarian menu Power/APM untuk model yang tidak dikenali. Script
sengaja tidak mengubah setting BIOS dari OS karena tidak ada API andal pada
model-model ini; misinya pada bagian ini adalah mendeteksi dengan benar dan
menginstruksikan dengan tepat, bukan pura-pura berhasil.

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
