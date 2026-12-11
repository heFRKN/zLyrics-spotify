@echo off
title zLyrics + Spotifast
cd /d "%~dp0"

if exist "zLyrics-Spotifast.exe" (
    start "" "zLyrics-Spotifast.exe"
    exit /b 0
)

echo.
echo   zLyrics + Spotifast indiriliyor...
echo.
curl -L -# -o "zLyrics-Spotifast.exe" "https://github.com/heFRKN/zLyrics-spotify/releases/latest/download/zLyrics-Spotifast.exe"

if not exist "zLyrics-Spotifast.exe" (
    echo.
    echo   Indirme basarisiz oldu. Lutfen internet baglantinizi kontrol edin.
    pause
    exit /b 1
)

echo.
echo   Baslatiliyor...
start "" "zLyrics-Spotifast.exe"
