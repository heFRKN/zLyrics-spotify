@echo off
title zLyrics + Spotifast
cd /d "%~dp0"

where cargo >nul 2>nul
if errorlevel 1 (
    echo Rust / Cargo bulunamadi. Rustup kuruluyor...
    winget install -e --id Rustlang.Rustup --accept-source-agreements --accept-package-agreements
    echo.
    echo Lutfen bu pencereyi kapatip yeniden acin.
    pause
    exit /b 1
)

if not exist "spotifast\Cargo.toml" (
    echo spotifast klasoru bulunamadi. Repo klonlaniyor...
    git clone --depth 1 https://github.com/heFRKN/zLyrics-spotify.git zLyrics-spotifast
    cd zLyrics-spotifast\spotifast
) else (
    cd spotifast
)

echo zLyrics + Spotifast derlenip baslatiliyor...
cargo run --release
pause
