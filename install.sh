#!/usr/bin/env bash
# Installer/setup sederhana untuk Termux Net Monitor

set -e

echo "== Termux Net Monitor setup =="

# Deteksi apakah di Termux
if [ -n "${PREFIX:-}" ] && echo "${PREFIX}" | grep -q "com.termux"; then
  IN_TERMUX=1
else
  IN_TERMUX=0
fi

install_pkg() {
  local pkg="$1"
  if command -v pkg >/dev/null 2>&1; then
    pkg install -y "$pkg"
  elif command -v apt >/dev/null 2>&1; then
    apt update -y && apt install -y "$pkg"
  else
    echo "Tidak menemukan package manager (pkg/apt). Lewati instalasi $pkg."
    return 1
  fi
}

# Pastikan script executable
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
chmod +x "$SCRIPT_DIR/monitor.sh"

if [ "$IN_TERMUX" -eq 1 ]; then
  echo "Lingkungan Termux terdeteksi."
  echo "Menginstall dependensi yang disarankan..."
  # iproute2 untuk `ip`, curl untuk HTTP check, inetutils untuk ping (biasanya sudah ada)
  pkg update -y || true
  pkg install -y iproute2 curl inetutils || true

  echo
  echo "Opsional: untuk fitur baterai & notifikasi, install Termux:API:"
  echo "  1. Install aplikasi Termux:API (F-Droid)"
  echo "  2. Jalankan: pkg install termux-api"
  echo
  read -r -p "Install termux-api sekarang? [y/N] " ans || ans=""
  case "${ans:-}" in
    y|Y|yes|YES)
      pkg install -y termux-api || true
      ;;
    *)
      echo "Lewati termux-api."
      ;;
  esac
else
  echo "Peringatan: tidak terdeteksi sebagai Termux."
  echo "Script tetap bisa dipakai di Linux biasa, tapi fitur Termux-specific (notifikasi/baterai) mungkin tidak tersedia."
  echo "Pastikan paket berikut tersedia: iproute2 (ip), curl, iputils-ping."
fi

echo
echo "Selesai. Jalankan:"
echo "  cd \"$SCRIPT_DIR\""
echo "  ./monitor.sh --help"
