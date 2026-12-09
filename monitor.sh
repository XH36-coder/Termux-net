#!/usr/bin/env bash
# Termux Net Monitor
# Memantau koneksi internet, memori, penyimpanan, dan baterai (opsional)

set -u

# ---------- Konfigurasi ----------
PING_HOST="${PING_HOST:-8.8.8.8}"
HTTP_CHECK_URL="${HTTP_CHECK_URL:-https://connectivitycheck.gstatic.com/generate_204}"
TIMEOUT_SEC="${TIMEOUT_SEC:-3}"
INTERVAL=5
WATCH=0
LOG_FILE=""
NOTIFY=0
NO_CLEAR=0

# ---------- Warna (jika terminal mendukung) ----------
if [ -t 1 ] && command -v tput >/dev/null 2>&1; then
  BOLD="$(tput bold 2>/dev/null || true)"
  RESET="$(tput sgr0 2>/dev/null || true)"
  GREEN="$(tput setaf 2 2>/dev/null || true)"
  RED="$(tput setaf 1 2>/dev/null || true)"
  YELLOW="$(tput setaf 3 2>/dev/null || true)"
  CYAN="$(tput setaf 6 2>/dev/null || true)"
  DIM="$(tput dim 2>/dev/null || true)"
else
  BOLD="" RESET="" GREEN="" RED="" YELLOW="" CYAN="" DIM=""
fi

# ---------- Util ----------
usage() {
  cat <<'EOF'
Termux Net Monitor - pantau koneksi internet & memori HP

Usage:
  ./monitor.sh [options]

Options:
  --watch, -w           Pantau terus-menerus (loop)
  --interval, -i SEC    Interval cek dalam detik (default: 5)
  --log FILE            Simpan output ke file log
  --notify, -n          Kirim notifikasi Termux saat status internet berubah
  --no-clear            Jangan bersihkan layar saat mode watch
  --help, -h            Tampilkan bantuan

Environment:
  PING_HOST       Host untuk ping (default: 8.8.8.8)
  HTTP_CHECK_URL  URL untuk cek HTTP (default: connectivitycheck)
  TIMEOUT_SEC     Timeout per cek dalam detik (default: 3)

Contoh:
  ./monitor.sh
  ./monitor.sh --watch --interval 10
  ./monitor.sh -w -i 5 --log monitor.log --notify
EOF
}

strip_ansi() {
  sed 's/\x1b\[[0-9;]*m//g'
}

log_line() {
  local line="$1"
  printf '%s\n' "$line"
  if [ -n "$LOG_FILE" ]; then
    # simpan tanpa kode warna
    printf '%s\n' "$line" | strip_ansi >> "$LOG_FILE"
  fi
}

screen_line() {
  local line="$1"
  printf '%b\n' "$line"
}

log_only() {
  local line="$1"
  if [ -n "$LOG_FILE" ]; then
    printf '%s\n' "$line" | strip_ansi >> "$LOG_FILE"
  fi
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

# ---------- Parsing argumen ----------
while [ $# -gt 0 ]; do
  case "$1" in
    --watch|-w)
      WATCH=1
      shift
      ;;
    --interval|-i)
      INTERVAL="${2:-}"
      if [ -z "$INTERVAL" ]; then
        echo "Error: --interval membutuhkan nilai detik" >&2
        exit 1
      fi
      shift 2
      ;;
    --log)
      LOG_FILE="${2:-}"
      if [ -z "$LOG_FILE" ]; then
        echo "Error: --log membutuhkan path file" >&2
        exit 1
      fi
      shift 2
      ;;
    --notify|-n)
      NOTIFY=1
      shift
      ;;
    --no-clear)
      NO_CLEAR=1
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Error: opsi tidak dikenal: $1" >&2
      echo "Gunakan --help untuk bantuan." >&2
      exit 1
      ;;
  esac
done

# Validasi interval
case "$INTERVAL" in
  ''|*[!0-9]*)
    echo "Error: interval harus angka (detik)" >&2
    exit 1
    ;;
esac
if [ "$INTERVAL" -lt 1 ]; then
  echo "Error: interval minimal 1 detik" >&2
  exit 1
fi

# ---------- Cek dependensi penting ----------
if ! have_cmd ping; then
  echo "Error: 'ping' tidak ditemukan. Install paket iputils-ping (atau inetutils) di Termux." >&2
  exit 1
fi

# ---------- Fungsi status ----------
get_time() {
  date '+%Y-%m-%d %H:%M:%S'
}

get_ping_ms() {
  # Ambil latency dari output ping
  local out ms
  out=$(ping -c 1 -W "$TIMEOUT_SEC" "$PING_HOST" 2>/dev/null) || return 1
  ms=$(printf '%s\n' "$out" | awk -F'time=' '/time=/{print $2}' | awk '{print $1}' | head -n1)
  if [ -z "$ms" ]; then
    ms=$(printf '%s\n' "$out" | awk -F'=' '/time/{gsub(/ ms/,"",$NF); print $NF}' | tail -n1)
  fi
  [ -n "$ms" ] || return 1
  printf '%s' "$ms"
}

get_http_status() {
  # Mengembalikan kode HTTP (mis. 204) atau gagal
  if ! have_cmd curl; then
    return 2
  fi
  local code
  code=$(curl -s -o /dev/null -m "$TIMEOUT_SEC" -w '%{http_code}' "$HTTP_CHECK_URL" 2>/dev/null) || return 1
  [ -n "$code" ] && [ "$code" != "000" ] || return 1
  printf '%s' "$code"
}

get_local_ip() {
  local ip
  if have_cmd ip; then
    ip=$(ip route get "$PING_HOST" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')
    if [ -z "$ip" ]; then
      ip=$(ip -4 addr show scope global 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1)
    fi
  fi
  if [ -z "${ip:-}" ] && have_cmd ifconfig; then
    ip=$(ifconfig 2>/dev/null | awk '/inet / && $2!="127.0.0.1"{print $2; exit}')
  fi
  printf '%s' "${ip:-N/A}"
}

get_gateway() {
  local gw
  if have_cmd ip; then
    gw=$(ip route 2>/dev/null | awk '/default/{print $3; exit}')
  fi
  printf '%s' "${gw:-N/A}"
}

get_mem_info() {
  # Output: used/total (percent) | sisa
  local total_kb avail_kb used_kb percent total_h used_h avail_h
  if [ ! -r /proc/meminfo ]; then
    printf '%s' "N/A"
    return
  fi
  total_kb=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
  avail_kb=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)
  if [ -z "${total_kb:-}" ] || [ -z "${avail_kb:-}" ] || [ "$total_kb" -eq 0 ]; then
    printf '%s' "N/A"
    return
  fi
  used_kb=$((total_kb - avail_kb))
  percent=$((used_kb * 100 / total_kb))

  to_human() {
    local kb=$1
    awk -v kb="$kb" 'BEGIN {
      mb = kb / 1024;
      gb = mb / 1024;
      if (gb >= 1) printf "%.1fG", gb;
      else printf "%.0fM", mb;
    }'
  }
  total_h=$(to_human "$total_kb")
  used_h=$(to_human "$used_kb")
  avail_h=$(to_human "$avail_kb")
  printf '%s / %s terpakai (%s%%) | sisa %s' "$used_h" "$total_h" "$percent" "$avail_h"
}

get_storage_info() {
  local line
  if ! have_cmd df; then
    printf '%s' "N/A"
    return
  fi
  line=$(df -h /storage/emulated 2>/dev/null | awk 'NR==2{print $3" / "$2" terpakai ("$5") pada "$6}')
  if [ -z "$line" ]; then
    line=$(df -h /data 2>/dev/null | awk 'NR==2{print $3" / "$2" terpakai ("$5") pada "$6}')
  fi
  if [ -z "$line" ]; then
    line=$(df -h / 2>/dev/null | awk 'NR==2{print $3" / "$2" terpakai ("$5") pada "$6}')
  fi
  printf '%s' "${line:-N/A}"
}

get_battery_info() {
  if ! have_cmd termux-battery-status; then
    printf '%s' "N/A (termux-api tidak tersedia)"
    return
  fi
  local out pct status temp
  out=$(termux-battery-status 2>/dev/null) || {
    printf '%s' "N/A (gagal membaca baterai)"
    return
  }
  pct=$(printf '%s\n' "$out" | awk -F: '/"percentage"/{gsub(/[^0-9]/,"",$2); print $2; exit}')
  status=$(printf '%s\n' "$out" | awk -F: '/"status"/{gsub(/[", ]/,"",$2); print $2; exit}')
  temp=$(printf '%s\n' "$out" | awk -F: '/"temperature"/{gsub(/[^0-9.]/,"",$2); print $2; exit}')
  if [ -n "$pct" ]; then
    if [ -n "$temp" ]; then
      printf '%s%% (%s, %s°C)' "$pct" "${status:-unknown}" "$temp"
    else
      printf '%s%% (%s)' "$pct" "${status:-unknown}"
    fi
  else
    printf '%s' "N/A"
  fi
}

send_notification() {
  local title="$1"
  local message="$2"
  if [ "$NOTIFY" -ne 1 ]; then
    return 0
  fi
  if have_cmd termux-notification; then
    termux-notification --title "$title" --content "$message" >/dev/null 2>&1 || true
  fi
}

# ---------- Animasi Internet (paling atas) ----------
FRAME=0

render_internet_banner() {
  # $1 = state (UP/DOWN/CHECKING)
  # $2 = detail
  # $3 = log_mode (log|nolog) default: log
  local state="$1"
  local detail="$2"
  local log_mode="${3:-log}"
  local f color icon wave label bars a b c d

  f=$((FRAME % 4))
  case "$f" in
    0) wave="(( o ))      "; a="▂"; b="▄"; c="▆"; d="█" ;;
    1) wave=" ((o))       "; a="▄"; b="▆"; c="█"; d="▆" ;;
    2) wave="  (o)        "; a="▆"; b="█"; c="▆"; d="▄" ;;
    3) wave=" ((o))       "; a="▄"; b="▆"; c="▄"; d="▂" ;;
  esac

  if [ "$state" = "UP" ]; then
    color="$GREEN"
    icon="[ONLINE]"
    bars="${a}${b}${c}${d}${c}${b}${a} ${b}${c}${d}${c}${b}${a}${b}"
    label="INTERNET TERHUBUNG"
  elif [ "$state" = "CHECKING" ]; then
    color="$YELLOW"
    icon="[CHECK ]"
    bars=".. .. .. .."
    label="MENGECEK KONEKSI"
  else
    color="$RED"
    icon="[OFFLINE]"
    bars="x  x  x  x"
    label="INTERNET TERPUTUS"
    case "$f" in
      0) wave="(  x  )      " ;;
      1) wave=" ( x )       " ;;
      2) wave="  (x)        " ;;
      3) wave=" ( x )       " ;;
    esac
  fi

  FRAME=$((FRAME + 1))

  screen_line "${color}${BOLD}┌──────────────────────────────────────────────┐${RESET}"
  screen_line "${color}${BOLD}│ ${icon} ${wave} ${bars} │${RESET}"
  screen_line "${color}${BOLD}│ ${label}${RESET}"
  screen_line "${color}${BOLD}│ ${detail}${RESET}"
  screen_line "${color}${BOLD}└──────────────────────────────────────────────┘${RESET}"

  # Log ringkas (tanpa animasi frame) agar file log tidak penuh spam
  if [ "$log_mode" = "log" ]; then
    log_only "[INTERNET] ${label} | ${detail}"
  fi
}

# ---------- Satu kali cek & tampil ----------
LAST_STATE="" # UP / DOWN
LAST_DETAIL=""
LAST_NET_STATUS=""
LAST_COLOR=""
LAST_NOW=""
LAST_IP=""
LAST_GW=""
LAST_MEM=""
LAST_STORAGE=""
LAST_BAT=""

render_dashboard() {
  local state="$1"
  local detail="$2"
  local log_mode="${3:-log}"

  if [ "$WATCH" -eq 1 ] && [ "$NO_CLEAR" -eq 0 ] && [ -t 1 ]; then
    clear 2>/dev/null || printf '\033c'
  fi

  render_internet_banner "$state" "$detail" "$log_mode"
  screen_line ""
  screen_line "${BOLD}=== Detail Sistem ===${RESET}"
  screen_line "Waktu        : ${LAST_NOW}"
  screen_line "Internet     : ${LAST_COLOR}${LAST_NET_STATUS}${RESET} (${LAST_DETAIL})"
  screen_line "IP Lokal     : ${LAST_IP}"
  screen_line "Gateway      : ${LAST_GW}"
  screen_line "RAM          : ${LAST_MEM}"
  screen_line "Penyimpanan  : ${LAST_STORAGE}"
  screen_line "Baterai      : ${LAST_BAT}"
  screen_line ""
  if [ "$WATCH" -eq 1 ]; then
    screen_line "${DIM}Mode pantau aktif (interval ${INTERVAL}s). Tekan Ctrl+C untuk berhenti.${RESET}"
  fi
}

log_snapshot() {
  # Simpan snapshot hasil cek (sekali per cek, bukan per frame animasi)
  if [ -z "$LOG_FILE" ]; then
    return 0
  fi
  {
    printf '%s
' "=== Termux Net Monitor ==="
    printf '%s
' "Waktu        : ${LAST_NOW}"
    printf '%s
' "Internet     : ${LAST_NET_STATUS} (${LAST_DETAIL})"
    printf '%s
' "IP Lokal     : ${LAST_IP}"
    printf '%s
' "Gateway      : ${LAST_GW}"
    printf '%s
' "RAM          : ${LAST_MEM}"
    printf '%s
' "Penyimpanan  : ${LAST_STORAGE}"
    printf '%s
' "Baterai      : ${LAST_BAT}"
    printf '%s
' ""
  } >> "$LOG_FILE"
}

check_once() {
  local now ping_ms http_code net_status net_detail ip gw mem storage bat
  local state color

  # Tampilkan banner "checking" di atas saat mode watch interaktif
  if [ "$WATCH" -eq 1 ] && [ "$NO_CLEAR" -eq 0 ] && [ -t 1 ]; then
    clear 2>/dev/null || printf '\033c'
    render_internet_banner "CHECKING" "Menghubungi ${PING_HOST} ..." "nolog"
    screen_line "${DIM}Memuat info sistem...${RESET}"
  fi

  now=$(get_time)
  ip=$(get_local_ip)
  gw=$(get_gateway)
  mem=$(get_mem_info)
  storage=$(get_storage_info)
  bat=$(get_battery_info)

  net_status="TERPUTUS"
  net_detail=""
  state="DOWN"
  color="$RED"

  if ping_ms=$(get_ping_ms); then
    net_status="TERHUBUNG"
    state="UP"
    color="$GREEN"
    net_detail="ping ${ping_ms} ms"
    if http_code=$(get_http_status); then
      net_detail="$net_detail, HTTP ${http_code}"
    else
      if have_cmd curl; then
        net_detail="$net_detail, HTTP gagal"
      else
        net_detail="$net_detail, HTTP cek skip (curl tidak ada)"
      fi
    fi
  else
    if http_code=$(get_http_status); then
      net_status="TERHUBUNG (HTTP saja)"
      state="UP"
      color="$YELLOW"
      net_detail="ping gagal, HTTP ${http_code}"
    else
      net_status="TERPUTUS"
      state="DOWN"
      color="$RED"
      if have_cmd curl; then
        net_detail="ping gagal, HTTP gagal"
      else
        net_detail="ping gagal (curl tidak ada untuk fallback)"
      fi
    fi
  fi

  # Notifikasi saat perubahan status
  if [ -n "$LAST_STATE" ] && [ "$state" != "$LAST_STATE" ]; then
    if [ "$state" = "UP" ]; then
      send_notification "Internet Terhubung" "Koneksi kembali aktif ($net_detail)"
    else
      send_notification "Internet Terputus" "Koneksi internet terputus ($net_detail)"
    fi
  fi
  LAST_STATE="$state"
  LAST_DETAIL="$net_detail"
  LAST_NET_STATUS="$net_status"
  LAST_COLOR="$color"
  LAST_NOW="$now"
  LAST_IP="$ip"
  LAST_GW="$gw"
  LAST_MEM="$mem"
  LAST_STORAGE="$storage"
  LAST_BAT="$bat"

  render_dashboard "$state" "$net_detail" "log"
  log_snapshot
}

# ---------- Main ----------
if [ -n "$LOG_FILE" ]; then
  log_dir=$(dirname "$LOG_FILE")
  if [ -n "$log_dir" ] && [ "$log_dir" != "." ]; then
    mkdir -p "$log_dir" 2>/dev/null || true
  fi
  printf '=== Log mulai: %s ===\n' "$(get_time)" >> "$LOG_FILE"
fi

if [ "$WATCH" -eq 1 ]; then
  trap 'echo; echo "Dihentikan."; exit 0' INT TERM
  while true; do
    check_once
    # Animasi selama jeda interval: refresh banner di bagian atas
    if [ "$NO_CLEAR" -eq 0 ] && [ -t 1 ]; then
      remaining=$INTERVAL
      while [ "$remaining" -gt 0 ]; do
        sleep 1
        remaining=$((remaining - 1))
        # redraw dashboard agar banner internet (paling atas) terlihat animasi
        render_dashboard "${LAST_STATE:-DOWN}" "${LAST_DETAIL:-menunggu cek berikutnya}" "nolog"
      done
    else
      sleep "$INTERVAL"
    fi
  done
else
  check_once
fi
