@echo off
chcp 65001 >nul
title JARVIS HoloDesk
setlocal EnableExtensions
cd /d "%~dp0"

set "PORT=8090"
set "HOST=0.0.0.0"
set "URL=http://localhost:%PORT%/index.html"

if not exist "index.html" (
  echo [오류] index.html 파일을 찾을 수 없습니다. 이 배치 파일을 index.html과 같은 폴더에 두세요.
  pause
  exit /b 1
)

call :detect_lan_ip

rem --- 이미 실행 중인 서버가 있으면 브라우저만 엽니다 ---
netstat -an | findstr /C:":%PORT% " | findstr /C:"LISTENING" >nul 2>&1
if not errorlevel 1 goto :open_only

rem --- Python 찾기 (py -3 -> python -> python3) ---
set "PY_CMD="
py -3 --version >nul 2>&1
if not errorlevel 1 (
  set "PY_CMD=py -3"
  goto :have_python
)
python --version >nul 2>&1
if not errorlevel 1 (
  set "PY_CMD=python"
  goto :have_python
)
python3 --version >nul 2>&1
if not errorlevel 1 (
  set "PY_CMD=python3"
  goto :have_python
)

echo ============================================================
echo  [오류] Python 3를 찾을 수 없습니다.
echo ============================================================
echo.
echo  JARVIS HoloDesk는 로컬 정적 파일 서버가 필요합니다.
echo  1^) https://www.python.org/downloads/ 에서 Python 3를 설치하세요.
echo  2^) 설치 화면에서 "Add python.exe to PATH"를 꼭 체크하세요.
echo  3^) 설치 후 이 파일을 다시 더블클릭하세요.
echo.
pause
exit /b 1

:have_python
echo J.A.R.V.I.S. HoloDesk 서버를 시작합니다... (%PY_CMD%)
echo   바인드: %HOST%:%PORT% - 같은 와이파이의 폰·패드에서도 접속할 수 있게 엽니다.
rem --- 최소화된 창(백그라운드)으로 로컬 서버 실행 (0.0.0.0 = 모든 인터페이스) ---
start "JARVIS HoloDesk Server - close this window to stop" /min cmd /c "%PY_CMD% -m http.server %PORT% --bind %HOST%"
ping -n 3 127.0.0.1 >nul
goto :open

:open_only
echo 이미 http://localhost:%PORT% 에서 HoloDesk 서버가 실행 중입니다.
echo   (기존 서버가 127.0.0.1 전용이라면 폰에서 안 열릴 수 있어요. 그때는 서버 창을 닫고 이 파일을 다시 실행하세요.)

:open
start "" "%URL%"
echo.
echo ============================================================
echo.
echo    핸드폰·패드 크롬에서 접속: http://%SHOW_IP%:%PORT%
echo.
echo    PC 브라우저에서 접속:      %URL%
echo.
echo ============================================================
echo.
if not defined PC_IP (
  echo   ^(PC의 사설 IP를 자동으로 찾지 못했어요. 명령 프롬프트에서 ipconfig 로 "IPv4 주소"를 확인하세요^)
  echo.
)
echo  · 폰·패드가 PC와 같은 와이파이(같은 공유기)에 연결돼 있어야 합니다.
echo  · [Windows 방화벽] 처음 실행 때 "Windows Defender 방화벽이 Python 통신을 차단했습니다" 창이 뜨면
echo    "개인 네트워크"를 허용하세요. 창이 안 떴다면 관리자 PowerShell에서 한 번만 실행하세요:
echo    New-NetFirewallRule -DisplayName "JARVIS HoloDesk 8090" -Direction Inbound -LocalPort %PORT% -Protocol TCP -Action Allow
echo  · [폰 카메라·마이크] Android Chrome은 http 주소에서 카메라를 막습니다. 폰 크롬에서
echo    chrome://flags/#unsafely-treat-insecure-origin-as-secure → http://%SHOW_IP%:%PORT% 추가 → Enabled → Relaunch
echo    ^(터치 3D 뷰어는 설정 없이 바로 되고, 앱 설치는 대부분 바로 됩니다 — README 13번 참고^)
echo.
echo  - 이 창은 닫아도 됩니다. 서버는 최소화된 "JARVIS HoloDesk Server" 창에서 계속 실행됩니다.
echo  - 서버를 멈추려면 작업 표시줄의 해당 창을 닫으세요.
echo  - Chrome 또는 Edge를 권장합니다. 카메라·마이크 권한 요청 시 "허용"을 선택하세요.
timeout /t 8 /nobreak >nul
endlocal
exit /b 0

rem ============================================================
rem  서브루틴 — LAN IP 탐지 / 배너
rem ============================================================
:detect_lan_ip
set "PC_IP="
set "SHOW_IP=PC_IP"
set "IP_TMP=%TEMP%\jarvis_holodesk_ip.txt"
rem 1) PowerShell: 활성 어댑터 중 우선순위(Metric)가 가장 높은 사설 IPv4
powershell -NoProfile -Command "(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and $_.AddressState -eq 'Preferred' -and $_.InterfaceAlias -notmatch 'Loopback|vEthernet|WSL' } | Sort-Object InterfaceMetric | Select-Object -First 1 -ExpandProperty IPAddress)" > "%IP_TMP%" 2>nul
if exist "%IP_TMP%" (
  set /p PC_IP=<"%IP_TMP%"
  del "%IP_TMP%" >nul 2>nul
)
if defined PC_IP set "PC_IP=%PC_IP: =%"
if defined PC_IP goto :detect_done
rem 2) ipconfig 대체 경로 (PowerShell을 못 쓸 때)
for /f "tokens=2 delims=:" %%A in ('ipconfig ^| findstr /r /c:"IPv4.*:"') do (
  if not defined PC_IP (
    set "cand=%%A"
    call :pick_ip
  )
)
:detect_done
if defined PC_IP set "SHOW_IP=%PC_IP%"
goto :eof

:pick_ip
set "cand=%cand: =%"
if "%cand%"=="" goto :eof
if "%cand:~0,4%"=="127." goto :eof
if "%cand:~0,8%"=="169.254." goto :eof
set "PC_IP=%cand%"
goto :eof
