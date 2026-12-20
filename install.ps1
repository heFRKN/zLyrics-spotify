# zLyrics kurulum / installer  (Windows, Spotify masaüstü / desktop)
#
#   iwr -useb https://raw.githubusercontent.com/heFRKN/zLyrics-spotify/main/install.ps1 | iex
#   ya da / or: sürüm zip'indeki install.cmd'ye çift tıklayın / double-click install.cmd from the release zip
#
# Yaptıkları / What it does:
#   1. Spotify'ın spotify.com sürümü kurulu mu kontrol eder (Microsoft Store sürümü desteklenmez)
#   2. Spicetify yoksa resmi son sürümünü kurar (github.com/spicetify/cli)
#   3. zLyrics eklentisini ve temasını kurar, uygular (Spotify bir kez yeniden başlar)
#   4. Küçük bir koruyucu ekler: Spotify güncellenip temayı silince kendiliğinden yeniden uygular
#      Adds a small guard that re-applies the theme when a Spotify update removes it
#   5. İsteğe bağlı: köşe programını kaynak koddan (ZLyricsCorners.cs) derler ve başlangıca ekler
#
# İndirilen her zLyrics dosyası aşağıdaki SHA-256 özetleriyle doğrulanır; tutmazsa hiçbir şey kurulmaz.
# Yönetici izni gerekmez. Hiçbir yere veri gönderilmez.
# Every downloaded file is verified with the SHA-256 hashes below. No admin rights needed. Nothing is sent anywhere.

# <surum>
$Version = '1.2.1'
$Hashes = @{
    'zlyrics.js' = '161952B1D303030AA0CB7B604B8F8FB3536D98A63AA56C022D8BD040B87A2A19'
    'user.css' = '8DADDF7262310CF1A1BDC28FA5E913B8D79035CAD9501FB40084AA03528F00E3'
    'color.ini' = '8626EC031CFD932C8BB310BB9B32F50E39475EB8453D8A9B568E0272065E04FD'
    'ZLyricsCorners.cs' = '43577D231FAAF5BEB261C3CA678EFE8EE0E6EBC55E6F10D70800DB741891EBF4'
}
# </surum>
$Here = if ($PSScriptRoot) { $PSScriptRoot } else { $null }

# Her şey bir blok içinde: "iwr | iex" ile çalışınca değişkenler kullanıcının penceresinde kalmasın
& {
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Windows PowerShell'de ilerleme çubuğu indirmeyi çok yavaşlatır
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$Base = "https://github.com/heFRKN/zLyrics-spotify/releases/download/v$Version"

function Say($t, $c = 'Gray') { Write-Host $t -ForegroundColor $c }
function Step($t) { Write-Host "`n> $t" -ForegroundColor Magenta }
# exit yerine throw: "iwr | iex" ile çalışırken PowerShell penceresini kapatmasın
function Fail($t) { Write-Host "`n  $t`n" -ForegroundColor Red; throw 'zLyrics: kurulum durduruldu / install aborted' }
# Spicetify uyarıları stderr'e yazar; Windows PowerShell bunu katı modda hata sayıp betiği durdurur.
# --bypass-admin: yönetici penceresinde Spicetify bu bayrak olmadan hiçbir komutu çalıştırmaz.
function Spice { $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; & $Sp --bypass-admin @args *> $null; $code = $LASTEXITCODE; $ErrorActionPreference = $old; return $code }

# Dosya kaynağı: betiğin yanı (sürüm zip'i), depo (geliştirme) ya da GitHub sürümü (indirilir, doğrulanır)
$RepoPath = @{ 'zlyrics.js' = 'spicetify\dist\zlyrics.js'; 'user.css' = 'spicetify\dist\theme\user.css'; 'color.ini' = 'spicetify\dist\theme\color.ini'; 'ZLyricsCorners.cs' = 'spicetify\corners\ZLyricsCorners.cs' }
function Get-File($name, $dest) {
    if ($Here -and (Test-Path (Join-Path $Here $name))) { Copy-Item (Join-Path $Here $name) $dest -Force }
    elseif ($Here -and (Test-Path (Join-Path $Here $RepoPath[$name]))) { Copy-Item (Join-Path $Here $RepoPath[$name]) $dest -Force; return }
    else { Invoke-WebRequest "$Base/$name" -OutFile $dest -UseBasicParsing }
    if ($Hashes.Count -gt 0 -and (Get-FileHash $dest -Algorithm SHA256).Hash -ne $Hashes[$name]) {
        Remove-Item $dest -Force
        Fail "Doğrulama başarısız / verification failed: $name"
    }
}

Say "`n  zLyrics $Version`n" 'White'

# 1. Spotify
Step 'Spotify'
$store = $null
try { $store = Get-AppxPackage -Name 'SpotifyAB.SpotifyMusic' -ErrorAction SilentlyContinue } catch { }   # PowerShell 7'de Appx modülü yüklenemeyebilir
if ($store) {
    Fail "Spotify Microsoft Store sürümü desteklenmiyor / Microsoft Store version is not supported.`n  Kaldırıp şuradan kurun / uninstall it and install from: https://www.spotify.com/download"
}
$SpotifyExe = "$env:APPDATA\Spotify\Spotify.exe"
if (-not (Test-Path $SpotifyExe)) {
    Fail "Spotify bulunamadı / Spotify not found.`n  Şuradan kurun / install it from: https://www.spotify.com/download"
}
# Spicetify, Spotify'ın ayar dosyasına ihtiyaç duyar; Spotify hiç açılmadıysa bir kez açıp oluşmasını bekle
if (-not (Test-Path "$env:APPDATA\Spotify\prefs")) {
    Say 'Spotify ilk kez açılıyor / opening Spotify once...'
    Start-Process $SpotifyExe
    for ($i = 0; $i -lt 60 -and -not (Test-Path "$env:APPDATA\Spotify\prefs"); $i++) { Start-Sleep 1 }
    if (-not (Test-Path "$env:APPDATA\Spotify\prefs")) { Fail "Spotify'ı açıp giriş yapın, sonra tekrar deneyin / open Spotify, log in, then run this again." }
}
Say 'OK' 'Green'

# 2. Spicetify
Step 'Spicetify'
$SpDir = "$env:LOCALAPPDATA\spicetify"
$Sp = "$SpDir\spicetify.exe"
if (-not (Test-Path $Sp)) {
    Say 'Kuruluyor / installing...'
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $rel = Invoke-RestMethod 'https://api.github.com/repos/spicetify/cli/releases/latest' -UseBasicParsing
    $asset = $rel.assets | Where-Object { $_.name -like "*windows-$arch.zip" } | Select-Object -First 1
    if (-not $asset) { Fail 'Spicetify sürümü bulunamadı / Spicetify release not found. https://spicetify.app' }
    $zip = Join-Path $env:TEMP "spicetify-$([guid]::NewGuid()).zip"
    Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing
    if ($asset.digest -match '^sha256:(.+)$' -and (Get-FileHash $zip -Algorithm SHA256).Hash -ne $Matches[1].ToUpper()) {
        Remove-Item $zip -Force
        Fail 'Spicetify indirmesi doğrulanamadı / Spicetify download failed verification.'
    }
    New-Item -ItemType Directory -Force $SpDir | Out-Null
    Expand-Archive $zip -DestinationPath $SpDir -Force
    Remove-Item $zip -Force
    $p = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($p -notlike "*$SpDir*") { [Environment]::SetEnvironmentVariable('Path', "$p;$SpDir", 'User') }
    [void](Spice config)   # varsayılan ayar dosyasını oluşturur
}
Say "Spicetify $(& $Sp --version)" 'Green'
$SpUser = "$(& $Sp --bypass-admin path userdata)".Trim()
if ($LASTEXITCODE -ne 0 -or -not $SpUser) { Fail "Spicetify klasörü bulunamadı / Spicetify folder not found.`n  $SpUser" }

# 3. zLyrics
Step 'zLyrics'
Get-Process zlyrics-koruyucu -ErrorAction SilentlyContinue | Stop-Process -Force   # kurulumla çakışmasın
New-Item -ItemType Directory -Force "$SpUser\Extensions", "$SpUser\Themes\zlyrics" | Out-Null
Get-File 'zlyrics.js' "$SpUser\Extensions\zlyrics.js"
Get-File 'user.css' "$SpUser\Themes\zlyrics\user.css"
Get-File 'color.ini' "$SpUser\Themes\zlyrics\color.ini"
[void](Spice config extensions zlyrics.js current_theme zlyrics color_scheme zlyrics inject_css 1 replace_colors 1 check_spicetify_update 0)
Say 'Spotify yamalanıyor, yeniden başlayacak / patching Spotify, it will restart...'
# ilk kurulum: yedek + uygula · yeniden kurulum: uygula · Spotify güncellendiyse: eski yedeği yenile + uygula
if ((Spice backup apply -q) -ne 0 -and (Spice apply -q) -ne 0 -and (Spice restore backup apply -q) -ne 0) {
    Fail 'Spicetify uygulanamadı / could not apply. Spotify''ı kapatıp tekrar deneyin / close Spotify and try again.'
}
Say 'OK' 'Green'

# C# derleyicisi Windows'la gelir; küçük programlar kaynak koddan bu bilgisayarda derlenir
$csc = Get-ChildItem "$env:WINDIR\Microsoft.NET\Framework64\v4*\csc.exe", "$env:WINDIR\Microsoft.NET\Framework\v4*\csc.exe" -ErrorAction SilentlyContinue | Select-Object -First 1

# 4. Güncelleme koruyucusu
Step 'Güncelleme koruyucusu / update guard'
$GuardSource = @'
// zLyrics koruyucusu: Spotify güncellenince silinen temayı Spicetify ile yeniden uygular.
// 3 sn'de bir tek bir dosyanın varlığına bakar (xpui.spa: yalnızca yamasız Spotify'da bulunur).
// Yalnızca Spotify sürümü, Spicetify yedeğinin sürümünden farklıysa çalışır; elle yapılan
// "spicetify restore" geri alınmaz. Kullanım: zlyrics-koruyucu.exe <spicetify ayar klasörü>
using System;
using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using System.Threading;

static class ZLyricsGuard
{
    static readonly string Spotify = Path.Combine(Environment.GetEnvironmentVariable("APPDATA"), "Spotify");
    static readonly string Spa = Path.Combine(Spotify, "Apps", "xpui.spa");
    static readonly string Cli = Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA"), "spicetify", "spicetify.exe");
    static string config;

    static void Main(string[] args)
    {
        bool created;
        using (var mutex = new Mutex(true, "zLyricsGuard", out created))
        {
            if (!created || args.Length == 0) return;
            config = Path.Combine(args[0], "config-xpui.ini");
            string last = "", failed = "";
            int stable = 0;
            while (true)
            {
                Thread.Sleep(3000);
                try
                {
                    string version = File.Exists(Spa) ? UpdatedVersion() : null;
                    if (version == null || version == failed) { stable = 0; continue; }
                    // güncelleme dosyaları yazmayı bitirsin: 4 kontrol boyunca değişmemeli
                    var f = new FileInfo(Spa);
                    string sig = version + f.Length + "/" + f.LastWriteTimeUtc.Ticks;
                    stable = sig == last ? stable + 1 : 0;
                    last = sig;
                    if (stable < 4 || Process.GetProcessesByName("spicetify").Length > 0) continue;
                    stable = 0;
                    bool ok = Reapply();
                    Log(version + (ok ? " uygulandı / applied" : " uygulanamadı / failed"));
                    if (!ok) failed = version; // aynı sürümde durmadan denenmez (sonraki oturumda bir daha)
                }
                catch { stable = 0; }
            }
        }
    }

    // Spotify son yamadan sonra güncellendiyse yeni sürümü, değilse null
    static string UpdatedVersion()
    {
        string ini = File.ReadAllText(config);
        if (!ini.Contains("zlyrics")) return null;
        var backup = Regex.Match(ini, @"\[Backup\][^\[]*?^version[ \t]*=[ \t]*(\S+)", RegexOptions.Multiline);
        var now = Regex.Match(File.ReadAllText(Path.Combine(Spotify, "prefs")), "app\\.last-launched-version=\"([^\"]+)\"");
        if (!backup.Success || !now.Success || backup.Groups[1].Value == now.Groups[1].Value) return null;
        // yeni Spotify bir kez açılmış olmalı: Spicetify sürümü prefs dosyasından okur
        string exe = FileVersionInfo.GetVersionInfo(Path.Combine(Spotify, "Spotify.exe")).FileVersion;
        return !string.IsNullOrEmpty(exe) && now.Groups[1].Value.StartsWith(exe + ".") ? now.Groups[1].Value : null;
    }

    static bool Reapply()
    {
        if (Try()) return true;
        Run("update"); // eski Spicetify yeni Spotify'ı tanımıyor olabilir
        return Try();
    }

    static bool Try()
    {
        return Run("backup apply") || Run("apply") || Run("restore backup apply");
    }

    static bool Run(string command)
    {
        var info = new ProcessStartInfo(Cli, "--bypass-admin -q " + command);
        info.UseShellExecute = false; info.CreateNoWindow = true; info.RedirectStandardInput = true;
        using (var p = Process.Start(info))
        {
            p.StandardInput.Close();
            if (!p.WaitForExit(300000)) { try { p.Kill(); } catch { } return false; }
            return p.ExitCode == 0 && !File.Exists(Spa);
        }
    }

    static void Log(string text)
    {
        try { File.AppendAllText(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "guard.log"), DateTime.Now.ToString("s") + " " + text + "\r\n"); }
        catch { }
    }
}
'@
$gd = "$env:LOCALAPPDATA\zlyrics\guard"
$guard = "$gd\zlyrics-koruyucu.exe"
if ($csc) {
    New-Item -ItemType Directory -Force $gd | Out-Null
    [IO.File]::WriteAllText("$gd\ZLyricsGuard.cs", $GuardSource, (New-Object Text.UTF8Encoding $true))
    & $csc.FullName /nologo /optimize /target:winexe /out:"$guard" "$gd\ZLyricsGuard.cs" | Out-Null
}
if (-not $csc -or $LASTEXITCODE -ne 0 -or -not (Test-Path $guard)) {
    Say 'Koruyucu derlenemedi, atlandı: Spotify güncellenince kurulumu tekrar çalıştırın.' 'Yellow'
    Say 'Could not compile, skipped: run this installer again after a Spotify update.' 'Yellow'
} else {
    $lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'zlyrics-spotify-koruyucu.lnk'
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = $guard; $sc.Arguments = "`"$SpUser`""; $sc.WorkingDirectory = $gd; $sc.Description = 'zLyrics: Spotify güncellenince temayı yeniden uygular'; $sc.Save()
    Start-Process $lnk
    Say 'OK' 'Green'
}

# 5. Köşeler (isteğe bağlı)
Step 'Pencere köşeleri / window corners (isteğe bağlı / optional)'
Say 'Spotify penceresini yuvarlatan küçük program; boştayken işlemci kullanmaz. Kaynak koddan derlenir.'
Say 'Small program that rounds the Spotify window; idle when nothing changes. Compiled from source.'
$ans = if ($env:ZLYRICS_CORNERS) { $env:ZLYRICS_CORNERS } else { Read-Host 'Kurulsun mu? / Install? (e/y = evet/yes, h/n = hayır/no)' }
if ($ans -match '^(e|y)') {
    if (-not $csc) {
        Say '.NET Framework derleyicisi yok, atlandı / compiler not found, skipped.' 'Yellow'
    } else {
        $cd = "$env:LOCALAPPDATA\zlyrics\corners"
        New-Item -ItemType Directory -Force $cd | Out-Null
        Get-Process zlyrics-koseler -ErrorAction SilentlyContinue | Stop-Process -Force
        Get-File 'ZLyricsCorners.cs' "$cd\ZLyricsCorners.cs"
        & $csc.FullName /nologo /optimize /target:winexe /out:"$cd\zlyrics-koseler.exe" "$cd\ZLyricsCorners.cs" | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$cd\zlyrics-koseler.exe")) {
            Say 'Köşe programı derlenemedi, atlandı (tema yine çalışır) / could not compile, skipped (the theme still works).' 'Yellow'
        } else {
            $lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'zlyrics-spotify-koseler.lnk'
            $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
            $sc.TargetPath = "$cd\zlyrics-koseler.exe"; $sc.WorkingDirectory = $cd; $sc.Description = 'zLyrics: Spotify pencere köşeleri'; $sc.Save()
            Start-Process "$cd\zlyrics-koseler.exe"
            Say 'OK' 'Green'
        }
    }
} else {
    Say 'Atlandı / skipped.'
}

Say "`n  Bitti! Spotify'da mikrofon (Şarkı sözleri) butonuna basın. Ayarlar: sol üstteki palet düğmesi."
Say "  Done! Press the lyrics (mic) button in Spotify. Settings: the palette button, top left.`n" 'White'
}
