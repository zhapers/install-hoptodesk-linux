#!/usr/bin/env bash
# ============================================================================
# uninstall-hoptodesk-linux.sh
# Membalik SEMUA yang dilakukan install-hoptodesk-linux.sh (v3):
#   - stop + disable service hoptodesk
#   - apt purge paket hoptodesk (+ sisa service/cups bila ada)
#   - hapus config root & user, rekaman, dan entry autostart
#   - cabut mode paksa headless (video=...) dari GRUB + update-grub
# Hasil akhirnya untuk dipakai sebagai baseline pembanding kondisi awal.
#
# Cara pakai (di terminal Linux tujuan, BUKAN dari dalam sesi HopToDesk):
#   sudo bash uninstall-hoptodesk-linux.sh             # uninstall sungguhan (diminta konfirmasi)
#   sudo bash uninstall-hoptodesk-linux.sh --dry-run   # hanya tampilkan apa yang akan dilakukan
#
# File ini STANDALONE: cukup kirim file ini saja.
# ============================================================================

set -uo pipefail

# --------------------------------------------------------------------------
# DAFTAR ON/OFF — ubah di sini, lalu jalankan script ini
# --------------------------------------------------------------------------
REMOVE_USER_CONFIG="ON"         # hapus config user yang menjalankan sudo (~/.config/hoptodesk)
REMOVE_RECORDINGS="ON"          # hapus folder rekaman ~/Videos/HopToDesk bila ada
RESTORE_GRUB="ON"               # cabut parameter video=... (mode paksa headless) dari GRUB + update-grub
REBOOT_AFTER_UNINSTALL="ON"     # tawarkan reboot di akhir (GRUB lama baru benar-benar mati setelah reboot)
# --------------------------------------------------------------------------

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
DRY_RUN="OFF"
for a in "$@"; do
    [ "$a" = "--dry-run" ] && DRY_RUN="ON"
done
[ -n "${DRY_RUN_ENV:-}" ] && DRY_RUN="ON"

info() { printf '[info] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
ok()   { printf '[ OK ] %s\n' "$*"; }
die()  { printf '[ERR ] %s\n' "$*" >&2; exit 1; }

is_on() { [ "$1" = "ON" ]; }
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Jalankan perintah, kecuali saat dry-run (cukup ditampilkan).
run() {
    if is_on "$DRY_RUN"; then
        info "[dry-run] $*"
    else
        "$@"
    fi
}

ensure_root() {
    if [ "$(id -u)" -ne 0 ]; then
        command -v sudo >/dev/null 2>&1 || die "Script ini harus dijalankan sebagai root (sudo tidak ditemukan)."
        exec sudo -H bash "$0" "$@"
    fi
}

confirm() {
    if is_on "$DRY_RUN"; then
        info "Mode dry-run: tidak ada perubahan, hanya menampilkan rencana."
        return 0
    fi
    if [ -n "${FORCE_UNINSTALL:-}" ]; then
        info "FORCE_UNINSTALL terpasang — konfirmasi dilewati."
        return 0
    fi
    [ -t 0 ] || die "Bukan terminal interaktif dan FORCE_UNINSTALL kosong — uninstall dibatalkan."
    local ans="N"
    read -r -p "Uninstall total HopToDesk + cabut mode paksa GRUB? [y/N] " ans || true
    case "$ans" in
        y|Y|yes|YES) : ;;
        *) die "Dibatalkan oleh pengguna." ;;
    esac
}

user_home() {
    # Home user yang menjalankan sudo (kosong kalau tidak ada/tidak valid).
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6
    fi
}

stop_service() {
    info "Mematikan + menonaktifkan service hoptodesk..."
    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        run systemctl disable --now hoptodesk || warn "disable service gagal/diabaikan (mungkin sudah tidak ada)."
    else
        info "systemd tidak aktif — langkah service dilewati."
    fi
    run pkill -x hoptodesk || true
}

purge_package() {
    if dpkg -s hoptodesk >/dev/null 2>&1; then
        info "Menghapus paket hoptodesk (apt purge)..."
        if is_on "$DRY_RUN"; then
            info "[dry-run] DEBIAN_FRONTEND=noninteractive apt-get purge -y hoptodesk"
        else
            DEBIAN_FRONTEND=noninteractive apt-get purge -y hoptodesk \
                || warn "apt purge gagal — lanjut ke pembersihan manual di bawah."
        fi
    else
        info "Paket hoptodesk tidak terdaftar di dpkg — lanjut ke pembersihan manual."
    fi
}

cleanup_leftovers() {
    info "Membersihkan sisa service, CUPS, config, dan autostart..."
    run rm -f /etc/systemd/system/hoptodesk.service /usr/lib/systemd/system/hoptodesk.service
    run rm -f /usr/lib/cups/backend/hoptodesk
    if command -v lpadmin >/dev/null 2>&1; then
        run lpadmin -x HopToDesk-Printer || true
    fi
    run rm -rf /root/.config/hoptodesk
    run rm -f /root/.config/autostart/hoptodesk.desktop

    local uh
    uh="$(user_home)"
    if [ -n "$uh" ]; then
        if is_on "$REMOVE_USER_CONFIG"; then
            run rm -rf "$uh/.config/hoptodesk"
        fi
        run rm -f "$uh/.config/autostart/hoptodesk.desktop"
        if is_on "$REMOVE_RECORDINGS"; then
            run rm -rf "$uh/Videos/HopToDesk"
        fi
    fi

    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        run systemctl daemon-reload || true
    fi
}

restore_grub() {
    is_on "$RESTORE_GRUB" || { info "RESTORE_GRUB=OFF — GRUB tidak diubah."; return 0; }
    command -v python3 >/dev/null 2>&1 || { warn "python3 tidak ada — GRUB tidak diubah. Manual: hapus token video=... dari GRUB_CMDLINE_LINUX_DEFAULT di /etc/default/grub lalu sudo update-grub."; return 0; }
    [ -w /etc/default/grub ] || { warn "/etc/default/grub tidak bisa ditulis — GRUB tidak diubah."; return 0; }

    info "Mencabut mode paksa headless (video=...) dari GRUB..."
    local dryarg="live"
    is_on "$DRY_RUN" && dryarg="dry"
    if python3 - /etc/default/grub "$dryarg" <<'PYEOF'
import re, sys
from pathlib import Path

p = Path(sys.argv[1])
dry = len(sys.argv) > 2 and sys.argv[2] == "dry"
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
    new_inner = " ".join(tokens)
    new_line = f"GRUB_CMDLINE_LINUX_DEFAULT={quote}{new_inner}{quote}"
    if new_line != line:
        if dry:
            print(f"GRUB akan dikembalikan menjadi: {new_line}")
        else:
            lines[i] = new_line
            p.write_text("\n".join(lines) + "\n", encoding="utf-8")
            print(f"GRUB dikembalikan: {new_line}")
    else:
        print("GRUB sudah tanpa mode paksa video=.")
    break
else:
    print("GRUB_CMDLINE_LINUX_DEFAULT tidak ditemukan di /etc/default/grub")
    sys.exit(3)
PYEOF
    then
        if is_on "$DRY_RUN"; then
            info "[dry-run] sudo update-grub (tidak dijalankan)"
        elif command -v update-grub >/dev/null 2>&1; then
            update-grub >/dev/null 2>&1 && ok "GRUB diperbarui (mode paksa dicabut, berlaku setelah reboot)." \
                || warn "update-grub gagal — jalankan manual: sudo update-grub"
        else
            warn "update-grub tidak ditemukan — jalankan manual: sudo update-grub"
        fi
    else
        warn "Edit /etc/default/grub gagal — GRUB tidak diubah."
    fi
}

verify() {
    echo
    info "=== Verifikasi (kondisi sekarang vs baseline awal) ==="

    if command -v hoptodesk >/dev/null 2>&1; then
        warn "Binary hoptodesk MASIH ditemukan: $(command -v hoptodesk)"
    else
        ok "binary hoptodesk: tidak ada"
    fi

    local dpkg_status=""
    dpkg_status="$(dpkg-query -W -f='${Status}' hoptodesk 2>/dev/null || true)"
    case "$dpkg_status" in
        *"install ok installed"*)
            warn "Paket hoptodesk masih terinstall."
            ;;
        "")
            ok "paket hoptodesk: tidak terdaftar di dpkg (belum pernah / sudah di-purge)"
            ;;
        *)
            ok "paket hoptodesk: $dpkg_status (tidak terinstall aktif)"
            ;;
    esac

    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        if systemctl is-active --quiet hoptodesk 2>/dev/null; then
            warn "service hoptodesk MASIH active."
        else
            ok "service hoptodesk: tidak active"
        fi
    fi

    local uh
    uh="$(user_home)"
    local leftover=""
    [ -e /root/.config/hoptodesk ] && leftover="$leftover /root/.config/hoptodesk"
    [ -n "$uh" ] && is_on "$REMOVE_USER_CONFIG" && [ -e "$uh/.config/hoptodesk" ] && leftover="$leftover $uh/.config/hoptodesk"
    if [ -n "$leftover" ]; then
        warn "Config masih tersisa:$leftover"
    else
        ok "folder config HopToDesk: bersih"
    fi

    if grep -Eq '(^| )video=[^ "]*' /etc/default/grub 2>/dev/null; then
        warn "GRUB masih mengandung mode paksa video= (cek: grep GRUB_CMDLINE_LINUX_DEFAULT /etc/default/grub)"
    else
        ok "GRUB: tidak ada mode paksa video="
    fi

    info "Status konektor DRM saat ini (pembanding headless):"
    local s
    for s in /sys/class/drm/card*/status; do
        [ -e "$s" ] && printf '  %s: %s\n' "$(basename "$(dirname "$s")")" "$(cat "$s" 2>/dev/null)"
    done
}

main() {
    ensure_root "$@"
    confirm

    stop_service
    purge_package
    cleanup_leftovers
    restore_grub
    verify

    echo
    info "Ringkasan: dry-run=$(lower "$DRY_RUN") hapus-config-user=$(lower "$REMOVE_USER_CONFIG") hapus-rekaman=$(lower "$REMOVE_RECORDINGS") restore-grub=$(lower "$RESTORE_GRUB")"
    if [ "$DRY_RUN" = "ON" ]; then
        info "Mode dry-run selesai — belum ada perubahan apa pun. Jalankan tanpa --dry-run untuk eksekusi sungguhan."
        return 0
    fi
    ok "Uninstall selesai. Mesin dikembalikan mendekati kondisi awal (sebelum install-hoptodesk-linux.sh)."
    info "Catatan: perubahan GRUB baru benar-benar mati setelah reboot. Pasang monitor sebelum reboot untuk memeriksa baseline visualnya."

    if is_on "$REBOOT_AFTER_UNINSTALL" && [ -t 0 ]; then
        local rb="N"
        read -r -p "Reboot sekarang untuk mengaktifkan GRUB lama? [y/N] " rb || true
        case "$rb" in
            y|Y|yes|YES)
                info "Reboot sekarang..."
                systemctl reboot -i 2>/dev/null || reboot || warn "Reboot otomatis gagal — jalankan manual: sudo systemctl reboot -i"
                ;;
            *)
                info "Reboot ditunda. GRUB lama aktif setelah: sudo systemctl reboot -i"
                ;;
        esac
    elif is_on "$RESTORE_GRUB" && [ "$DRY_RUN" != "ON" ]; then
        info "GRUB lama aktif setelah reboot: sudo systemctl reboot -i"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
