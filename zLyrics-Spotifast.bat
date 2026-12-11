@echo off
title zLyrics + Spotifast
cd /d "%~dp0"

if exist "zLyrics-Spotifast.exe" (
    for %%A in ("zLyrics-Spotifast.exe") do if %%~zA LSS 100000 del /f /q "zLyrics-Spotifast.exe"
)

if exist "zLyrics-Spotifast.exe" (
    start "" "zLyrics-Spotifast.exe"
    exit /b 0
)

echo.
echo   zLyrics + Spotifast indiriliyor...
echo.
curl -f -L -# -o "zLyrics-Spotifast.exe" "https://github.com/heFRKN/zLyrics-spotify/releases/latest/download/zLyrics-Spotifast.exe"

if errorlevel 1 (
    del /f /q "zLyrics-Spotifast.exe" 2>nul
    echo.
    echo   Indirme basarisiz oldu. Lutfen internet baglantinizi kontrol edin
    echo   veya GitHub Actions derlemesinin tamamlanmasini bekleyin.
    pause
    exit /b 1
)

echo.
echo   Baslatiliyor...
start "" "zLyrics-Spotifast.exe"
