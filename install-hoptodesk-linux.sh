#!/usr/bin/env bash
# ============================================================================
# install-hoptodesk-linux.sh  (v3)
# Install HopToDesk di Ubuntu/Debian/Linux Mint (.deb resmi) + terapkan
# preset setting SEKALIGUS, tanpa setting manual satu per satu.
#
# Cara pakai (di terminal Linux tujuan, BUKAN dari dalam sesi HopToDesk):
#   chmod +x install-hoptodesk-linux.sh
#   sudo ./install-hoptodesk-linux.sh
#
# Password permanen akan diminta script ini saat jalan (tidak ditulis di
# file ini). Alternatif non-interaktif:
#   HOPTODESK_PASSWORD='passwordku' sudo -E ./install-hoptodesk-linux.sh
# (Di sebagian sudo, -E diabaikan; kalau begitu script akan meminta password
# secara interaktif — tinggal ketik saja saat diminta.)
#
# File ini STANDALONE: cukup kirim file ini saja. Config dibuat script di
# /tmp saat jalan dan .deb diunduh sendiri dari dl.hoptodesk.com.
#
# Peringatan: menjalankan CLI `--password` akan me-restart service HopToDesk,
# jadi jalankan script ini dari terminal/SSH biasa, jangan dari dalam sesi
# remote HopToDesk (sesi remote-nya akan putus).
#
# Semua opsi di bawah tinggal diubah ON/OFF lalu script dijalankan ulang.
# ============================================================================

set -uo pipefail

# --------------------------------------------------------------------------
# DAFTAR ON/OFF — ubah di sini, lalu jalankan script ini 1x
# --------------------------------------------------------------------------
DOWNLOAD_DEB="ON"               # download .deb resmi dari dl.hoptodesk.com (OFF = pakai yang sudah ada)
LOCAL_DEB=""                    # isi path file .deb lokal kalau mau pakai file sendiri, contoh: "/home/user/Downloads/hoptodesk.deb"
DEB_SHA256=""                   # opsional: isi sha256 file .deb untuk verifikasi (kosongkan = tidak dicek)

SET_PERMANENT_PASSWORD="ON"     # minta + set password permanen via CLI resmi `hoptodesk --password`
USE_BOTH_PASSWORDS="ON"         # mode BOTH: password permanen + password one-time sama-sama berlaku
USE_PERMANENT_PASSWORD="OFF"    # mode permanent-only (wajib untuk Silent Connections; kalau ON, matikan USE_BOTH_PASSWORDS)
UNATTENDED_ACCESS="ON"          # bisa connect kapan saja tanpa ada orang di depan PC (pakai password permanen)
SILENT_CONNECTIONS="ON"         # tidak ada popup konfirmasi di PC tujuan — HANYA aktif di mode permanent-only,
                                # di mode both/temporary otomatis dimatikan script ini (+ warning)
START_ON_BOOT="ON"              # service HopToDesk jalan otomatis saat PC boot
APPLY_TO_USER_CONFIG="ON"       # preset juga diterapkan ke config user yang menjalankan sudo

ENABLE_KEYBOARD="ON"            # izin kontrol keyboard/mouse dari remote
ENABLE_CLIPBOARD="ON"           # izin clipboard (copy-paste)
ENABLE_FILE_TRANSFER="ON"       # izin transfer file
ENABLE_AUDIO="ON"               # izin streaming audio dari PC tujuan
ENABLE_REMOTE_RESTART="ON"      # izin restart PC tujuan dari sesi remote
ENABLE_TERMINAL="ON"            # Remote Terminal (shell tanpa GUI). Login administrator untuk terminal
                                # dipilih dari aplikasi pengontrol saat membuka terminal, bukan toggle di host.
UNATTENDED_WAYLAND_ACCESS="ON"  # Unattended Wayland Access (enable-drm-capture) — untuk Wayland di login/lock screen

# Opsi tambahan (default OFF kecuali ditandai ON):
ENABLE_REMOTE_PRINTING="OFF"    # Remote Printing (printer virtual HopToDesk, butuh CUPS)
ENABLE_WAKE_ON_LAN="OFF"        # Wake on LAN (butuh Ethernet + WoL aktif di BIOS)
ENABLE_LAN_DISCOVERY="ON"       # muncul otomatis di tab Discovered perangkat HopToDesk satu jaringan
ALLOW_DIRECT_CONNECTIONS="ON"   # koneksi langsung peer-to-peer kalau jaringan memungkinkan
AUTO_RECORD_INCOMING="OFF"      # rekam otomatis semua sesi masuk

# Headless (remote tanpa monitor) — terbukti bekerja di ThinkCentre M710q (Intel iGPU):
HEADLESS_FORCE_MODE="ON"        # paksa satu output HDMI/DP selalu aktif via GRUB (video=...) agar bisa remote tanpa monitor
FORCE_CONNECTOR=""              # kosong = deteksi otomatis (prioritas HDMI-A-1, lalu DP-1..3); isi manual contoh: "HDMI-A-1"
FORCE_RESOLUTION="1920x1080@60" # resolusi+refresh mode paksa
REBOOT_AFTER_INSTALL="ON"       # tawarkan reboot di akhir script (mode paksa GRUB baru aktif setelah reboot)
# --------------------------------------------------------------------------

DEB_URL="https://dl.hoptodesk.com/hoptodesk.deb"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
HT_BIN="$(command -v hoptodesk 2>/dev/null || echo /usr/bin/hoptodesk)"
PASSWORD_FAILED=0

info() { printf '[info] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
ok()   { printf '[ OK ] %s\n' "$*"; }
die()  { printf '[ERR ] %s\n' "$*" >&2; exit 1; }

is_on()  { [ "$1" = "ON" ]; }
bool_json() { if is_on "$1"; then echo true; else echo false; fi; }

# verification-method mengikuti toggle password di atas. Prioritas: both > permanent > temporary.
if is_on "$USE_BOTH_PASSWORDS"; then
    VERIFICATION_METHOD="use-both-passwords"
elif is_on "$USE_PERMANENT_PASSWORD"; then
    VERIFICATION_METHOD="use-permanent-password"
else
    VERIFICATION_METHOD="use-temporary-password"
fi

# Silent Connections (tanpa popup) di GUI HopToDesk hanya bisa aktif bersama
# mode permanent-only; kombinasi lain mematikannya otomatis.
SILENT_EFFECTIVE="OFF"
if is_on "$SILENT_CONNECTIONS" && [ "$VERIFICATION_METHOD" = "use-permanent-password" ]; then
    SILENT_EFFECTIVE="ON"
fi
if [ "$SILENT_EFFECTIVE" = "ON" ]; then
    APPROVE_MODE="password"
else
    APPROVE_MODE=""
fi

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

ensure_root() {
    if [ "$(id -u)" -ne 0 ]; then
        command -v sudo >/dev/null 2>&1 || die "Script ini harus dijalankan sebagai root (sudo tidak ditemukan)."
        # -H penting: HOME harus jadi /root supaya config yang dibaca service (root) yang kena.
        exec sudo -H bash "$0" "$@"
    fi
}

check_distro() {
    # shellcheck disable=SC1091
    . /etc/os-release 2>/dev/null || die "Tidak bisa membaca /etc/os-release."
    case " ${ID:-} ${ID_LIKE:-} " in
        *" ubuntu "*|*" debian "*|*" linuxmint "*) : ;;
        *) die "Distro '${ID:-tidak diketahui}' bukan keluarga .deb. Script ini khusus Ubuntu/Debian/Linux Mint." ;;
    esac
    info "Distro terdeteksi: ${PRETTY_NAME:-$ID}"
}

install_deb() {
    local deb=""
    if [ -n "$LOCAL_DEB" ]; then
        [ -f "$LOCAL_DEB" ] || die "LOCAL_DEB tidak ditemukan: $LOCAL_DEB"
        deb="$LOCAL_DEB"
    elif [ -f "$SCRIPT_DIR/hoptodesk.deb" ]; then
        deb="$SCRIPT_DIR/hoptodesk.deb"
        info "Memakai file .deb di sebelah script: $deb"
    elif is_on "$DOWNLOAD_DEB"; then
        deb="$WORKDIR/hoptodesk.deb"
        info "Mengunduh HopToDesk (.deb) dari $DEB_URL ..."
        local dl_ok=0 dl_out=""
        if command -v curl >/dev/null 2>&1; then
            dl_out="$(curl -fL --retry 3 --retry-delay 2 --progress-bar -o "$deb" "$DEB_URL" 2>&1)" && dl_ok=1
        fi
        if [ "$dl_ok" -ne 1 ] && command -v wget >/dev/null 2>&1; then
            dl_out="$(wget --tries=3 --timeout=30 -O "$deb" "$DEB_URL" 2>&1)" && dl_ok=1
        fi
        if [ "$dl_ok" -ne 1 ]; then
            [ -n "$dl_out" ] && printf '%s\n' "$dl_out" | tail -n 5
            die "Download .deb gagal (cek internet mesin ini: getent hosts dl.hoptodesk.com). Alternatif offline: download manual $DEB_URL di komputer lain, taruh file hoptodesk.deb di folder yang sama dengan script ini, lalu jalankan ulang."
        fi
        ok "Download .deb selesai."
    elif command -v hoptodesk >/dev/null 2>&1; then
        info "DOWNLOAD_DEB=OFF dan HopToDesk sudah terinstall — langkah install dilewati."
        HT_BIN="$(command -v hoptodesk)"
        return 0
    else
        die "HopToDesk belum terinstall dan tidak ada file .deb. Aktifkan DOWNLOAD_DEB atau isi LOCAL_DEB."
    fi

    if [ -n "$DEB_SHA256" ]; then
        info "Memeriksa SHA-256..."
        echo "$DEB_SHA256  $deb" | sha256sum -c - >/dev/null 2>&1 || die "SHA-256 .deb tidak cocok!"
        ok "SHA-256 cocok."
    fi

    info "Menginstall .deb (postinst paket akan enable + start service hoptodesk)..."
    apt-get update -qq >/dev/null 2>&1 || true
    DEBIAN_FRONTEND=noninteractive apt-get install -y "$deb" \
        || die "apt install gagal. Coba manual: sudo apt install $deb"
    HT_BIN="$(command -v hoptodesk 2>/dev/null || echo /usr/bin/hoptodesk)"
    [ -x "$HT_BIN" ] || die "Binary hoptodesk tidak ditemukan setelah install."
    ok "HopToDesk terinstall: $HT_BIN"
}

prompt_password() {
    if [ -n "${HOPTODESK_PASSWORD:-}" ]; then
        PERMANENT_PASSWORD="$HOPTODESK_PASSWORD"
        info "Password permanen diambil dari env HOPTODESK_PASSWORD."
        return 0
    fi
    [ -t 0 ] || { warn "Stdin bukan terminal dan HOPTODESK_PASSWORD kosong — password permanen dilewati."; return 1; }
    local n=1 p1 p2
    while [ "$n" -le 3 ]; do
        read -s -p "Password permanen HopToDesk (min. 6 karakter): " p1 || true
        printf '\n'
        read -s -p "Ulangi passwordnya: " p2 || true
        printf '\n'
        if [ "${#p1}" -lt 6 ]; then
            warn "Terlalu pendek, minimal 6 karakter. Coba lagi."
        elif [ "$p1" != "$p2" ]; then
            warn "Password tidak sama. Coba lagi."
        else
            PERMANENT_PASSWORD="$p1"
            return 0
        fi
        n=$((n + 1))
    done
    warn "Gagal menginput password 3x — password permanen dilewati."
    return 1
}

set_permanent_password() {
    is_on "$SET_PERMANENT_PASSWORD" || { info "SET_PERMANENT_PASSWORD=OFF — password permanen tidak di-set ulang."; return 0; }
    prompt_password || { PASSWORD_FAILED=1; return 0; }
    info "Menerapkan password permanen via CLI resmi (HOME=/root supaya kena config service)..."
    local out rc
    out="$(HOME=/root "$HT_BIN" --password "$PERMANENT_PASSWORD" 2>&1)" && rc=0 || rc=$?
    unset PERMANENT_PASSWORD
    [ -n "$out" ] && printf '%s\n' "$out"
    if [ "$rc" -ne 0 ]; then
        PASSWORD_FAILED=1
        warn "CLI --password gagal (exit $rc). Nanti set manual di aplikasi: klik Set di baris Password."
    else
        ok "Password permanen diterapkan."
    fi
}

# JSON preset (objek settings polos) untuk --import-settings. Nilai boolean
# mengikuti contoh resmi settings file, string mengikuti nilai yang dipakai GUI.
build_settings_json() {
    printf '{\n'
    printf '  "unattended-access": %s,\n'                 "$(bool_json "$UNATTENDED_ACCESS")"
    printf '  "verification-method": "%s",\n'             "$VERIFICATION_METHOD"
    printf '  "approve-mode": "%s",\n'                    "$APPROVE_MODE"
    printf '  "allow-hide-cm": %s,\n'                     "$(bool_json "$SILENT_EFFECTIVE")"
    printf '  "enable-keyboard": %s,\n'                   "$(bool_json "$ENABLE_KEYBOARD")"
    printf '  "enable-clipboard": %s,\n'                  "$(bool_json "$ENABLE_CLIPBOARD")"
    printf '  "enable-file-transfer": %s,\n'              "$(bool_json "$ENABLE_FILE_TRANSFER")"
    printf '  "enable-audio": %s,\n'                      "$(bool_json "$ENABLE_AUDIO")"
    printf '  "enable-remote-restart": %s,\n'             "$(bool_json "$ENABLE_REMOTE_RESTART")"
    printf '  "enable-terminal": %s,\n'                   "$(bool_json "$ENABLE_TERMINAL")"
    printf '  "enable-drm-capture": %s,\n'                "$(bool_json "$UNATTENDED_WAYLAND_ACCESS")"
    printf '  "enable-remote-printing": %s,\n'            "$(bool_json "$ENABLE_REMOTE_PRINTING")"
    printf '  "enable-wol": %s,\n'                        "$(bool_json "$ENABLE_WAKE_ON_LAN")"
    printf '  "enable-lan-discovery": %s,\n'              "$(bool_json "$ENABLE_LAN_DISCOVERY")"
    printf '  "allow-direct-connections": %s,\n'          "$(bool_json "$ALLOW_DIRECT_CONNECTIONS")"
    printf '  "allow-auto-record-incoming": %s\n'         "$(bool_json "$AUTO_RECORD_INCOMING")"
    printf '}\n'
}

export_toggle_env() {
    export HTD_UNATTENDED_ACCESS="$UNATTENDED_ACCESS" HTD_SILENT_CONNECTIONS="$SILENT_EFFECTIVE"
    export HTD_VERIFICATION_METHOD="$VERIFICATION_METHOD" HTD_APPROVE_MODE="$APPROVE_MODE"
    export HTD_EXPECT_VM="$VERIFICATION_METHOD" HTD_EXPECT_AM="$APPROVE_MODE"
    export HTD_ENABLE_KEYBOARD="$ENABLE_KEYBOARD" HTD_ENABLE_CLIPBOARD="$ENABLE_CLIPBOARD"
    export HTD_ENABLE_FILE_TRANSFER="$ENABLE_FILE_TRANSFER" HTD_ENABLE_AUDIO="$ENABLE_AUDIO"
    export HTD_ENABLE_REMOTE_RESTART="$ENABLE_REMOTE_RESTART" HTD_UNATTENDED_WAYLAND="$UNATTENDED_WAYLAND_ACCESS"
    export HTD_ENABLE_TERMINAL="$ENABLE_TERMINAL" HTD_ENABLE_REMOTE_PRINTING="$ENABLE_REMOTE_PRINTING"
    export HTD_ENABLE_WOL="$ENABLE_WAKE_ON_LAN" HTD_ENABLE_LAN_DISCOVERY="$ENABLE_LAN_DISCOVERY"
    export HTD_ALLOW_DIRECT="$ALLOW_DIRECT_CONNECTIONS" HTD_AUTO_RECORD="$AUTO_RECORD_INCOMING"
}

apply_import_settings() {
    local inner="$WORKDIR/settings-inner.json"
    build_settings_json > "$inner"
    if ! command -v python3 >/dev/null 2>&1; then
        warn "python3 tidak ada — import-settings dilewati (patch TOML tetap jalan)."
        return 0
    fi
    # Format file settings resmi memakai wrapper di level atas. Bentuk
    # pastinya disamakan dari beberapa kandidat; yang pertama diterima
    # (--import-settings exit 0) yang dipakai. Semua ditolak -> patch TOML.
    python3 - "$inner" "$WORKDIR" <<'PYEOF'
import json, sys
from pathlib import Path

inner = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
wd = Path(sys.argv[2])
candidates = [
    {"format": "hoptodesk_settings", "version": 1, "settings": inner},
    {"hoptodesk_settings": inner},
    {"type": "hoptodesk_settings", "settings": inner},
    {"settings": inner},
    inner,
]
for i, c in enumerate(candidates, 1):
    (wd / f"settings-cand{i}.json").write_text(json.dumps(c), encoding="utf-8")
PYEOF
    info "Menerapkan settings via CLI resmi (--import-settings, mencoba format file resminya)..."
    local i out rc
    for i in 1 2 3 4 5; do
        [ -f "$WORKDIR/settings-cand${i}.json" ] || continue
        out="$(HOME=/root "$HT_BIN" --import-settings "$WORKDIR/settings-cand${i}.json" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" -eq 0 ]; then
            ok "import-settings diterima (format percobaan ke-$i)."
            [ -n "$out" ] && printf '%s\n' "$out"
            return 0
        fi
    done
    warn "import-settings: semua format percobaan ditolak — lanjut ke patch TOML langsung."
}

# Patch langsung HopToDesk2.toml bagian [options] dengan nilai yang sama
# persis seperti yang ditulis GUI. Service harus mati saat ini supaya
# file-nya tidak ditimpa ulang oleh service yang sedang jalan.
patch_toml_dir() {
    local dir="$1"
    python3 - "$dir" <<'PYEOF'
import os, sys
from pathlib import Path

def on(name):
    return os.environ.get(name, "OFF") == "ON"

def yn(name):
    return "Y" if on(name) else "N"

desired = {
    "unattended-access": "true" if on("HTD_UNATTENDED_ACCESS") else "",
    "verification-method": os.environ.get("HTD_VERIFICATION_METHOD", ""),
    "approve-mode": os.environ.get("HTD_APPROVE_MODE", ""),
    "allow-hide-cm": "Y" if on("HTD_SILENT_CONNECTIONS") else "",
    "enable-keyboard": yn("HTD_ENABLE_KEYBOARD"),
    "enable-clipboard": yn("HTD_ENABLE_CLIPBOARD"),
    "enable-file-transfer": yn("HTD_ENABLE_FILE_TRANSFER"),
    "enable-audio": yn("HTD_ENABLE_AUDIO"),
    "enable-remote-restart": yn("HTD_ENABLE_REMOTE_RESTART"),
    "enable-drm-capture": yn("HTD_UNATTENDED_WAYLAND"),
    "enable-terminal": yn("HTD_ENABLE_TERMINAL"),
    "enable-remote-printing": yn("HTD_ENABLE_REMOTE_PRINTING"),
    "enable-wol": yn("HTD_ENABLE_WOL"),
    "enable-lan-discovery": yn("HTD_ENABLE_LAN_DISCOVERY"),
    "allow-direct-connections": yn("HTD_ALLOW_DIRECT"),
    "allow-auto-record-incoming": yn("HTD_AUTO_RECORD"),
}

cfg = Path(sys.argv[1])
f = cfg / "HopToDesk2.toml"
if not f.exists():
    print(f"lewati (belum ada): {f}")
    sys.exit(0)

lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
out = []
in_options = False
seen_section = False
done = set()

for idx, line in enumerate(lines):
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if in_options and len(done) < len(desired):
            # sisipkan key yang belum ketemu tepat sebelum section berikutnya
            for k, v in desired.items():
                if k not in done:
                    out.append(f'{k} = "{v}"')
                    done.add(k)
        in_options = stripped == "[options]"
        if in_options:
            seen_section = True
        out.append(line)
        continue
    if in_options:
        key = stripped.split("=", 1)[0].strip() if "=" in stripped else ""
        if key in desired:
            out.append(f'{key} = "{desired[key]}"')
            done.add(key)
            continue
    out.append(line)

if in_options and len(done) < len(desired):
    for k, v in desired.items():
        if k not in done:
            out.append(f'{k} = "{v}"')
            done.add(k)

if not seen_section:
    if out and out[-1].strip() != "":
        out.append("")
    out.append("[options]")
    for k, v in desired.items():
        out.append(f'{k} = "{v}"')

new_text = "\n".join(out) + "\n"
if new_text != f.read_text(encoding="utf-8", errors="replace"):
    f.write_text(new_text, encoding="utf-8")
    print(f"dipatch: {f}")
else:
    print(f"sudah sesuai: {f}")
PYEOF
}

apply_toml_patch() {
    command -v python3 >/dev/null 2>&1 || { warn "python3 tidak ada — patch TOML dilewati (import-settings tetap jalan)."; return 0; }
    export_toggle_env
    info "Mem-patch HopToDesk2.toml [options] (target utama: config service /root)..."
    patch_toml_dir "/root/.config/hoptodesk" || warn "Patch config root gagal."
    if is_on "$APPLY_TO_USER_CONFIG" && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        local uhome
        uhome="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6)"
        if [ -n "$uhome" ] && [ -d "$uhome/.config/hoptodesk" ]; then
            patch_toml_dir "$uhome/.config/hoptodesk" || warn "Patch config user gagal."
            chown -R "$SUDO_USER" "$uhome/.config/hoptodesk" 2>/dev/null || true
        fi
    fi
}

has_systemd() {
    command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]
}

service_stop() {
    if has_systemd; then
        info "Mematikan service hoptodesk sementara untuk patch config..."
        systemctl stop hoptodesk 2>/dev/null || true
        sleep 1
    fi
}

service_enable_start() {
    has_systemd || { info "systemd tidak aktif — langkah service dilewati."; return 0; }
    systemctl daemon-reload 2>/dev/null || true
    if is_on "$START_ON_BOOT"; then
        systemctl enable hoptodesk 2>/dev/null && ok "Service di-enable (jalan otomatis saat boot)." \
            || warn "Gagal enable service hoptodesk."
    else
        systemctl disable hoptodesk 2>/dev/null || true
        info "START_ON_BOOT=OFF — service tidak di-enable saat boot (tetap dijalankan sekarang)."
    fi
    systemctl start hoptodesk 2>/dev/null && ok "Service hoptodesk dijalankan." \
        || warn "Gagal start service — cek: systemctl status hoptodesk"
}

apply_headless_force_mode() {
    is_on "$HEADLESS_FORCE_MODE" || { info "HEADLESS_FORCE_MODE=OFF — mode paksa headless dilewati."; return 0; }
    command -v python3 >/dev/null 2>&1 || { warn "python3 tidak ada — mode paksa dilewati. Manual: tambahkan video=<konektor>:<resolusi>e ke GRUB_CMDLINE_LINUX_DEFAULT di /etc/default/grub lalu sudo update-grub."; return 0; }
    [ -w /etc/default/grub ] || { warn "/etc/default/grub tidak bisa ditulis — mode paksa dilewati."; return 0; }

    local connectors=() d n conn=""
    for d in /sys/class/drm/card*/status; do
        [ -e "$d" ] || continue
        n="$(basename "$(dirname "$d")")"
        n="${n#card*-}"
        connectors+=("$n")
    done

    if [ -n "$FORCE_CONNECTOR" ]; then
        conn="$FORCE_CONNECTOR"
    else
        local pref
        for pref in HDMI-A-1 HDMI-A-2 DP-1 DP-2 DP-3; do
            for n in "${connectors[@]}"; do
                if [ "$n" = "$pref" ]; then conn="$n"; break 2; fi
            done
        done
        if [ -z "$conn" ]; then
            for n in "${connectors[@]}"; do
                case "$n" in
                    HDMI*|DP-*) conn="$n"; break ;;
                esac
            done
        fi
    fi
    [ -n "$conn" ] || { warn "Tidak ada konektor DRM terdeteksi — mode paksa dilewati."; return 0; }

    local param="video=${conn}:${FORCE_RESOLUTION}e"
    info "Mengatur mode paksa headless: $param (konektor terdeteksi: ${connectors[*]:-tidak ada})"
    python3 - /etc/default/grub "$param" <<'PYEOF' || { warn "Edit /etc/default/grub gagal — mode paksa tidak diterapkan."; return 0; }
import re, sys
from pathlib import Path

p = Path(sys.argv[1])
param = sys.argv[2]
lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
for i, line in enumerate(lines):
    m = re.match(r'^\s*GRUB_CMDLINE_LINUX_DEFAULT=(.*)$', line)
    if not m:
        continue
    raw = m.group(1).strip()
    quote = '"'
    if len(raw) >= 2 and raw[0] in ('"', "'") and raw[-1] == raw[0]:
        quote = raw[0]
        inner = raw[1:-1]
    else:
        inner = raw
    tokens = [tok for tok in inner.split() if not tok.startswith("video=")]
    new_inner = param + ((" " + " ".join(tokens)) if tokens else "")
    new_line = f"GRUB_CMDLINE_LINUX_DEFAULT={quote}{new_inner}{quote}"
    if new_line != line:
        lines[i] = new_line
        p.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"GRUB diperbarui: {new_line}")
    else:
        print("GRUB sudah mengandung mode paksa yang sama.")
    break
else:
    print("GRUB_CMDLINE_LINUX_DEFAULT tidak ditemukan di /etc/default/grub")
    sys.exit(3)
PYEOF

    if command -v update-grub >/dev/null 2>&1; then
        update-grub >/dev/null 2>&1 && ok "GRUB diperbarui. Mode paksa headless AKTIF SETELAH REBOOT."             || warn "update-grub gagal — jalankan manual: sudo update-grub"
    else
        warn "update-grub tidak ditemukan — jalankan manual: sudo update-grub"
    fi
}

verify() {
    echo
    info "=== Verifikasi ==="
    if has_systemd; then
        if [ "$(systemctl is-active hoptodesk 2>/dev/null)" = "active" ]; then
            ok "service hoptodesk: active"
        else
            warn "service hoptodesk TIDAK active — cek: systemctl status hoptodesk"
        fi
    fi

    export_toggle_env
    local user_cfg_dir=""
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        local uhome2
        uhome2="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6)"
        [ -n "$uhome2" ] && user_cfg_dir="$uhome2/.config/hoptodesk"
    fi
    export HTD_USER_CONFIG_DIR="$user_cfg_dir"

    # 1) Verifikasi utama: isi config service langsung (tidak butuh GUI).
    info "Cek config service (HopToDesk2.toml [options] + deteksi password permanen):"
    if command -v python3 >/dev/null 2>&1; then
        python3 - <<'PYEOF' || warn "Verifikasi TOML tidak bisa dijalankan."
import os, re, sys
from pathlib import Path

def on(name):
    return os.environ.get(name, "OFF") == "ON"

def load_options(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    try:
        import tomllib
        data = tomllib.loads(text)
        opts = data.get("options", {}) if isinstance(data, dict) else {}
        return {str(k): v for k, v in opts.items()}
    except Exception:
        pass
    opts = {}
    current = False
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            current = (s == "[options]")
            continue
        if current and "=" in s:
            k, v = s.split("=", 1)
            opts[k.strip().strip("\"'")] = v.strip().strip("\"'")
    return opts

cfg = Path("/root/.config/hoptodesk/HopToDesk2.toml")
if not cfg.exists():
    print("  [WARN] HopToDesk2.toml service tidak ditemukan — patch belum pernah jalan?")
    sys.exit(0)
o = load_options(cfg)
fails = 0

def ck(cond, label):
    global fails
    print(f"  [{' OK ' if cond else 'WARN'}] {label}")
    if not cond:
        fails += 1

def generic(key, envname):
    v = o.get(key)
    return (v is None or v != "N") if on(envname) else (v == "N")

def yonly(key, envname):
    v = o.get(key)
    return (v == "Y") if on(envname) else (v != "Y")

ck((o.get("unattended-access") == "true") if on("HTD_UNATTENDED_ACCESS")
   else (o.get("unattended-access") in (None, "", "false", "N")),
   f"unattended-access = {o.get('unattended-access')!r}")
ck(o.get("verification-method", "") == os.environ.get("HTD_EXPECT_VM", ""),
   f"verification-method = {o.get('verification-method')!r} (harap: {os.environ.get('HTD_EXPECT_VM', '')!r})")
ck((o.get("approve-mode", "") == "password") if on("HTD_SILENT_CONNECTIONS")
   else (o.get("approve-mode", "") != "password"),
   f"approve-mode = {o.get('approve-mode')!r}")
ck((o.get("allow-hide-cm") == "Y") if on("HTD_SILENT_CONNECTIONS") else (o.get("allow-hide-cm") != "Y"),
   f"allow-hide-cm = {o.get('allow-hide-cm')!r}")
for k, e in [("enable-keyboard", "HTD_ENABLE_KEYBOARD"), ("enable-clipboard", "HTD_ENABLE_CLIPBOARD"),
             ("enable-file-transfer", "HTD_ENABLE_FILE_TRANSFER"), ("enable-audio", "HTD_ENABLE_AUDIO"),
             ("enable-remote-restart", "HTD_ENABLE_REMOTE_RESTART")]:
    ck(generic(k, e), f"{k} = {o.get(k)!r}")
for k, e in [("enable-drm-capture", "HTD_UNATTENDED_WAYLAND"), ("enable-terminal", "HTD_ENABLE_TERMINAL"),
             ("enable-remote-printing", "HTD_ENABLE_REMOTE_PRINTING"), ("enable-wol", "HTD_ENABLE_WOL"),
             ("enable-lan-discovery", "HTD_ENABLE_LAN_DISCOVERY"), ("allow-direct-connections", "HTD_ALLOW_DIRECT"),
             ("allow-auto-record-incoming", "HTD_AUTO_RECORD")]:
    ck(yonly(k, e), f"{k} = {o.get(k)!r}")

def pw_keys(cfgdir):
    p = Path(cfgdir) / "HopToDesk.toml"
    if not p.exists():
        return []
    txt = p.read_text(encoding="utf-8", errors="replace")
    found = []
    for m in re.finditer(r'^\s*([A-Za-z0-9_-]*password[A-Za-z0-9_-]*)\s*=\s*["\']([^"\']+)["\']', txt, re.M | re.I):
        if len(m.group(2).strip()) >= 4:
            found.append(m.group(1))
    return found

need_pw = os.environ.get("HTD_EXPECT_VM", "") in ("use-permanent-password", "use-both-passwords")
hits = pw_keys("/root/.config/hoptodesk")
src = "config service (/root)"
if not hits and os.environ.get("HTD_USER_CONFIG_DIR"):
    hits = pw_keys(os.environ["HTD_USER_CONFIG_DIR"])
    src = "config user"
if hits:
    print(f"  [ OK ] password permanen terdeteksi ({', '.join(hits)}) di {src}")
elif need_pw:
    fails += 1
    print("  [WARN] password permanen TIDAK terdeteksi di HopToDesk.toml mana pun — set dari aplikasi (klik Set di baris Password) kalau koneksi menolak password.")
print(f"  (gagal/total: {fails} key di TOML)")
PYEOF
    else
        warn "python3 tidak ada — isi config tidak dicek."
    fi

    # 2) Cek tambahan opsional via --export-settings (sering gagal dari proses
    # tanpa GUI; kegagalannya tidak kritis karena TOML sudah dicek di atas).
    local exp="$WORKDIR/export-settings.json" out rc
    out="$(HOME=/root "$HT_BIN" --export-settings "$exp" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" -eq 0 ] && [ -s "$exp" ]; then
        info "Cek tambahan via --export-settings:"
        python3 - "$exp" <<'PYEOF' || warn "Cek export tidak bisa dijalankan."
import json, os, sys
from pathlib import Path

def on(name):
    return os.environ.get(name, "OFF") == "ON"

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace"))
cands = [data, data.get("settings"), data.get("hoptodesk_settings"), data.get("options")]
s = next((c for c in cands if isinstance(c, dict) and ("verification-method" in c or "unattended-access" in c)), None)
if s is None:
    for c in cands:
        if isinstance(c, dict):
            for v in c.values():
                if isinstance(v, dict) and ("verification-method" in v or "unattended-access" in v):
                    s = v
                    break
        if s is not None:
            break
if s is None:
    print("  [WARN] tidak bisa menemukan tabel settings di hasil export.")
    sys.exit(0)

def truthy(v):
    return v in (True, "true", "Y", "y", 1, "1")

GENERIC_OFF = (False, "false", "N", "n", 0, "0")  # untuk enable-* generic, "" justru berarti ON

fails = 0
def check(key, want_on, mode):
    global fails
    present = key in s
    v = s.get(key)
    if mode == "generic":        # enable-*: ON kecuali "N"/false; key hilang = default ON
        passed = (v not in GENERIC_OFF) if want_on else (present and v in GENERIC_OFF)
        if want_on and not present:
            passed = True
    elif mode == "yonly":        # ON hanya kalau "Y"/true; key hilang = OFF
        passed = truthy(v) if want_on else (not present or not truthy(v))
    else:
        passed = None
    if passed:
        print(f"  [ OK ] {key}")
    else:
        fails += 1
        print(f"  [WARN] {key} = {v!r} (key {'ada' if present else 'tidak ada di export'})")

check("unattended-access", on("HTD_UNATTENDED_ACCESS"), "yonly")
for k, e in [("enable-keyboard", "HTD_ENABLE_KEYBOARD"), ("enable-clipboard", "HTD_ENABLE_CLIPBOARD"),
             ("enable-file-transfer", "HTD_ENABLE_FILE_TRANSFER"), ("enable-audio", "HTD_ENABLE_AUDIO"),
             ("enable-remote-restart", "HTD_ENABLE_REMOTE_RESTART")]:
    check(k, on(e), "generic")
for k, e in [("enable-drm-capture", "HTD_UNATTENDED_WAYLAND"), ("enable-terminal", "HTD_ENABLE_TERMINAL"),
             ("enable-remote-printing", "HTD_ENABLE_REMOTE_PRINTING"), ("enable-wol", "HTD_ENABLE_WOL"),
             ("enable-lan-discovery", "HTD_ENABLE_LAN_DISCOVERY"), ("allow-direct-connections", "HTD_ALLOW_DIRECT"),
             ("allow-auto-record-incoming", "HTD_AUTO_RECORD")]:
    check(k, on(e), "yonly")

exp_vm = os.environ.get("HTD_EXPECT_VM", "")
vm = s.get("verification-method", "")
print(f"  [{' OK ' if vm == exp_vm else 'WARN'}] verification-method = {vm!r} (harap: {exp_vm!r})")
if vm != exp_vm:
    fails += 1
am = s.get("approve-mode", "")
exp_am = os.environ.get("HTD_EXPECT_AM", "")
am_ok = (am == "password") if on("HTD_SILENT_CONNECTIONS") else (am != "password")
print(f"  [{' OK ' if am_ok else 'WARN'}] approve-mode = {am!r} (harap: {exp_am!r})")
if not am_ok:
    fails += 1
hc = s.get("allow-hide-cm", "")
hc_ok = truthy(hc) if on("HTD_SILENT_CONNECTIONS") else not truthy(hc)
print(f"  [{' OK ' if hc_ok else 'WARN'}] allow-hide-cm = {hc!r}")
if not hc_ok:
    fails += 1
print(f"  (gagal/total: {fails} key — export password memang tidak pernah disertakan)")
PYEOF
    else
        local first_line=""
        [ -n "$out" ] && first_line="$(printf '%s' "$out" | head -n 1)"
        info "export-settings tidak jalan dari proses ini (exit $rc${first_line:+: $first_line}) — tidak kritis, verifikasi TOML di atas yang dipakai."
    fi

    local devid
    devid="$(HOME=/root "$HT_BIN" --get-id 2>/dev/null | head -n 1 | tr -d '[:space:]')"
    if [ -n "$devid" ]; then
        echo
        echo "  Device ID HopToDesk ini: $devid"
        echo "  (connect dari perangkat lain pakai ID ini + password permanen yang kamu input)"
    fi
}

main() {
    ensure_root "$@"
    check_distro

    if is_on "$SILENT_CONNECTIONS" && [ "$SILENT_EFFECTIVE" != "ON" ]; then
        warn "SILENT_CONNECTIONS=ON tapi mode password saat ini '$VERIFICATION_METHOD' (bukan permanent-only) — Silent Connections (tanpa popup) dimatikan otomatis. Kalau mau tanpa popup: USE_BOTH_PASSWORDS=OFF dan USE_PERMANENT_PASSWORD=ON."
    fi
    if is_on "$UNATTENDED_ACCESS" && ! is_on "$SET_PERMANENT_PASSWORD" && [ "$VERIFICATION_METHOD" = "use-temporary-password" ]; then
        warn "UNATTENDED_ACCESS=ON tanpa password permanen: password one-time berganti tiap sesi/restart, unattended tidak akan bisa jalan."
    fi

    install_deb
    set_permanent_password
    apply_import_settings
    service_stop
    apply_toml_patch
    service_enable_start
    apply_headless_force_mode
    verify

    echo
    info "Selesai. Ringkasan: mode-pw=$VERIFICATION_METHOD unattended=$(lower "$UNATTENDED_ACCESS") silent-efektif=$(lower "$SILENT_EFFECTIVE") clipboard=$(lower "$ENABLE_CLIPBOARD") file-transfer=$(lower "$ENABLE_FILE_TRANSFER") terminal=$(lower "$ENABLE_TERMINAL") autostart=$(lower "$START_ON_BOOT") headless=$(lower "$HEADLESS_FORCE_MODE")"
    info "Tips: (1) Di Wayland, prompt share-screen pertama kali mungkin muncul — centang 'Remember this selection'. (2) Matikan Automatic Suspend di Settings > Power GNOME supaya PC tidak tidur."
    if [ "$PASSWORD_FAILED" -ne 0 ]; then
        die "Selesai dengan peringatan: password permanen GAGAL diterapkan — unattended/silent belum bisa dipakai sampai password di-set."
    fi
    ok "Semua langkah selesai."

    if is_on "$HEADLESS_FORCE_MODE" && is_on "$REBOOT_AFTER_INSTALL" && [ -t 0 ]; then
        local rb="N"
        read -r -p "Reboot sekarang agar mode paksa headless aktif? [y/N] " rb || true
        case "$rb" in
            y|Y|yes|YES)
                info "Reboot sekarang..."
                systemctl reboot -i 2>/dev/null || reboot || warn "Reboot otomatis gagal — jalankan manual: sudo systemctl reboot -i"
                ;;
            *)
                info "Reboot ditunda. Mode paksa baru aktif setelah: sudo systemctl reboot -i"
                ;;
        esac
    elif is_on "$HEADLESS_FORCE_MODE"; then
        info "Mode paksa headless baru aktif setelah reboot: sudo systemctl reboot -i"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
