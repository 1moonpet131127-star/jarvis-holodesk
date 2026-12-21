#!/usr/bin/env bash
# ============================================================================
#  J.A.R.V.I.S. HoloDesk — 로컬 실행 스크립트 (WSL / Linux / macOS)
#  사용법:  bash start_jarvis_holodesk.sh        (서버 시작 + 브라우저 열기 + 폰 접속 주소 안내)
#          bash start_jarvis_holodesk.sh stop   (서버 중지)
#  환경변수 PORT 로 포트를 바꿀 수 있습니다 (기본 8090).
#  서버는 0.0.0.0 에 바인드되어 같은 와이파이의 핸드폰·태블릿에서도 접속할 수 있습니다.
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${PORT:-8090}"
HOST="0.0.0.0"          # 같은 와이파이의 폰·패드에서 접속 가능하도록 모든 인터페이스에 열기
CHECK_HOST="127.0.0.1"  # 로컬 상태 확인용
URL="http://localhost:${PORT}/index.html"
PID_FILE="${SCRIPT_DIR}/.holodesk_server.pid"
LOG_FILE="${SCRIPT_DIR}/.holodesk_server.log"

find_python() {
  for cand in python3 python; do
    if command -v "$cand" >/dev/null 2>&1 && "$cand" -c 'import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)' >/dev/null 2>&1; then
      command -v "$cand"
      return 0
    fi
  done
  return 1
}

is_wsl() {
  grep -qi microsoft /proc/version 2>/dev/null
}

valid_lan_ip() {
  local ip="${1:-}"
  [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  case "$ip" in
    127.*|0.0.0.0|169.254.*|255.*) return 1 ;;
  esac
  return 0
}

# 현재 PC(또는 WSL이면 Windows 호스트)의 사설 LAN IP 자동 탐지
detect_lan_ip() {
  local ip="" line
  local -a cands=()

  if is_wsl; then
    # WSL: 폰이 접근해야 하는 주소는 Windows(호스트)의 LAN IP (WSL 내부 172.x 는 폰에서 닿지 않음)
    if command -v powershell.exe >/dev/null 2>&1; then
      while IFS= read -r ip; do
        ip="$(printf '%s' "$ip" | tr -d '\r ')"
        if valid_lan_ip "$ip"; then echo "$ip"; return 0; fi
      done < <(powershell.exe -NoProfile -Command "(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { \$_.IPAddress -notlike '127.*' -and \$_.IPAddress -notlike '169.254.*' -and \$_.AddressState -eq 'Preferred' -and \$_.InterfaceAlias -notmatch 'Loopback|WSL|vEthernet' } | Sort-Object InterfaceMetric | Select-Object -ExpandProperty IPAddress)" 2>/dev/null || true)
    fi
    if command -v ipconfig.exe >/dev/null 2>&1; then
      while IFS= read -r line; do
        line="${line//$'\r'/}"
        if [[ "$line" == *IPv4* ]]; then
          ip="${line##*:}"; ip="${ip// /}"
          valid_lan_ip "$ip" && cands+=("$ip")
        fi
      done < <(ipconfig.exe 2>/dev/null || true)
      # 가정용 공유기에서 흔한 192.168.x.x 를 먼저
      for ip in "${cands[@]:-}"; do
        if [[ "$ip" == 192.168.* ]]; then echo "$ip"; return 0; fi
      done
      for ip in "${cands[@]:-}"; do
        if valid_lan_ip "$ip"; then echo "$ip"; return 0; fi
      done
    fi
  fi

  # Linux / macOS 공통: 기본 라우트의 src 주소
  if command -v ip >/dev/null 2>&1; then
    ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || true)"
    if valid_lan_ip "$ip"; then echo "$ip"; return 0; fi
  fi
  # Linux: hostname -I (첫 번째 유효 주소)
  if command -v hostname >/dev/null 2>&1; then
    for ip in $(hostname -I 2>/dev/null || true); do
      if valid_lan_ip "$ip"; then echo "$ip"; return 0; fi
    done
  fi
  # macOS: ipconfig getifaddr
  if command -v ipconfig >/dev/null 2>&1; then
    for iface in en0 en1 en2; do
      ip="$(ipconfig getifaddr "$iface" 2>/dev/null || true)"
      if valid_lan_ip "$ip"; then echo "$ip"; return 0; fi
    done
  fi
  echo ""
  return 1
}

print_phone_banner() {
  local ip="${1:-}"
  local shown_ip="${ip:-<PC_IP>}"
  echo ""
  echo "============================================================"
  echo ""
  echo "   핸드폰·패드 크롬에서 접속: http://${shown_ip}:${PORT}"
  echo ""
  echo "   PC 브라우저에서 접속:      ${URL}"
  echo ""
  echo "============================================================"
  if [[ -z "$ip" ]]; then
    echo "  (PC의 사설 IP를 자동으로 찾지 못했어요 — Windows: ipconfig / Linux: ip addr 로 확인하세요)"
  fi
  echo "  · 폰·패드가 PC와 같은 와이파이(같은 공유기)에 연결돼 있어야 합니다."
  echo "  · [Windows 방화벽] 처음 실행 때 'Windows Defender 방화벽이 Python 통신을 차단했습니다' 창이 뜨면 '개인 네트워크'를 허용하세요."
  echo "      창이 안 떴다면 관리자 PowerShell에서: New-NetFirewallRule -DisplayName \"JARVIS HoloDesk 8090\" -Direction Inbound -LocalPort ${PORT} -Protocol TCP -Action Allow"
  echo "  · [폰 카메라·마이크] Android Chrome은 http 주소에서 카메라를 막습니다. 폰 크롬에서"
  echo "      chrome://flags/#unsafely-treat-insecure-origin-as-secure → http://${shown_ip}:${PORT} 추가 → Enabled → Relaunch"
  echo "      (터치 3D 뷰어는 설정 없이 바로 되고, 앱 설치는 대부분 바로 됩니다 — README 13번 참고)"
  echo ""
}

is_serving() {
  local py="$1"
  if command -v curl >/dev/null 2>&1; then
    curl -fsS -o /dev/null --max-time 1 "http://${CHECK_HOST}:${PORT}/index.html" 2>/dev/null
  else
    "$py" - "$CHECK_HOST" "$PORT" <<'PY' 2>/dev/null
import socket, sys
s = socket.socket()
s.settimeout(1)
try:
    s.connect((sys.argv[1], int(sys.argv[2])))
    sys.exit(0)
except Exception:
    sys.exit(1)
finally:
    s.close()
PY
  fi
}

open_browser() {
  if is_wsl; then
    # WSL — Windows 쪽 기본 브라우저로 열기
    if command -v wslview >/dev/null 2>&1; then
      wslview "$URL" >/dev/null 2>&1 &
    elif command -v powershell.exe >/dev/null 2>&1; then
      powershell.exe -NoProfile -Command "Start-Process '$URL'" >/dev/null 2>&1 &
    elif command -v cmd.exe >/dev/null 2>&1; then
      cmd.exe /c start "" "$URL" >/dev/null 2>&1 &
    else
      echo "  브라우저를 자동으로 열지 못했어요. Windows 브라우저에서 직접 열어 주세요: $URL"
    fi
  elif command -v open >/dev/null 2>&1; then
    open "$URL" >/dev/null 2>&1 &        # macOS
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$URL" >/dev/null 2>&1 &    # Linux 데스크톱
  else
    echo "  브라우저를 자동으로 열지 못했어요. 직접 열어 주세요: $URL"
  fi
}

# ---------- stop 모드 ----------
if [[ "${1:-}" == "stop" ]]; then
  if [[ -f "$PID_FILE" ]]; then
    PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
      kill "$PID" 2>/dev/null || true
      echo "HoloDesk 서버를 중지했습니다 (PID ${PID})."
    else
      echo "실행 중인 HoloDesk 서버가 없습니다."
    fi
    rm -f "$PID_FILE"
  else
    echo "PID 파일이 없습니다. 실행 중인 서버가 없다면 그대로 두어도 됩니다."
  fi
  exit 0
fi

if [[ ! -f "${SCRIPT_DIR}/index.html" ]]; then
  echo "[오류] index.html을 찾을 수 없습니다: ${SCRIPT_DIR}"
  exit 1
fi

PY_BIN="$(find_python || true)"
if [[ -z "$PY_BIN" ]]; then
  echo "[오류] Python 3를 찾을 수 없습니다."
  echo "  Ubuntu/WSL: sudo apt update && sudo apt install -y python3"
  echo "  macOS:      brew install python3  (또는 https://www.python.org/downloads/)"
  exit 1
fi

LAN_IP="$(detect_lan_ip || true)"

if is_serving "$PY_BIN"; then
  echo "이미 http://localhost:${PORT} 에서 HoloDesk 서버가 실행 중입니다."
  print_phone_banner "$LAN_IP"
  if [[ -n "$LAN_IP" ]] && ! is_wsl && command -v curl >/dev/null 2>&1; then
    if ! curl -fsS -o /dev/null --max-time 2 "http://${LAN_IP}:${PORT}/index.html" 2>/dev/null; then
      echo "  [참고] 기존 서버가 127.0.0.1(로컬 전용)에만 열려 있을 수 있어요. 폰에서 열리지 않으면"
      echo "         'bash \"${SCRIPT_DIR}/$(basename "${BASH_SOURCE[0]}")\" stop' 후 다시 실행해 주세요."
      echo ""
    fi
  fi
  open_browser
  echo "  주소: ${URL}"
  exit 0
fi

echo "J.A.R.V.I.S. HoloDesk 서버를 시작합니다… (${SCRIPT_DIR})"
echo "  바인드: ${HOST}:${PORT} (같은 와이파이의 폰·패드 접속 허용)"
nohup "$PY_BIN" -m http.server "$PORT" --bind "$HOST" --directory "$SCRIPT_DIR" >"$LOG_FILE" 2>&1 &
SERVER_PID=$!
echo "$SERVER_PID" > "$PID_FILE"
disown "$SERVER_PID" 2>/dev/null || true

ok=0
for _ in $(seq 1 24); do
  if is_serving "$PY_BIN"; then ok=1; break; fi
  sleep 0.25
done
if [[ "$ok" -ne 1 ]]; then
  echo "[오류] 서버가 응답하지 않습니다. 로그를 확인하세요: $LOG_FILE"
  tail -n 20 "$LOG_FILE" 2>/dev/null || true
  exit 1
fi

echo "  서버 실행 중 (PID ${SERVER_PID}) → ${URL}"
echo "  중지하려면: bash \"${SCRIPT_DIR}/$(basename "${BASH_SOURCE[0]}")\" stop"
print_phone_banner "$LAN_IP"
open_browser
echo "브라우저가 자동으로 열리지 않으면 위 주소를 Chrome/Edge에 붙여넣으세요."
echo "  (Chrome·Edge 권장 — 카메라·마이크 권한을 '허용'으로 선택하세요)"
