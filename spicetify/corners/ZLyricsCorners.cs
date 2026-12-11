// zLyrics köşe izleyicisi: Spotify penceresinin köşelerini yuvarlatır.
//
// Yoklama yapmaz: Windows olay kancası (SetWinEventHook) yalnızca Spotify sürecine bağlanır ve sadece
// pencere taşınınca / boyutu değişince / öne gelince / küçültülüp açılınca uyanır. 5 sn'de bir yedek kontrol.
// Oyun oynarken Spotify'a dokunulmadığı sürece hiç çalışmaz.
//
// Yaptıkları (round.ps1 ile aynı mantık):
//  - pencereye yuvarlatılmış bölge (SetWindowRgn), boyut değişince yenilenir
//  - Windows'un kendi köşesi, kenar çizgisi, çerçeve çizimi ve Mica dolgusu kapatılır (köşede saydam kare kalmasın)
//  - Chromium'un gölge için yaptığı çerçeve genişletmesi sıfırlanır
//  - tam ekran / maximize olunca bölge kalkar, köşe Windows varsayılanına döner (kenar çizgisi kapalı kalır)
//  - ana pencere: Spotify'ın görünür en büyük penceresi (küçük yardımcı pencerelere takılmaz)
//  - 127.0.0.1:47391/radius?v=N -> yarıçap (zLyrics Stüdyo'daki kaydırıcı)
//  - bellek: Spotify ön planda DEĞİLKEN kullanılmayan belleğini Windows'a geri bırakır (EmptyWorkingSet).
//    Spotify'ın ayırdığı ~700 MB'ın ~500 MB'ı dokunulmayan soğuk sayfalar; bırakılınca yalnızca gerçekten
//    kullanılan kısım (~200 MB) geri gelir. Ön plandayken hiç dokunulmaz, yani kullanırken takılma olmaz.
//    Kapatmak için round.json: { "radius": 36, "trim": 0 }
//
// Derleme: csc /target:winexe /out:zlyrics-koseler.exe ZLyricsCorners.cs

using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

static class ZLyricsCorners
{
    // ── Win32
    delegate void WinEventProc(IntPtr hook, uint ev, IntPtr hwnd, int idObject, int idChild, uint thread, uint time);
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct MARGINS { public int L, R, T, B; }
    [StructLayout(LayoutKind.Sequential)] struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public int dwFlags; }
    [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x, y; }

    [DllImport("user32")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr hmod, WinEventProc proc, uint pid, uint tid, uint flags);
    [DllImport("user32")] static extern bool UnhookWinEvent(IntPtr h);
    [DllImport("user32")] static extern int GetMessage(out MSG m, IntPtr h, uint a, uint b);
    [DllImport("user32")] static extern bool TranslateMessage(ref MSG m);
    [DllImport("user32")] static extern IntPtr DispatchMessage(ref MSG m);
    [DllImport("user32")] static extern bool PostThreadMessage(uint tid, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32")] static extern IntPtr SetTimer(IntPtr h, IntPtr id, uint ms, IntPtr proc);
    [DllImport("user32")] static extern bool KillTimer(IntPtr h, IntPtr id);
    [DllImport("kernel32")] static extern uint GetCurrentThreadId();
    [DllImport("user32")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32")] static extern bool IsZoomed(IntPtr h);
    [DllImport("user32")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32")] static extern bool IsWindow(IntPtr h);
    [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32")] static extern int SetWindowRgn(IntPtr h, IntPtr rgn, bool redraw);
    [DllImport("user32")] static extern int GetWindowRgn(IntPtr h, IntPtr rgn);
    [DllImport("user32")] static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("user32")] static extern IntPtr MonitorFromWindow(IntPtr h, uint f);
    [DllImport("user32")] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO i);
    [DllImport("gdi32")] static extern IntPtr CreateRoundRectRgn(int x1, int y1, int x2, int y2, int w, int h);
    [DllImport("gdi32")] static extern IntPtr CreateRectRgn(int a, int b, int c, int d);
    [DllImport("gdi32")] static extern bool DeleteObject(IntPtr o);
    [DllImport("dwmapi")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
    [DllImport("dwmapi")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int s);
    [DllImport("dwmapi")] static extern int DwmExtendFrameIntoClientArea(IntPtr h, ref MARGINS m);
    [DllImport("user32")] static extern IntPtr GetForegroundWindow();
    [DllImport("psapi")] static extern bool EmptyWorkingSet(IntPtr process);

    const uint EVENT_SYSTEM_FOREGROUND = 0x0003, EVENT_SYSTEM_MINIMIZEEND = 0x0017;
    const uint EVENT_OBJECT_SHOW = 0x8002, EVENT_OBJECT_LOCATIONCHANGE = 0x800B;
    const uint WINEVENT_OUTOFCONTEXT = 0, WM_TIMER = 0x0113, WM_APP_RADIUS = 0x8001;
    const int TIMER_BACKUP = 1, TIMER_HEAL = 2;
    const int DWMWA_NCRENDERING_POLICY = 2, DWMWA_CORNER = 33, DWMWA_BORDER = 34, DWMWA_BACKDROP = 38;

    static readonly string Dir = AppDomain.CurrentDomain.BaseDirectory;
    static readonly string CfgFile = Path.Combine(Dir, "..", "round.json");
    static uint mainThread;
    static int radius = 36;
    static IntPtr win = IntPtr.Zero;
    static uint hookedPid;
    static IntPtr hook1 = IntPtr.Zero, hook2 = IntPtr.Zero;
    static string lastSig = "";
    static bool wasWant = false;
    static int healBurst = 0;
    static readonly WinEventProc Proc = OnWinEvent; // GC'ye karşı tutulur

    static void Main()
    {
        bool created;
        using (var mutex = new Mutex(true, "zLyricsCorners", out created))
        {
            if (!created) return; // zaten çalışıyor
            mainThread = GetCurrentThreadId();
            radius = ReadRadius();
            new Thread(Listen) { IsBackground = true }.Start();
            SetTimer(IntPtr.Zero, (IntPtr)TIMER_BACKUP, 2000, IntPtr.Zero); // yedek kontrol
            Rescan();

            MSG m;
            while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0)
            {
                if (m.message == WM_TIMER)
                {
                    if ((int)m.wParam == TIMER_HEAL)
                    {
                        Apply(true);
                        if (--healBurst <= 0) KillTimer(IntPtr.Zero, (IntPtr)TIMER_HEAL);
                    }
                    else
                    {
                        Rescan(); Apply(true); Trim();
                    }
                }
                else if (m.message == WM_APP_RADIUS) { radius = (int)m.wParam; lastSig = ""; Apply(true); }
                TranslateMessage(ref m);
                DispatchMessage(ref m);
            }
        }
    }

    static int ReadRadius()
    {
        try
        {
            var cfg = File.ReadAllText(CfgFile);
            trimOn = !Regex.IsMatch(cfg, "\"trim\"\\s*:\\s*(0|false)");
            var mm = Regex.Match(cfg, "\"radius\"\\s*:\\s*(\\d+)");
            if (mm.Success) return Math.Min(48, int.Parse(mm.Groups[1].Value));
        }
        catch { }
        return 36;
    }

    // ── bellek bırakıcı
    // Yalnızca Spotify ön planda değilken ve toplam çalışma kümesi eşiği aşınca çalışır. Bırakılan sayfalar
    // silinmez: Windows'un bekleme listesine geçer, Spotify dokunursa diskten okumadan geri gelir.
    // Bıraktıktan sonra bellek yine eşiği aşıyorsa (gerçekten kullanılıyor demektir) aralık 10 dakikaya
    // kadar katlanır; boşuna tekrar tekrar bırakılmaz.
    const long TrimOverBytes = 180L << 20;
    static bool trimOn = true;
    static int trimWait = 20;
    static DateTime trimLast = DateTime.MinValue;

    static void Trim()
    {
        if (!trimOn) return;
        Process[] ps = null;
        try
        {
            ps = Process.GetProcessesByName("Spotify");
            if (ps.Length == 0) return;
            uint fg;
            GetWindowThreadProcessId(GetForegroundWindow(), out fg);
            long sum = 0;
            foreach (var p in ps)
            {
                if ((uint)p.Id == fg) return; // kullanılıyor: dokunma
                try { sum += p.WorkingSet64; } catch { }
            }
            if (sum < TrimOverBytes) { trimWait = 20; return; }
            if ((DateTime.UtcNow - trimLast).TotalSeconds < trimWait) return;
            foreach (var p in ps) { try { EmptyWorkingSet(p.Handle); } catch { } }
            trimLast = DateTime.UtcNow;
            trimWait = Math.Min(trimWait * 2, 120);
            try { using (var me = Process.GetCurrentProcess()) EmptyWorkingSet(me.Handle); } catch { }
        }
        catch { }
        finally { if (ps != null) foreach (var p in ps) p.Dispose(); }
    }

    // Ana pencere: Spotify'ın görünür en büyük üst düzey penceresi. Spotify'ın küçük yardımcı
    // pencereleri de var (tam ekrandan sonra öne çıkabiliyor); onlara takılınca köşeler geri gelmiyordu.
    static bool IsMain(IntPtr h)
    {
        if (h == IntPtr.Zero || !IsWindow(h)) return false;
        if (IsIconic(h)) return true; // simge durumundaki ana pencere
        RECT r;
        return IsWindowVisible(h) && GetWindowRect(h, out r) && r.R - r.L >= 400 && r.B - r.T >= 300;
    }

    static void Rescan()
    {
        try
        {
            if (IsMain(win)) return;
            var pids = new System.Collections.Generic.HashSet<uint>();
            foreach (var p in Process.GetProcessesByName("Spotify")) using (p) pids.Add((uint)p.Id);
            IntPtr best = IntPtr.Zero; long bestArea = 0; uint bestPid = 0;
            EnumWindows((h, l) =>
            {
                uint pid;
                GetWindowThreadProcessId(h, out pid);
                if (!pids.Contains(pid) || !IsWindowVisible(h)) return true;
                RECT r;
                if (!GetWindowRect(h, out r)) return true;
                long a = (long)(r.R - r.L) * (r.B - r.T);
                if (r.R - r.L >= 400 && r.B - r.T >= 300 && a > bestArea) { best = h; bestArea = a; bestPid = pid; }
                return true;
            }, IntPtr.Zero);
            win = best;
            if (best == IntPtr.Zero) return;
            lastSig = "";
            if (hookedPid != bestPid)
            {
                if (hook1 != IntPtr.Zero) UnhookWinEvent(hook1);
                if (hook2 != IntPtr.Zero) UnhookWinEvent(hook2);
                hook1 = SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_MINIMIZEEND, IntPtr.Zero, Proc, bestPid, 0, WINEVENT_OUTOFCONTEXT);
                hook2 = SetWinEventHook(EVENT_OBJECT_SHOW, EVENT_OBJECT_LOCATIONCHANGE, IntPtr.Zero, Proc, bestPid, 0, WINEVENT_OUTOFCONTEXT);
                hookedPid = bestPid;
            }
            Apply(true);
        }
        catch { }
    }

    static void ScheduleHeal()
    {
        healBurst = 8;
        SetTimer(IntPtr.Zero, (IntPtr)TIMER_HEAL, 150, IntPtr.Zero);
    }

    static void OnWinEvent(IntPtr hook, uint ev, IntPtr hwnd, int idObject, int idChild, uint thread, uint time)
    {
        if (idObject != 0) return; // yalnızca pencerenin kendisi (imleç vb. değil)
        if (!IsMain(win)) { win = IntPtr.Zero; Rescan(); return; }
        if (hwnd != win) return;
        // öne gelince veya tam ekrandan dönünce Chromium çerçeveyi geri açabiliyor: tam kontrol
        bool heal = ev == EVENT_SYSTEM_FOREGROUND || ev == EVENT_SYSTEM_MINIMIZEEND || ev == EVENT_OBJECT_SHOW;
        Apply(heal);
    }

    static void Set(IntPtr h, int attr, int v) { DwmSetWindowAttribute(h, attr, ref v, 4); }

    static void Apply(bool heal)
    {
        IntPtr h = win;
        if (h == IntPtr.Zero || !IsWindow(h) || IsIconic(h)) return;
        RECT rc;
        if (!GetWindowRect(h, out rc)) return;
        int w = rc.R - rc.L, hh = rc.B - rc.T;
        bool zoom = IsZoomed(h);
        var mi = new MONITORINFO { cbSize = Marshal.SizeOf(typeof(MONITORINFO)) };
        if (GetMonitorInfo(MonitorFromWindow(h, 2), ref mi))
        {
            var mon = mi.rcMonitor;
            // tam ekran: Spotify pencereyi ekrandan 1 px kısa yapıyor (2560x1439), birkaç piksel pay
            if (rc.L <= mon.L + 2 && rc.T <= mon.T + 2 && rc.R >= mon.R - 2 && rc.B >= mon.B - 2) zoom = true;
        }
        bool want = !zoom && radius > 8;
        bool restored = want && !wasWant;
        wasWant = want;
        if (restored) { lastSig = ""; ScheduleHeal(); }

        string sig = w + "x" + hh + (zoom ? "z" : "") + radius;

        bool lost = false;
        if (want && (heal || restored || healBurst > 0))
        {
            IntPtr probe = CreateRectRgn(0, 0, 0, 0);
            lost = GetWindowRgn(h, probe) != 3;
            DeleteObject(probe);
            int bd, cp, ncp;
            DwmGetWindowAttribute(h, DWMWA_BACKDROP, out bd, 4);
            DwmGetWindowAttribute(h, DWMWA_CORNER, out cp, 4);
            DwmGetWindowAttribute(h, DWMWA_NCRENDERING_POLICY, out ncp, 4);
            if (bd != 1 || cp != 1 || ncp != 1) lost = true;
            var zero = new MARGINS();
            DwmExtendFrameIntoClientArea(h, ref zero);
        }
        if (sig == lastSig && !lost) return;
        if (want && sig != lastSig) ScheduleHeal();
        lastSig = sig;

        if (!want)
        {
            // kenar çizgisi kapalı kalır: tam ekranda Windows'un gri çerçevesi ekranın dört kenarında görünüyordu
            Set(h, DWMWA_CORNER, 2); Set(h, DWMWA_BORDER, -2); Set(h, DWMWA_NCRENDERING_POLICY, 0); Set(h, DWMWA_BACKDROP, 2);
            SetWindowRgn(h, IntPtr.Zero, true);
            return;
        }
        // çerçeve çizimi KAPALI (1): açık (2) olunca Chromium bölgeyi anında siliyordu (özellikle tam ekrandan sonra)
        Set(h, DWMWA_CORNER, 1); Set(h, DWMWA_BORDER, -2); Set(h, DWMWA_NCRENDERING_POLICY, 1); Set(h, DWMWA_BACKDROP, 1);
        var z = new MARGINS();
        DwmExtendFrameIntoClientArea(h, ref z);
        uint dpi = GetDpiForWindow(h);
        if (dpi == 0) dpi = 96;
        int d = (int)Math.Round(radius * 2.0 * dpi / 96);
        SetWindowRgn(h, CreateRoundRectRgn(0, 0, w + 1, hh + 1, d, d), true); // bölgenin sahibi artık pencere
    }

    // Stüdyo'daki kaydırıcı: GET /radius?v=N (yalnızca bu bilgisayardan)
    static void Listen()
    {
        TcpListener l;
        try { l = new TcpListener(IPAddress.Loopback, 47391); l.Start(); }
        catch { return; }
        while (true)
        {
            try
            {
                using (var c = l.AcceptTcpClient())
                {
                    c.ReceiveTimeout = 500;
                    var s = c.GetStream();
                    var buf = new byte[2048];
                    int n = s.Read(buf, 0, buf.Length);
                    var req = Encoding.ASCII.GetString(buf, 0, n);
                    var mm = Regex.Match(req, @"^GET /radius\?v=(\d{1,2})\s");
                    if (mm.Success)
                    {
                        int v = Math.Min(48, int.Parse(mm.Groups[1].Value));
                        try { File.WriteAllText(CfgFile, "{ \"radius\": " + v + (trimOn ? "" : ", \"trim\": 0") + " }"); } catch { }
                        PostThreadMessage(mainThread, WM_APP_RADIUS, (IntPtr)v, IntPtr.Zero);
                    }
                    var resp = Encoding.ASCII.GetBytes("HTTP/1.1 204 No Content\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Private-Network: true\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                    s.Write(resp, 0, resp.Length);
                }
            }
            catch { }
        }
    }
}
