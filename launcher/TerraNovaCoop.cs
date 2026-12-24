// Terra Nova Uplink: one window for everything Uplink does. It installs what each mode needs in its own folder
// (Uplink, Godot, Terra Nova Plus and its co-op build, an embedded Python for the live mode's bridge), keeps them up
// to date (itself included: a newer launcher in Uplink's files is built and swapped in) and starts everything in order:
//   PLAY: the game through TN+ (no menu, HD 848x480, windowed behind Uplink), then the bridge, which opens Uplink live.
//   HOST A GAME: the same with the TN+ co-op build and Uplink's Steam lobby (the host plays, a friend joins).
//   JOIN A FRIEND: Uplink's guest window, where the friends hosting a game show up with a JOIN button.
//   MAP VIEWER: Uplink's map viewer, every map of the game.
// The pages' pictures (bg_play.jpg, bg_coop.jpg, bg_maps.jpg, next to this file) are built into the exe by build.bat;
// a launcher built without them (a 2.7 launcher updating itself) reads them from Uplink's files: see LoadHeroes.
// Since 2.0 it replaces Terra Nova Coop too (launcher\TerraNovaCoop.cs is a copy of this file, so that Coop launchers
// update themselves into this one). Built with the C# compiler that comes with Windows (.NET Framework 4.5+): build.bat.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Management;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

static partial class Uplink
{
    const string TITLE = "Terra Nova Uplink";
    const string VERSION = "2.8.0";
    const string UPLINK_REPO = "skw-1337/terra-nova-uplink", TNPLUS_REPO = "skw-1337/terra-nova-plus";
    // the branches checked by each repo's .github/workflows/stable.yml (main once its checks have passed, never a broken
    // push): Uplink's, TN+'s (PLAY) and TN+'s co-op build (HOST)
    const string UPLINK_BRANCH = "stable", TNPLUS_BRANCH = "stable", TNPLUS_COOP_BRANCH = "coop-stable";
    const string DISCORD = "https://discord.gg/UqtEpuUZh3";
    const string GODOT_VER = "4.7.2";
    const string GODOT_URL = "https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_win64.exe.zip";
    const string PY_URL = "https://www.python.org/ftp/python/3.12.10/python-3.12.10-embed-amd64.zip";
    static readonly string[][] WHEELS = {           // pinned: the bridge's only two packages, as wheels for Python 3.12 x64
        new[] { "numpy", "2.5.4", "-cp312-cp312-win_amd64.whl" },
        new[] { "psutil", "7.2.2", "-cp37-abi3-win_amd64.whl" } };
    const string GOG_ID = "1434984562";
    const string GAME_SUB = "Terra Nova Strike Force Centauri";
    const long EN_EXE = 1856641;      // __FF.EXE v1.09 English (Steam, GOG); the French one is 1856813
    const long FR_EXE = 1856813;      // __FF.EXE v1.09 French (GOG francised): hosts with a co-op that knows it (CanHost)
    static readonly string[] SIZES = { "1280x720", "1696x960", "1920x1080", "native" };
    static readonly string[] CROSSHAIRS = { "", "dot", "none" };          // the look mode's: the game's, a dot, nothing
    // campaign order (mission 1..37) -> MISSn.RES (as Uplink's tn_data.gd)
    static readonly int[] CAMPAIGN = { 37, 38, 1, 2, 3, 4, 5, 6, 7, 8, 9, 32, 33, 10, 11, 12, 13, 34, 29, 15, 17, 16, 36,
        14, 20, 39, 21, 35, 22, 23, 19, 24, 27, 25, 26, 30, 31 };
    const string PLAY_SAVE = "UPLINK Mission ", COOP_SAVE = "COOP Mission ";
    static readonly string[] OUR_SAVES = { PLAY_SAVE, COOP_SAVE, "LAB Mission " };   // (a name alone does not make it ours: see Ours)

    // Terra Nova's cockpit: dark green-black, teal panels, amber, green lights, the outfitting screen's orange
    static readonly Color CBack = Color.FromArgb(8, 17, 16), CPanel = Color.FromArgb(13, 26, 24), CLine = Color.FromArgb(29, 53, 49);
    static readonly Color CButton = Color.FromArgb(17, 34, 31), CButtonLine = Color.FromArgb(42, 74, 68), CTeal = Color.FromArgb(47, 106, 94);
    static readonly Color CText = Color.FromArgb(214, 226, 220), CDim = Color.FromArgb(122, 150, 142), CAmber = Color.FromArgb(240, 178, 48);
    // (orange and blue: the two players' colours on the co-op HUD)
    static readonly Color CGreen = Color.FromArgb(56, 214, 92), CRed = Color.FromArgb(236, 72, 60), COrange = Color.FromArgb(232, 134, 42);
    static readonly Color CBlue = Color.FromArgb(61, 139, 240), CLedOff = Color.FromArgb(40, 64, 58);

    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern bool IsProcessDPIAware();
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern int GetDeviceCaps(IntPtr dc, int what);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr h, string app, string ids);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out WRect r);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetKeyNameText(int lParam, StringBuilder name, int size);
    [StructLayout(LayoutKind.Sequential)] struct WRect { public int Left, Top, Right, Bottom; }

    static string Root, Comp, Ini, LogPath;
    static Dictionary<string, string> cfg = new Dictionary<string, string>();
    static Form form;
    static Font FHead, FBody, FSmall, FIcon;
    static volatile bool busy, stopping, coopRun;
    static volatile bool starting;                            // Windows is starting one of our programs (Run): STOP waits
    static readonly List<Process> mine = new List<Process>();
    static string sessionName = "", sessionPing = "";

    enum Mode { Play, Host, Join, Maps }
    static Mode? running;                                     // what PLAY, HOST, JOIN or MAP VIEWER started, while it runs

    [STAThread]
    static void Main()
    {
        if (Environment.GetCommandLineArgs().Length > 1 && Environment.GetCommandLineArgs()[1] == "--selftest")
        {   // (a launcher just built by an update: it starts, says its version)
            Console.WriteLine(TITLE + " " + VERSION);
            Console.Out.Flush();
            CopiesAtUpdate();
            return;
        }
        Root = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        Comp = Path.Combine(Root, "components");
        Ini = Path.Combine(Root, "TerraNovaUplink.ini");
        Directory.CreateDirectory(Path.Combine(Comp, "logs"));
        LogPath = Path.Combine(Comp, "logs", "launcher.log");
        ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;   // TLS 1.2 (GitHub, python.org, PyPI)
        Migrate();
        bool had = File.Exists(Ini);
        LoadCfg();
        // A beta's own launcher where the Beta updates switch was never touched: it was downloaded as the beta (into an
        // empty folder, or put over a stable version's launcher), not reached by an update (those have the switch on
        // already): Beta updates on, so that it installs the beta it is and gets the next ones. Where the switch was
        // ever set, on or off, the folder keeps what it follows.
        SemVer mine = SemVer.Parse(VERSION);
        if (mine != null && mine.IsPre && Cfg("beta_updates") == "") Set("beta_updates", "1");
        UpdStartup();                                          // (release channels: the launcher this one replaced; --rollback)
        AdoptGameSettings();                                   // (what Uplink's own menu changed since: its viewer.cfg)
        // The keys a new installation comes with (2: freelook on F), as against one that was already there (1: on
        // Y): said once, when the settings do not say yet, so that nobody's key changes with an update
        if (Cfg("keys_gen") != "1" && Cfg("keys_gen") != "2") Set("keys_gen", had && cfg.Count > 0 ? "1" : "2");
        // 2.7 saved gamepad = 1 for everybody (its switch showed on unless "0"): an installation made before this
        // version gets it off once, as a new one has it (pad_gen = 2: done; switched on afterwards, it stays on)
        if (Cfg("pad_gen") != "2")
        {
            bool upgrade = had && cfg.Count > 0;
            if (upgrade) Set("gamepad", "0");
            Set("pad_gen", "2");
            if (upgrade) SaveCfg();
        }
        string[] args = Environment.GetCommandLineArgs();
        if (args.Length > 2 && args[1] == "--install")    // checks: install / update only, no window (exit code 0 = ok)
        {
            Mode m = args[2] == "host" ? Mode.Host : args[2] == "join" ? Mode.Join : args[2] == "maps" ? Mode.Maps : Mode.Play;
            try { Install(m); Console.WriteLine("installed"); Environment.Exit(0); }
            catch (Exception e) { Log(e.ToString()); Environment.Exit(1); }
        }
        if (args.Length > 1 && args[1] == "--report")           // the report, without the window (checks: into that folder)
        { if (args.Length > 2) Report(args[2]); else Report(); Environment.Exit(0); }
        if (args.Length > 3 && (args[1] == "--labsave" || args[1] == "--makesave"))   // checks: the save of mission N in a TNOVA copy
        { Set("game_dir", args[3]); Console.WriteLine(MakeSave(args[3], int.Parse(args[2]) - 1, args[1] == "--makesave" ? COOP_SAVE : PLAY_SAVE) ?? "failed"); Environment.Exit(0); }
        if (args.Length > 1 && args[1] == "--closegame")   // checks: close the game this launcher started (exit 0 = one was)
        { Environment.Exit(CloseOurGame() ? 0 : 2); }
        if (args.Length > 1 && args[1] == "--steam-ready") // checks: Steam running and logged in (exit 0 = yes)
        { Environment.Exit(SteamReady() ? 0 : 2); }
        if (args.Length > 1 && args[1] == "--binds")       // checks: TN+'s second binds, as Uplink is told them
        { Console.WriteLine(Binds()); Environment.Exit(0); }
        if (args.Length > 1 && args[1] == "--running")     // checks: what is open, whose it is, and what PLAY / HOST / JOIN would say (nothing asked, nothing closed)
        { Console.WriteLine(RunningReport()); Environment.Exit(0); }
        if (args.Length > 1 && args[1] == "--coop-build")  // checks: components\tnplus_coop\TNPlus.exe against what Uplink expects (exit 0 = as expected, 1 = not, 2 = none)
        {
            string build;
            int want;
            string off = TnpCoopOff(out build, out want);
            bool have = File.Exists(TnpCoopExe);
            Console.WriteLine("expects=" + (want > 0 ? "coop" + want : "(not said)") + "\nbuild=" + build + "\nverdict=" + (!have ? "none" : off == null ? "ok" : "off") +
                (off != null ? "\nsays=" + off : ""));
            Environment.Exit(!have ? 2 : off == null ? 0 : 1);
        }
        if (args.Length > 1 && args[1] == "--reached")     // checks: how far START AT goes (the missions reached; all with Cheats)
        { Console.WriteLine("cheats=" + (Cheats() ? "1" : "0") + "\nreached=" + Reached(Game()) + "\nlisted=" + (Cheats() ? CAMPAIGN.Length : Reached(Game()))); Environment.Exit(0); }
        if (args.Length > 1 && args[1] == "--env")         // checks: what Uplink is told when it starts (the options)
        { foreach (KeyValuePair<string, string> kv in Env()) Console.WriteLine(kv.Key + "=" + kv.Value); Environment.Exit(0); }
        if (args.Length > 1 && args[1] == "--conflicts")   // checks: the Controls page's keys and the clashes it shows
        {
            ControlsLoad();
            Dictionary<string, string> cl = Conflicts();
            foreach (Cmd c in cmds) Console.WriteLine(c.Id + "=" + KeySpec(c.Sc, c.Mods) + (cl.ContainsKey(c.Id) ? "  CLASH " + cl[c.Id] : ""));
            Console.WriteLine("clashes " + cl.Count);
            Environment.Exit(0);
        }
        if (args.Length > 1 && args[1] == "--awe")         // checks: the music device, the AWE32 ROM, a dump found elsewhere
        {
            string where, seen = AweLook(out where);
            Console.WriteLine("music=" + MUSIC[Music()] + "\nrom=" + (AweHave() ? "yes" : "no") + "\nseen=" + (seen ?? "") + "\nwhere=" + (where ?? ""));
            Environment.Exit(0);
        }
        if (args.Length > 1 && args[1] == "--games")       // checks: every Terra Nova found
        { foreach (string d in Installs()) Console.WriteLine(Edition(d) + (IsEnglish(d) ? " EN  " : "     ") + d); Environment.Exit(0); }
        if (args.Length > 2 && args[1] == "--can-host")    // checks: HOST A GAME on that game folder (exit 0 = it hosts there)
        {
            string d = args[2], fr = FrenchHostHow(d);
            bool can = CanHost(d);
            Console.WriteLine("exe=" + (IsEnglish(d) ? "English" : IsFrench(d) ? "French" : "other") + "\ncanhost=" + (can ? "1" : "0") +
                "\nmayhost=" + (FrenchMayHost(d) ? "1" : "0") + (fr != null && !can ? "\nsays=" + fr : ""));
            Environment.Exit(can ? 0 : 1);
        }
        if (args.Length > 3 && args[1] == "--roundtrip")   // checks: an LG Res file read and written back
        { Res.Load(args[2]).Save(args[3]); Environment.Exit(0); }
        try { File.Delete(Path.Combine(Root, "update.bat")); } catch { }
        // The window is drawn at the screen's own scale (100, 125, 150 %...): every size below is for 100 % and
        // multiplied by K, the text set on whole pixels at that scale. The process says it handles the scale in its
        // manifest (dpiAware: in force before any code, GDI+ included, which keeps the scale it first saw; called here
        // too for a launcher built without it). The scale is read from GDI, which draws the text, and the fonts are
        // made from that same DPI (ScaleFonts): a 13-pixel line is 13 x K pixels whatever GDI+ believes.
        try { SetProcessDPIAware(); } catch { }
        Application.EnableVisualStyles();
        ReadScale();
        if (args.Length > 1 && args[1] == "--dpi")             // checks: what this PC's scale gives
        {
            using (Graphics g0 = Graphics.FromHwnd(IntPtr.Zero))
            using (Font f13 = Px(13f, 400))
                Console.WriteLine("aware " + IsProcessDPIAware() + ", GDI dpi " + DpiGdi + ", GDI+ dpi " + g0.DpiX + ", K " + K.ToString(CultureInfo.InvariantCulture) +
                    ", a 13 px line: " + TextRenderer.MeasureText("Hg", f13, new Size(500, 100), TextFormatFlags.NoPadding).Height + " px high (expected about " +
                    Math.Round(13 * K * 1.2) + "), font " + f13.Name + " " + f13.SizeInPoints.ToString("0.##", CultureInfo.InvariantCulture) + " pt");
            Environment.Exit(0);
        }
        if (Cfg("copies_for") != VERSION && KeepCopies(Cfg("game_dir"), 5000, "first start of " + VERSION)) Set("copies_for", VERSION);
        Build();
        form.Shown += delegate { RefreshUi(); new Thread(delegate() { LauncherRebuild(); CheckUpdates(); }) { IsBackground = true }.Start(); };
        string auto = Environment.GetEnvironmentVariable("TN_DEMO_AUTO") ?? "";
        if (auto != "")
            form.Shown += delegate {
                System.Windows.Forms.Timer at = new System.Windows.Forms.Timer { Interval = 3000 };
                at.Tick += delegate { at.Stop(); int c = auto.IndexOf(':'); if (auto.StartsWith("watch:")) DemoWatch(auto.Substring(6)); else DemoStart(c < 0 ? auto : auto.Substring(0, c), c < 0 ? null : auto.Substring(c + 1)); };
                at.Start();
            };
        form.FormClosing += delegate { AdoptNow(); loading = false; SaveOptions(); stopping = true; quitting = true; UpdPrepStop(); };
        using (Mutex open = MarkOpen()) Application.Run(form);
    }

    // What every open launcher holds, under a name made from its folder: the bridge looks for it once Uplink's window is
    // closed (live\game_window.py, launcher_open). Nobody holds it: this launcher was closed during the game, and none
    // opened since: the bridge closes the game itself
    static string MarkName()
    {
        string s = "Terra Nova Uplink, " + Root.ToLowerInvariant().Replace('\\', '/');
        return s.Substring(Math.Max(0, s.Length - 200));
    }

    static Mutex MarkOpen()
    {
        try { return new Mutex(false, MarkName()); }
        catch (Exception e) { Log("its mark: " + e.Message); return null; }
    }

    // A Terra Nova Coop folder that updated itself into this launcher: its settings and its TN+ (the co-op build)
    // are taken over (TerraNovaCoop.ini, components\tnplus -> tnplus_coop)
    static void Migrate()
    {
        try
        {
            string coopIni = Path.Combine(Root, "TerraNovaCoop.ini");
            if (File.Exists(Ini) || !File.Exists(coopIni)) return;
            string t = File.ReadAllText(coopIni);
            t = Regex.Replace(t, "(?m)^\\s*tnplus_sha\\s*=", "tnplus_coop_sha =");
            t = Regex.Replace(t, "(?m)^\\s*mission\\s*=", "start_at =");
            File.WriteAllText(Ini, t.Replace("; Terra Nova Coop", "; Terra Nova Uplink (taken over from Terra Nova Coop)"));
            if (Directory.Exists(Path.Combine(Comp, "tnplus")) && !Directory.Exists(Path.Combine(Comp, "tnplus_coop")))
                Directory.Move(Path.Combine(Comp, "tnplus"), Path.Combine(Comp, "tnplus_coop"));
            if (Directory.Exists(Path.Combine(Comp, "tnplus_src")) && !Directory.Exists(Path.Combine(Comp, "tnplus_coop_src")))
                Directory.Move(Path.Combine(Comp, "tnplus_src"), Path.Combine(Comp, "tnplus_coop_src"));
        }
        catch (Exception e) { Log("taking over Terra Nova Coop's settings: " + e.Message); }
    }

    // ------------------------------------------------------------------ window
    // A side bar (the seven pages, What's new and Help at its foot) and one page at a time, 610 x 500. Play, Co-op and
    // Maps lie on a picture of Uplink's own (bg_play.jpg, bg_coop.jpg, bg_maps.jpg: see LoadHero); In game,
    // Graphics and Settings are cards (Graphics' previews: see PvImage). Everything is drawn here (switches, lists, sliders, key buttons): no Windows control shows.
    static Surface[] pages;
    static Surface side;
    static Nav[] navs;
    static Switch fpsBox, oldBox, runTick, introBox, lookTick, wheelTick, strictTick, routesTick, subsTick, invertBox, padBox, hudTick, editTick, cheatTick;
    static Btn wheelKeyBtn, photoKeyBtn, shotKeyBtn, oldKeyBtn, sharpKeyBtn, gameBtn, gameBtn2, toolsBtn, checkBtn, benchBtn;
    static Txt benchText;
    static bool pendingBench;                              // Uplink's Esc menu asked for the benchmark: started once its game is closed
    static Big playBtn, mapBtn;
    static CoopTile hostBtn, joinBtn;
    static GameLine gameLine, gameLine2;
    static Drop sizeBox, missionBox, crossBox, capBox, tapGround, tapEnemy;
    static Seg sharpSeg;
    static Slide sensBar, tapBar, deadBar;
    static Txt sensLabel, tapLabel, sessionLabel;
    static LedLine[] leds;
    static LedLine verLabel;
    static Led sessionLed;
    static Surface sessionRow;
    static Panel bar, barFill;
    static TextBox logBox;
    static WheelPad wheel;
    static Radio[] wheelPicks;
    static Toast toast;
    static bool loading;                                      // the options are being put on the pages: nothing is saved
    static int capValue;                                      // the frame limit (0: none)
    // Uplink's extras on top of the game's look, each on unless switched off (fx_<name> in the ini, TN_FX_<NAME> for Uplink)
    // (look_down: the deeper look AND his own legs and feet in it; Uplink still reads TN_FX_OWN_BODY, told the same, and
    // an older ini's fx_own_body is left alone)
    static readonly string[] FX = { "marks", "lights", "cloud_shadows", "look_down", "cliffs", "stars", "tracks" };
    static readonly string[] FX_NAMES = { "Impact marks", "Light from shots", "Cloud shadows", "Look further down", "Unstretched cliffs", "Sharp stars", "Footprints, tracks" };
    static Switch[] fxTicks = new Switch[7];
    static Switch smokeTick, mirrorTick;                     // the thick smoke, the water mirror (fx_smoke, fx_mirror)
    static readonly string[] PAGES = { "Play", "Co-op", "Maps", "Display", "Graphics", "Controls", "Squad", "Sound", "Settings" };
    const int SB = 150, MW = 610, MH = 500;                   // the side bar's width, a page's size
    const int P_WHEEL = 9;                                    // the order wheel's page (opened from Squad)
    const int P_DISPLAY = 3, P_GRAPHICS = 4, P_CONTROLS = 5, P_SQUAD = 6, P_SOUND = 7, P_SETTINGS = 8;
    // the squad's orders, by their number (as Uplink and its bridge count them: scripts\order_wheel.gd, live\orders.py)
    static readonly string[] ORDERS = { "Attack target", "Move there", "Take cover", "Retreat", "Follow me", "Hold position", "Assume formation" };
    static readonly Color CSoft = Color.FromArgb(157, 176, 169), CTape = Color.FromArgb(242, 194, 26), CTapeInk = Color.FromArgb(21, 20, 15);
    static readonly Color COff = Color.FromArgb(34, 51, 47), CKnob = Color.FromArgb(108, 133, 125);
    static Font F10, F9, F95b, F10b, F105b, F11, F115, F12, F12s, F125, F13, F14s, F16b, F19b, F22b;
    static StringFormat SF;
    static readonly Graphics GM = Graphics.FromImage(new Bitmap(1, 1));
    static float K = 1f;                                      // the screen's scale: 1 at 100 %, 1.25, 1.5...
    static int DpiGdi = 96;                                   // the screen's DPI as GDI gives it (what draws the text)

    static void ReadScale()
    {
        try
        {
            IntPtr dc = GetDC(IntPtr.Zero);
            if (dc != IntPtr.Zero) { int d = GetDeviceCaps(dc, 88); ReleaseDC(IntPtr.Zero, dc); if (d >= 48 && d <= 960) DpiGdi = d; }   // LOGPIXELSX
        }
        catch { }
        K = DpiGdi / 96f;
        float forced;
        if (float.TryParse(Environment.GetEnvironmentVariable("TN_LAUNCHER_SCALE"), NumberStyles.Float, CultureInfo.InvariantCulture, out forced) && forced >= 1f && forced <= 3f)
            K = forced;                                           // (checks: the window as on a screen at that scale)
    }

    // A font of so many pixels at this scale, in points from GDI's own DPI: drawn by GDI (TextRenderer: the size in
    // points times the DC's DPI) it is exactly that many pixels; a font in pixels went through GDI+'s idea of the
    // DPI on its way, and came out too big where the two differ.
    static Font Sized(string name, float px, FontStyle style) { return new Font(name, px * 72f / DpiGdi, style, GraphicsUnit.Point); }
    static int S(float v) { return (int)Math.Round(v * K); }

    static int pageNow;

    // the page shown last time: its name, or (an ini of 2.7 or before) its number then, when Graphics was not there
    static int PageAtStart()
    {
        int n = Array.IndexOf(PAGES, Cfg("page"));
        if (n >= 0) return n;
        if (Cfg("page") == "In game") return P_DISPLAY;           // (a page of 2.8's betas)
        string[] old = { "Play", "Co-op", "Maps", "Display", "Controls", "Settings" };
        return int.TryParse(Cfg("page"), out n) && n >= 0 && n < old.Length ? Array.IndexOf(PAGES, old[n]) : 0;
    }

    static void ShowPage(int k)
    {
        pageNow = k;
        for (int i = 0; i < pages.Length; i++) pages[i].Visible = i == k;
        int nav = k == P_WHEEL ? P_SQUAD : k;
        for (int i = 0; i < navs.Length; i++) { navs[i].On = i == nav; navs[i].Invalidate(); }
        Set("page", PAGES[nav]);                              // (by its name: up to 2.7 its number, see PageAtStart)
        if (k == P_DISPLAY) ReadSharp();
        if (k == P_GRAPHICS) PreviewShow(null);
        if (k == P_SOUND) MusicUi();
        if (k == P_WHEEL) WheelUi();
        if (k == P_CONTROLS) { ControlsLoad(); keyList.Top0 = 0; keyList.Invalidate(); }
        if (toast != null)
        {
            if (failOn && failCard.Parent == pages[k] && toast.Now == failTitle + ". " + failCause) toast.Drop();   // (the card on this page says it)
            else toast.Place();
        }
        BarUi();                                              // (the thin line at the foot: not under the install panel)
    }

    // One family for the whole window, in three weights. Bahnschrift (Windows 10 and 11's own DIN): the face Uplink
    // writes its HUD lines and its order wheel in, close to the game's cockpit letters. "font = segoe" in the ini:
    // Segoe UI. A PC without the family (before Windows 10 1709): Segoe UI. Sizes are whole pixels at the screen's
    // scale, drawn by GDI (the hinting Windows' own text has).
    static readonly string[][] FAMILIES = {
        new[] { "Bahnschrift", "Bahnschrift SemiBold", "Bahnschrift SemiBold" },
        new[] { "Segoe UI", "Segoe UI Semibold", "Segoe UI Semibold" } };

    static Font Px(float px, int weight)
    {
        float size = (float)Math.Max(7, Math.Round(px * K));
        foreach (string[] fam in new[] { FAMILIES[Cfg("font").ToLowerInvariant() == "segoe" ? 1 : 0], FAMILIES[1] })
        {
            string name = fam[weight >= 700 ? 2 : weight >= 600 ? 1 : 0];
            Font f = Sized(name, size, FontStyle.Regular);
            if (f.Name == name) return f;
            f.Dispose();
        }
        return Sized("Segoe UI", size, weight >= 600 ? FontStyle.Bold : FontStyle.Regular);
    }

    // a dialog's font: a size in points as at 100 %, set in pixels at the screen's scale
    static Font Pt(string[] families, float pt, FontStyle style)
    {
        float size = (float)Math.Round(pt * 96f / 72f * K);
        foreach (string f in families)
            using (Font t = Sized(f, size, style))
                if (t.Name == f) return Sized(f, size, style);
        return Sized("Segoe UI", size, style);
    }

    // a dialog built for 100 %: its sizes at the screen's scale
    static void Dpi(Form f) { DarkBar(f); if (K != 1f) f.Scale(new SizeF(K, K)); }

    // the pages, built for 100 %: every control's place and size at the screen's scale
    static void ScaleTree(Control c)
    {
        foreach (Control k in c.Controls)
        {
            int x0 = S(k.Left), y0 = S(k.Top), x1 = S(k.Right), y1 = S(k.Bottom);
            ScaleTree(k);
            k.Bounds = new Rectangle(x0, y0, x1 - x0, y1 - y0);
        }
    }

    static RectangleF Logical(Control c) { return new RectangleF(c.Left / K, c.Top / K, c.Width / K, c.Height / K); }

    static void Build()
    {
        FHead = Px(17f, 600);
        FBody = Px(13f, 400);
        FSmall = Px(11f, 400);
        FIcon = Pt(new[] { "Segoe Fluent Icons", "Segoe MDL2 Assets" }, 16f, FontStyle.Regular);
        F10 = Px(10f, 400); F9 = Px(9f, 400); F95b = Px(10f, 700); F10b = Px(10f, 700); F105b = Px(11f, 700); F11 = Px(11f, 400); F115 = Px(12f, 400);
        F12 = Px(12f, 400); F12s = Px(12f, 600); F125 = Px(13f, 400); F13 = Px(13f, 400); F14s = Px(15f, 600); F16b = Px(17f, 700);
        F19b = Px(20f, 700); F22b = Px(23f, 700);
        SF = new StringFormat(StringFormat.GenericTypographic);
        SF.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces | StringFormatFlags.NoWrap;

        form = new Form();
        form.Text = TITLE + " " + VERSION;
        form.FormBorderStyle = FormBorderStyle.FixedSingle;
        form.MaximizeBox = false;
        form.StartPosition = FormStartPosition.CenterScreen;
        form.BackColor = CBack;
        form.ForeColor = CText;
        form.Font = FBody;
        DarkBar(form);
        try { form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        loading = true;

        // the side bar: the title, one entry per page, What's new and Help at its foot
        side = new Surface { Location = new Point(0, 0), Size = new Size(SB, MH) };
        side.Look = delegate(Graphics g) {
            g.Clear(CPanel);
            using (Brush p = new SolidBrush(CLine)) g.FillRectangle(p, SB - 1, 0, 1, side.Height / K + 1);
            Spaced(g, "TERRA NOVA", F16b, COrange, 18, 16, 0.8f);
            Str(g, "Uplink " + VerFull(VERSION), F11, CDim, 18, 42);
            using (Brush b = new SolidBrush(CBlue)) g.FillRectangle(b, 18, 64, 66, 2);
        };
        form.Controls.Add(side);
        pages = new Surface[PAGES.Length + 1]; navs = new Nav[PAGES.Length];
        for (int i = 0; i < pages.Length; i++)
        {
            pages[i] = new Surface { Location = new Point(SB, 0), Size = new Size(MW, MH), Visible = false };
            form.Controls.Add(pages[i]);
        }
        for (int i = 0; i < PAGES.Length; i++)
        {
            int k = i;
            navs[i] = new Nav { Text = PAGES[i], Location = new Point(10, 82 + i * 30), Size = new Size(SB - 20, 28) };
            navs[i].Click += delegate { ShowPage(k); };
            side.Controls.Add(navs[i]);
        }
        Link news = new Link { Text = "What's new", Ink = CBlue, Location = new Point(20, 442), Size = new Size(90, 18) };
        news.Click += delegate { WhatsNew(); };
        side.Controls.Add(news);
        Link help = new Link { Text = "Help", Ink = CDim, Location = new Point(20, 461), Size = new Size(40, 18) };
        help.Click += delegate { HelpMenu().Show(help, new Point(0, 0), ToolStripDropDownDirection.AboveRight); };
        side.Controls.Add(help);
        Link credits = new Link { Text = "Credits", Ink = CDim, Location = new Point(20 + 44, 461), Size = new Size(60, 18) };   // (seen from every page)
        credits.Click += delegate { Credits(); };
        side.Controls.Add(credits);
        UpdNowAt(side, 10, 361);                             // Update now, when an update is ready (RELEASE CHANNELS)
        UpdBadgeAt(side, 18, 404);                           // the beta's badge (RELEASE CHANNELS)

        BuildPlay(pages[0]);
        BuildCoop(pages[1]);
        BuildMaps(pages[2]);
        BuildDisplay(pages[P_DISPLAY]);
        BuildSquad(pages[P_SQUAD]);
        BuildSound(pages[P_SOUND]);
        BuildGraphics(pages[P_GRAPHICS]);
        BuildControls(pages[P_CONTROLS]);
        BuildSettings(pages[P_SETTINGS]);
        BuildWheel(pages[P_WHEEL]);
        LoadHeroes();

        // over the pages: the progress of a download, a thin line at the foot; under them, the log when it is asked for
        bar = new Panel { Location = new Point(SB, MH - 3), Size = new Size(MW, 3), BackColor = CLine, Visible = false };      // (its fill: see Progress)
        barFill = new Panel { Location = new Point(0, 0), Size = new Size(0, 3), BackColor = COrange };
        bar.Controls.Add(barFill);
        form.Controls.Add(bar);
        bar.BringToFront();
        logBox = new TextBox { Location = new Point(SB + 18, MH + 6), Size = new Size(MW - 36, 140), Multiline = true, ReadOnly = true, Visible = false,
            ScrollBars = ScrollBars.Vertical, BackColor = CPanel, ForeColor = CDim, BorderStyle = BorderStyle.None, Font = Pt(new[] { "Consolas" }, 8.5f, FontStyle.Regular) };
        form.Controls.Add(logBox);
        try { SetWindowTheme(logBox.Handle, "DarkMode_Explorer", null); } catch { }
        toast = new Toast();
        form.Move += delegate { toast.Place(); };
        uxTimer = new System.Windows.Forms.Timer { Interval = 250 };
        uxTimer.Tick += delegate { UxTick(); };
        uxTimer.Start();
        form.Activated += delegate {                          // (the pixel size, options or keys may have been changed in the game meanwhile)
            ReadSharp();
            AdoptNow();
            // no game shown, and one is found now (GOG switched to its Beta branch meanwhile): show it
            if (!loading && !busy && gameLine != null && gameLine.Dir == null && Game() != null) { FillMissions(); ShowGame(); RefreshUi(); }
            else if (!loading && !busy && !Cheats() && missionBox != null && missionBox.Items.Count != Reached(Game()) + 1) FillMissions();   // (a mission reached meanwhile)
        };

        KeyLabels();
        LoadOptions();
        ShowGame();
        if (K != 1f) { ScaleTree(form); foreach (Surface s in pages) s.Dirty(); side.Dirty(); }
        loading = false;
        ShowPage(PageAtStart());
        Fit();
        CdCard();                                             // (after the scaling: the card is placed in scaled pixels)
        // a new Uplink since the last look at What's new: said once
        if (Cfg("uplink_sha") != "" && Cfg("news_seen") != Cfg("uplink_sha") && File.Exists(NewsFile))
            form.Shown += delegate { const string upd = "Updated: see What's new, bottom left."; Remember(upd, CGreen); toast.Say(upd, CGreen); };
    }

    // ---- Play: the game (every Terra Nova found on the PC, one picked), the one big button, where to start
    static void BuildPlay(Surface pg)
    {
        gameLine = new GameLine { Location = new Point(18, 14), Size = new Size(MW - 36 - 78, 30) };
        gameLine.Click += delegate { GamesMenu(gameLine); };
        pg.Controls.Add(gameLine);
        gameBtn = Ghost("Change", MW - 18 - 68, 14, 68);
        gameBtn.Click += delegate { GamesMenu(gameLine); };
        pg.Controls.Add(gameBtn);
        playBtn = new Big { Text = "PLAY", Fill = COrange, Ink = Color.FromArgb(30, 14, 0), Arrow = true, F = F22b, Location = new Point(18, MH - 16 - 62), Size = new Size(187, 62) };
        playBtn.Click += delegate { if (busy) BusyClick(); else Start(Mode.Play); };
        pg.Controls.Add(playBtn);
        missionBox = new Drop { Caption = "START AT", Location = new Point(18 + 187 + 14, MH - 16 - 51), Size = new Size(230, 51), Rows = 14 };
        missionBox.Changed += delegate { SaveOptions(); };
        pg.Controls.Add(missionBox);
        Btn saves = Ghost("Saves", missionBox.Right + 10, missionBox.Top + 10, 68);   // (START AT needs a free save slot: see SlotFreed)
        saves.Click += delegate { Saves(null); };
        pg.Controls.Add(saves);
        FillMissions();
        playLine = new LedLine { F = F12, Location = new Point(18, MH - 16 - 62 - 24), Size = new Size(MW - 36, 18) };   // (what PLAY would do now, or what it is doing: UxTick)
        pg.Controls.Add(playLine);
        BuildFail();                                          // (the failure card: moved to Co-op or Maps when one of theirs fails)
        pg.Controls.Add(failCard);
        installPanel = new InstallPanel { Location = new Point(18, FAIL_Y[0]), Size = new Size(574, 104), Visible = false };   // (same place: never both, see PanelTick)
        pg.Controls.Add(installPanel);
        pg.Look = delegate(Graphics g) { Hero(g, heroes[0]); if (!playBtn.Stop && !playBtn.Busy) Glow(g, Rectangle.Round(Logical(playBtn)), COrange); };
    }

    // ---- Co-op: host or join, the guest's gamepad; the session's line while one runs. (The 1v1 mode of Terra Nova
    // Coop is being redone: its place is kept, taped off, and nothing here starts it.)
    static void BuildCoop(Surface pg)
    {
        pg.Controls.Add(new Txt { Text = "Two players, one squad. Steam friends only.", Location = new Point(18, 14), Size = new Size(MW - 36, 20) });
        sessionRow = GhostBox(18, 44, MW - 36, 30, Color.FromArgb(48, 255, 255, 255), null);
        sessionRow.Visible = false;
        pg.Controls.Add(sessionRow);
        sessionLed = new Led { Location = new Point(12, 10), Size = new Size(10, 10), On = CDim };
        sessionRow.Controls.Add(sessionLed);
        sessionLabel = new Txt { Text = "No session.", Location = new Point(30, 0), Size = new Size(MW - 36 - 40, 30) };
        sessionRow.Controls.Add(sessionLabel);
        int ty = MH - 16 - 77, ry = ty - 12 - 30, tw = (MW - 36 - 12) / 2;
        Surface mode = GhostBox(18, ry, 122, 30, Color.FromArgb(48, 255, 255, 255), delegate(Graphics g) {
            Str(g, "Mode", F12, CSoft, 14, 7); Str(g, "Campaign", F12s, Color.White, 14 + StrW(g, "Mode", F12) + 8, 7); });
        pg.Controls.Add(mode);
        Rectangle slot = new Rectangle(18 + 122 + 12, ry, 128, 30);
        hostBtn = new CoopTile { Text = "HOST A GAME", Desc = "Your campaign, your saves. Invite a friend.", Accent = COrange, Location = new Point(18, ty), Size = new Size(tw, 77) };
        hostBtn.Click += delegate { if (busy) BusyClick(); else if (CoopWarned()) Start(Mode.Host); };
        pg.Controls.Add(hostBtn);
        joinBtn = new CoopTile { Text = "JOIN A FRIEND", Desc = "Take a seat in their squad.", Accent = CBlue, Location = new Point(18 + tw + 12, ty), Size = new Size(tw, 77) };
        joinBtn.Click += delegate { if (busy) BusyClick(); else if (CoopWarned()) Start(Mode.Join); };
        pg.Controls.Add(joinBtn);
        pg.Look = delegate(Graphics g) { Hero(g, heroes[1]); Tape(g, slot); };
    }

    // ---- Maps: the map viewer; its mission editor, a prototype (TN_EDITOR), off unless asked for. The editor works on
    // a copy of the game's data (see SandboxDir): the copy's folder can be opened, or the copy started again. Over
    // them, when an earlier beta's editor changed the game itself (LegacyEdits): how to put the game's files back
    static Surface legacyBox;

    static void BuildMaps(Surface pg)
    {
        pg.Controls.Add(new Txt { Text = "Every map of the game in 3D, without starting the game.", F = F12, Location = new Point(18, 14), Size = new Size(MW - 36, 20) });
        mapBtn = new Big { Text = "MAP VIEWER", Fill = CBlue, Ink = Color.FromArgb(2, 20, 46), F = F19b, Location = new Point(18, MH - 16 - 58), Size = new Size(239, 58) };
        mapBtn.Click += delegate { if (busy) BusyClick(); else Start(Mode.Maps); };
        pg.Controls.Add(mapBtn);
        legacyBox = GhostBox(18, MH - 16 - 86 - 10 - 46, MW - 36, 46, Color.FromArgb(160, CAmber), delegate(Graphics g) {
            using (Brush y = new SolidBrush(CAmber)) g.FillPolygon(y, new[] { new PointF(22, 13), new PointF(31, 30), new PointF(13, 30) });
            using (Brush d = new SolidBrush(CTapeInk)) { g.FillRectangle(d, 21, 19, 2, 5.5f); g.FillRectangle(d, 21, 26, 2, 2); }
            Str(g, "An earlier beta's mission editor changed your game's files.", F12s, CText, 44, 7);
            Str(g, (editTick.Checked ? "To put them back: open MAP VIEWER, then click" : "To put them back: turn the editor on, open MAP VIEWER, click") +
                " \"Put the game's files back\".", F11, CSoft, 44, 26);
        });
        legacyBox.Visible = false;
        pg.Controls.Add(legacyBox);
        Surface ed = GhostBox(18 + 239 + 14, MH - 16 - 86, 304, 86, Color.FromArgb(144, CTape), delegate(Graphics g) {
            using (Brush y = new SolidBrush(CTape)) g.FillPolygon(y, new[] { new PointF(22, 17), new PointF(31, 34), new PointF(13, 34) });
            using (Brush d = new SolidBrush(CTapeInk)) { g.FillRectangle(d, 21, 23, 2, 5.5f); g.FillRectangle(d, 21, 30, 2, 2); }
            Str(g, "Mission editor", F125, CText, 44, 9);
            float x = 44 + StrW(g, "Mission editor", F125) + 8, w = Spaced(g, "EXPERIMENTAL", F95b, Color.Empty, 0, 0, 1.2f);
            using (GraphicsPath p = Round(new RectangleF(x, 10, w + 10, 14), 2))
            using (Brush y = new SolidBrush(CTape)) g.FillPath(y, p);
            Spaced(g, "EXPERIMENTAL", F95b, CTapeInk, x + 5, 11, 1.2f);
            Str(g, "F6 in the map viewer.", F11, CSoft, 44, 28);
            Str(g, legacyEdits ? "Edits a copy: it no longer changes your game." : "Edits a copy: your game is never changed.", F11, CSoft, 44, 43);
        });
        pg.Controls.Add(ed);
        editTick = new Switch { Text = "Mission editor", PillOnly = true, Location = new Point(304 - 12 - 34, 16), Size = new Size(34, 20) };
        editTick.CheckedChanged += delegate { SaveOptions(); if (legacyBox.Visible) legacyBox.Dirty(); };
        ed.Controls.Add(editTick);
        Link openCopy = new Link { Text = "Open the copy", Ink = CBlue, Location = new Point(42, 62), Size = new Size(84, 18) };
        openCopy.Click += delegate { OpenSandbox(); };
        ed.Controls.Add(openCopy);
        Link resetCopy = new Link { Text = "Reset the copy…", Ink = CDim, Location = new Point(42 + 84 + 12, 62), Size = new Size(96, 18) };
        resetCopy.Click += delegate { ResetSandbox(); };
        ed.Controls.Add(resetCopy);
        pg.Look = delegate(Graphics g) { Hero(g, heroes[2]); if (!mapBtn.Stop && !mapBtn.Busy) Glow(g, Rectangle.Round(Logical(mapBtn)), CBlue); };
    }

    // ---- Display: the window and what shows over the view; the old school look's key and pixel size; the preset in
    // use and the way to the Graphics page
    static void BuildDisplay(Surface pg)
    {
        const int CW = 281, RH = 29, X = 13, IW = CW - 26;
        EventHandler save = delegate { SaveOptions(); };
        Surface c = Card(pg, "WINDOW", COrange, null, 18, 16, CW, 160);
        int y = 32;
        c.Controls.Add(new Txt { Text = "Mode", Location = new Point(X, y), Size = new Size(100, RH) });
        sizeBox = new Drop { Text = "Mode", Items = new List<string> { "1280 x 720", "1696 x 960", "1920 x 1080", "Fullscreen" }, Location = new Point(X + IW - 130, y + 3), Size = new Size(130, 23) };
        sizeBox.Changed += save;
        c.Controls.Add(sizeBox); y += RH;
        c.Controls.Add(new Txt { Text = "Frame limit", Location = new Point(X, y), Size = new Size(120, RH) });
        capBox = new Drop { Text = "Frame limit", Location = new Point(X + IW - 104, y + 3), Size = new Size(104, 23) };
        capBox.Changed += delegate { PickCap(); };
        c.Controls.Add(capBox); y += RH;
        fpsBox = Row(c, "Frame counter", X, y, IW, COrange, save); y += RH;
        c.Controls.Add(new Txt { Text = "Crosshair", Location = new Point(X, y), Size = new Size(120, RH) });      // (the look mode's)
        crossBox = new Drop { Text = "Crosshair", Items = new List<string> { "The game's", "A dot", "None" }, Location = new Point(X + IW - 104, y + 3), Size = new Size(104, 23) };
        crossBox.Changed += save;
        c.Controls.Add(crossBox);

        // the old school look's key (the look itself: a switch of the Graphics page, TN_OLDSCHOOL); its pixel size,
        // kept by Uplink itself (see ReadSharp)
        c = Card(pg, "OLD SCHOOL LOOK", COrange, null, 18 + CW + 12, 16, CW, 160);
        y = 32;
        c.Controls.Add(new Txt { Text = "Key", Location = new Point(X, y), Size = new Size(110, RH) });
        oldKeyBtn = Key(c, X + IW - 137, y, 137); oldKeyBtn.Click += delegate { AskKey(false); };
        y += RH;
        c.Controls.Add(new Txt { Text = "Pixels", Location = new Point(X, y), Size = new Size(46, RH) });
        sharpSeg = new Seg { Items = new[] { "1×", "2×", "3×", "Max" }, Text = "Pixels", Location = new Point(X + IW - 137, y + 3), Size = new Size(137, 23) };
        sharpSeg.Changed += delegate { WriteSharp(); };
        c.Controls.Add(sharpSeg);
        sharpKeyBtn = Key(c, X + IW - 137 - 8 - 54, y, 54); sharpKeyBtn.Click += delegate { AskKey(true); };
        y += RH;
        c.Controls.Add(new Txt { Text = "Turn the look on or off on the Graphics page.", F = F11, Ink = CDim, Location = new Point(X, y + 6), Size = new Size(IW, 20) });

        // the look (old school, HUD colours, Uplink's extras): on the Graphics page; here the preset in use and the way there
        igGfxCard = Card(pg, "GRAPHICS", COrange, null, 18, 188, MW - 36, 178);
        Action<Graphics> card = igGfxCard.Look;
        igGfxCard.Look = delegate(Graphics g) {
            card(g);
            int i = Array.IndexOf(PRESET_IDS, PresetNow());
            Str(g, "Preset", F11, CDim, 13, 36);
            Spaced(g, PRESET_NAMES[i].ToUpperInvariant(), F16b, Color.White, 13, 52, 1.2f);
            Str(g, PRESET_LINES[i], F115, CSoft, 13, 78);
            StrIn(g, "Old school look, HUD colours and Uplink's extras, each with a preview.", F11, CDim,
                new RectangleF(13, 102, 236, 34), TFWrap);
            DrawCover(g, PvImage("preset_" + (i < 4 ? PRESET_IDS[i] : "modern") + ".jpg"), new RectangleF(MW - 36 - 13 - 296, 13, 296, 152), i == 4);
        };
        Btn go = Key(igGfxCard, 13, 137, 140, 28, "Graphics page");
        go.Click += delegate { ShowPage(P_GRAPHICS); };
    }

    // ---- Squad: the orders and the squadmates' subtitles
    static void BuildSquad(Surface pg)
    {
        const int X = 13, RH = 29;
        EventHandler save = delegate { SaveOptions(); };
        // squad orders on one button, held: Uplink's order wheel (off unless asked; TN_ORDER_WHEEL, TN_ORDER_KEY)
        Surface c = Card(pg, "ORDERS", CBlue, null, 18, 16, MW - 36, 74 + RH);
        wheelTick = Row(c, "Order wheel", X, 32, 296, CBlue, save);
        wheelKeyBtn = Key(c, X + 296 - 38 - 92, 32, 92); wheelKeyBtn.Click += delegate { AskOrderKey(); };
        Btn custom = Key(c, X + 296 - 38 - 92 - 8 - 74, 32, 74);
        custom.Text = "Customise"; custom.Line = CBlue; custom.Ink = Color.FromArgb(156, 196, 255);
        custom.Click += delegate { ShowPage(P_WHEEL); };
        // the squad keeps the last order until the next one, the order wheel's and the game's own orders (its COMM
        // panel, its keys), with or without the wheel (live\strict.py: TN_STRICT_ORDERS, on unless turned off)
        strictTick = Row(c, "Strict orders", X + 296 + 26, 32, MW - 36 - 13 - (X + 296 + 26), CBlue, save);
        // units called back walk over a gentle slope instead of going round the hill (the bridge's slope prices for the
        // game's route finder, the enemy's routes too; and far points walked to on a straight way, strict.py: TN_ROUTES,
        // on unless turned off)
        routesTick = Row(c, "Shorter squad routes", X, 32 + RH, 296, CBlue, save);

        // the squadmates' radio lines, under the crosshair (TN_SUBTITLES), and their size (see BuildAccessibility)
        c = Card(pg, "SUBTITLES", CBlue, null, 18, 102 + RH, MW - 36, 74);
        subsTick = Row(c, "Squadmates' subtitles", X, 32, 262, CBlue, save);
        c.Controls.Add(new Txt { Text = "Subtitle size", Location = new Point(X + 262 + 22, 32), Size = new Size(88, RH) });
        subSizeSeg = new Seg { Items = new[] { "Normal", "Large", "Larger" }, Text = "Subtitle size", Location = new Point(MW - 36 - 13 - 168, 35), Size = new Size(168, 23) };
        subSizeSeg.Changed += save;
        c.Controls.Add(subSizeSeg);
    }

    // ---- Sound: the game's music device (TN+'s "music": see Music) and whether the AWE32 ROM that AWE32 needs is
    // where TN+ looks for it
    static void BuildSound(Surface pg)
    {
        const int X = 13, RH = 29;
        Surface c = Card(pg, "MUSIC", COrange, null, 18, 16, MW - 36, 102);
        c.Controls.Add(new Txt { Text = "Music device", Location = new Point(X, 32), Size = new Size(110, RH) });
        musicBox = new Drop { Text = "Music", Items = new List<string>(MUSIC_NAMES), Location = new Point(X + 116, 35), Size = new Size(130, 23) };
        musicBox.Changed += delegate { PickMusic(); };
        c.Controls.Add(musicBox);
        aweLed = new LedLine { Text = "AWE32 ROM not found", F = F12, Location = new Point(X, 61), Size = new Size(MW - 36 - 13 - 78 - 62 - X, RH) };
        c.Controls.Add(aweLed);
        aweUse = Key(c, MW - 36 - 13 - 70 - 8 - 54, 64, 54, 23, "Use it");
        aweUse.Click += delegate { if (aweSeen != null) AweTake(aweSeen); };
        aweUse.Visible = false;
        aweBtn = Key(c, MW - 36 - 13 - 70, 64, 70, 23, "Browse…");
        aweBtn.Click += delegate { AweBrowse(); };
        ToolTip tip = new ToolTip { AutoPopDelay = 12000 };
        foreach (Control t in new Control[] { aweLed, aweBtn, aweUse }) tip.SetToolTip(t, AWE_TIP);
    }

    // ---- Graphics: a preset (five tiles), the switches it sets, and a picture of what the pointer or the keyboard is
    // on: a switch off and on at the same instant, or a preset's look. A preset picked sets the switches; a switch
    // changed afterwards makes it Custom. Kept as gfx_preset (and told to Uplink: TN_GFX_PRESET, its Esc menu has the
    // same five, scripts\uplink_menu.gd PRESETS); an ini without it: Custom if it holds switches of an earlier
    // launcher (they are never changed), else a new installation, Modern.
    static readonly string[] PRESET_IDS = { "original", "classic", "modern", "light", "custom" };
    static readonly string[] PRESET_NAMES = { "Original", "Classic+", "Modern", "Light", "Custom" };
    static readonly string[] PRESET_LINES = { "As in 1996", "Old look, small extras", "Everything on", "For older PCs", "Your own mix" };
    // each preset's switches, in GFX_KEYS' order (ini keys: old_school, hud_colours, fx_<the rest>)
    static readonly string[] GFX_KEYS = { "old_school", "hud_colours", "marks", "lights", "cloud_shadows", "look_down", "cliffs", "stars", "tracks", "smoke", "mirror" };
    static readonly int[][] PRESET_VALUES = {
        new[] { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0 },      // Original: the game's look; the deeper look down stays (seen only past 45 degrees)
        new[] { 1, 0, 1, 1, 0, 1, 0, 0, 1, 0, 0 },      // Classic+: old school with marks, light from shots, footprints
        new[] { 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 },      // Modern: everything
        new[] { 0, 1, 1, 1, 0, 1, 0, 1, 0, 0, 0 } };    // Light: the costliest off (measured: see the commit)
    // what each switch shows in the preview: its name and one line
    static readonly Dictionary<string, string[]> PV_TEXT = new Dictionary<string, string[]> {
        { "old_school", new[] { "Old school look", "The game's own pixels and palette over Uplink's view." } },
        { "hud_colours", new[] { "Uplink HUD colours", "An orange energy bar and a light blue armour indicator." } },
        { "marks", new[] { "Impact marks", "Shots leave scorch marks where they hit." } },
        { "lights", new[] { "Light from shots", "Gun flashes, bolts and blasts light up what is around them." } },
        { "cloud_shadows", new[] { "Cloud shadows", "The sky's clouds cast drifting shadows on the ground." } },
        { "look_down", new[] { "Look further down", "Look down past the game's 45 degrees and see your own legs and feet." } },
        { "cliffs", new[] { "Unstretched cliffs", "Steep faces textured along the slope, not stretched tiles." } },
        { "stars", new[] { "Sharp stars", "Stars in airless skies as clean round points, not smeared pixels." } },
        { "tracks", new[] { "Footprints, tracks", "Suits and mechs leave footprints, vehicles leave tracks." } },
        { "smoke", new[] { "Thick smoke", "Smoke grenades make a billowing cloud, not a few dark puffs." } },
        { "mirror", new[] { "Water mirror", "Water reflects the hills and trees around it." } } };
    static PresetTile[] presetTiles = new PresetTile[5];
    static Switch[] gfxSw = new Switch[11];                // GFX_KEYS' switches (oldBox, hudTick, fxTicks)
    static bool presetting;                                   // the switches set by a preset: not the player's change
    static Surface pvCard, igGfxCard;
    static string pvKey;                                      // what the preview shows (null: the preset in use)
    static System.Windows.Forms.Timer pvTimer;
    static Dictionary<Control, string> pvOf = new Dictionary<Control, string>();
    static Dictionary<string, Image> pvImages = new Dictionary<string, Image>();

    static void BuildGraphics(Surface pg)
    {
        const int X = 13;
        Surface c = Card(pg, "GRAPHICS PRESET", COrange, "Point at one to see it", 18, 16, MW - 36, 106);
        const int TW = (MW - 36 - 2 * X - 4 * 8) / 5;
        for (int i = 0; i < 5; i++)
        {
            int k = i;
            presetTiles[i] = new PresetTile { Text = PRESET_NAMES[i], Line = PRESET_LINES[i], Location = new Point(X + i * (TW + 8), 34), Size = new Size(TW, 60) };
            presetTiles[i].Click += delegate { PickPreset(k); };
            c.Controls.Add(presetTiles[i]);
            Hover(presetTiles[i], "preset_" + PRESET_IDS[i]);
        }
        // the switches, three columns of three rows, a line under them; the old school look and the HUD colours lead (the
        // In game page keeps the old school key and its pixel size)
        c = Card(pg, "WHAT IT SETS", COrange, "Changing one switches to Custom", 18, 134, MW - 36, 154);
        string[] order = { "old_school", "hud_colours", "cloud_shadows", "marks", "lights", "tracks", "look_down", "cliffs", "stars" };
        const int SW = (MW - 36 - 2 * X - 2 * 16) / 3;
        EventHandler changed = delegate { GfxTouched(); SaveOptions(); };
        for (int i = 0; i < order.Length; i++)
        {
            int at = Array.IndexOf(GFX_KEYS, order[i]);
            Switch s = Row(c, PV_TEXT[order[i]][0], X + (SW + 16) * (i % 3), 32 + 29 * (i / 3), SW, COrange, changed);
            gfxSw[at] = s;
            Hover(s, order[i]);
            if (order[i] == "old_school") oldBox = s;
            else if (order[i] == "hud_colours") hudTick = s;
            else fxTicks[Array.IndexOf(FX, order[i])] = s;
        }
        // two more of Uplink's extras, set by the presets too (fx_smoke, fx_mirror; also in Uplink's Esc menu)
        gfxSw[9] = smokeTick = Row(c, PV_TEXT["smoke"][0], X, 32 + 29 * 3, SW, COrange, changed);
        gfxSw[10] = mirrorTick = Row(c, PV_TEXT["mirror"][0], X + SW + 16, 32 + 29 * 3, SW, COrange, changed);
        Hover(smokeTick, "smoke");
        Hover(mirrorTick, "mirror");

        // the preview: a picture of the switch off and on, or of the preset
        pvCard = new Surface { Location = new Point(18, 300), Size = new Size(MW - 36, 184) };
        pvCard.Look = PreviewLook;
        pg.Controls.Add(pvCard);
        pvCard.VisibleChanged += delegate { PvAnimSync(); if (!pvCard.Visible) PvRelease(); };
        form.Resize += delegate { PvAnimSync(); };
        form.Activated += delegate { pvAway = false; PvAnimSync(); };
        form.Deactivate += delegate { pvAway = !form.Bounds.Contains(Cursor.Position); PvAnimSync(); };
        pvTimer = new System.Windows.Forms.Timer { Interval = 220 };
        pvTimer.Tick += delegate {                            // (the pointer left: what has the keyboard, else the preset)
            pvTimer.Stop();
            string k = null;
            foreach (KeyValuePair<Control, string> kv in pvOf) { Drawn d = kv.Key as Drawn; if (d != null && d.KeyFocus) k = kv.Value; }
            PreviewShow(k);
        };
    }

    static void Hover(Control c, string key)
    {
        pvOf[c] = key;
        c.MouseEnter += delegate { PreviewShow(key); };
        c.GotFocus += delegate { PreviewShow(key); };
        c.MouseLeave += delegate { pvTimer.Stop(); pvTimer.Start(); };
        c.LostFocus += delegate { pvTimer.Stop(); pvTimer.Start(); };
    }

    static void PreviewShow(string key)
    {
        if (pvTimer != null) pvTimer.Stop();
        if (pvCard == null) return;
        pvAway = false;                                       // (pointed at again)
        if (pvKey != key)
        {
            pvKey = key;
            pvAnimKey = null;                                 // (a new one starts from its first frame)
            pvCard.Live = null;
            pvCard.Dirty();
        }
        PvAnimSync();
    }

    static void PreviewLook(Graphics g)
    {
        float w = MW - 36, h = 184;
        using (GraphicsPath p = Round(new Rectangle(0, 0, (int)w - 1, (int)h - 1), 7))
        using (Brush b = new SolidBrush(CPanel))
        using (Pen l = new Pen(CLine))
        { g.FillPath(b, p); g.DrawPath(l, p); }
        string key = pvKey ?? "preset_" + PresetNow();
        RectangleF all = new RectangleF(13, 32, w - 26, h - 32 - 13);
        if (key.StartsWith("preset_"))
        {
            int i = Array.IndexOf(PRESET_IDS, key.Substring(7));
            float tw = Spaced(g, PRESET_NAMES[i].ToUpperInvariant(), F10b, COrange, 13, 11, 1.2f);
            Str(g, PRESET_LINES[i] + (pvKey == null ? "  ·  in use" : ""), F11, CDim, 13 + tw + 10, 10);
            DrawCover(g, PvImage("preset_" + (i < 4 ? PRESET_IDS[i] : "modern") + ".jpg"), all, i == 4);
            if (i == 4) StrIn(g, "Your own mix: point at a switch to see what it does.", F125, CText, all, TFMid);
            return;
        }
        string[] t = PV_TEXT[key];
        float tw2 = Spaced(g, t[0].ToUpperInvariant(), F10b, COrange, 13, 11, 1.2f);
        Str(g, t[1], F11, CDim, 13 + tw2 + 10, 10);
        for (int k = 0; k < 2; k++)
        {
            RectangleF r = PvHalf(k);
            DrawCover(g, PvImage(key + (k == 0 ? "_off.jpg" : "_on.jpg")), r, false);
            PvChip(g, r, k, k == 0 ? "OFF" : "ON", false);
        }
    }

    // the preview's two pictures (OFF left, ON right), in the card's units
    static RectangleF PvHalf(int k)
    {
        float w = MW - 36, h = 184, aw = w - 26, iw = (aw - 10) / 2f;
        return new RectangleF(13 + k * (iw + 10), 32, iw, h - 32 - 13);
    }

    static void PvChip(Graphics g, RectangleF r, int k, string chip, bool stop)
    {
        float cw = Spaced(g, chip, F95b, Color.Empty, 0, 0, 1.2f) + 14;
        using (GraphicsPath p = Round(new RectangleF(r.X + 8, r.Y + 8, cw, 18), 3))
        using (Brush b = new SolidBrush(stop ? Color.FromArgb(230, 120, 40, 20) : Color.FromArgb(214, 8, 17, 15))) g.FillPath(b, p);
        Spaced(g, chip, F95b, stop ? Color.White : k == 0 ? CSoft : COrange, r.X + 15, r.Y + 11, 1.2f);
    }

    // Animated previews, for what a still can't show: <key>_anim.jpg in previews\, its frames stacked top to bottom (each
    // as wide as the strip), shown from the start while the switch is pointed at or has the keyboard, nothing played
    // otherwise. Each table gives, frame by frame of the loop, the strip's frame for OFF and for ON (and where OFF is held
    // at the game's stop while ON goes on); a strip that doesn't fit its table (or can't be read) leaves the two stills.
    class PvAnim
    {
        public int Frames, Fps;
        public int[] Off, On;
        public bool[] Stop;                                   // look down: OFF held at the game's stop, ON past it
    }
    // (look down: one walk of LOOKDOWN_N frames with the view tilted down and up again, then the OFF view's own frames
    // for the steps where ON is past the game's stop (OFF held there, the walk going on); cloud shadows: the view without
    // them, then 48 frames of one whole turn of the cloud cover)
    const int LOOKDOWN_N = 144, LOOKDOWN_FROM = 36, LOOKDOWN_TO = 103;
    static readonly Dictionary<string, PvAnim> PV_ANIM = new Dictionary<string, PvAnim> {
        { "cloud_shadows", PvCloud(48, 12) },
        { "look_down", PvWalk(LOOKDOWN_N, LOOKDOWN_FROM, LOOKDOWN_TO, 20) },
        { "lights", PvPair(LIGHTS_N, 20) } };
    const int LIGHTS_N = 100;

    // the same shots filmed twice: n frames without the effect (OFF), then n frames with it (ON)
    static PvAnim PvPair(int n, int fps)
    {
        PvAnim a = new PvAnim { Frames = 2 * n, Fps = fps, Off = new int[n], On = new int[n] };
        for (int i = 0; i < n; i++) { a.Off[i] = i; a.On[i] = n + i; }
        return a;
    }

    // the cloud shadows: frame 0 the view without them, then a loop of them drifting over it (one whole turn of the sky)
    static PvAnim PvCloud(int n, int fps)
    {
        PvAnim a = new PvAnim { Frames = n + 1, Fps = fps, Off = new int[n], On = new int[n] };
        for (int i = 0; i < n; i++) a.On[i] = i + 1;
        return a;
    }

    // a walk of n frames with the view going down and up again (ON: frames 0 to n-1); from step "from" to "to" (not
    // included) ON is past the game's stop and OFF shows its own frames, held at the stop (n, n+1...), else ON's
    static PvAnim PvWalk(int n, int from, int to, int fps)
    {
        PvAnim a = new PvAnim { Frames = n + to - from, Fps = fps, Off = new int[n], On = new int[n], Stop = new bool[n] };
        for (int i = 0; i < n; i++)
        {
            a.On[i] = i;
            a.Stop[i] = i >= from && i < to;
            a.Off[i] = a.Stop[i] ? n + i - from : i;
        }
        return a;
    }

    // an animation's frames: its strip read once into one picture (a frame is a band of it), kept while the Graphics
    // page is up and let go when it is left (a long strip is tens of MB once read)
    class PvStrip { public Bitmap Img; public int H; }
    static Dictionary<string, PvStrip> pvFrames = new Dictionary<string, PvStrip>();
    static System.Windows.Forms.Timer pvAnimTimer;
    static string pvAnimKey;                                  // the animation playing (null: none)
    static int pvAnimT0, pvAnimAt = -1;

    // its frames (null: no strip, or one that doesn't fit: the stills stay)
    static PvStrip PvFrames(string key)
    {
        PvStrip fr;
        if (pvFrames.TryGetValue(key, out fr)) return fr;
        pvFrames[key] = null;
        PvAnim a = PV_ANIM[key];
        Image strip = null;
        Bitmap img = null;
        try
        {
            string f = Path.Combine(Path.Combine(UplinkDir, "launcher"), Path.Combine("previews", key + "_anim.jpg"));
            if (File.Exists(f)) strip = Image.FromStream(new MemoryStream(File.ReadAllBytes(f)));
        }
        catch { }
        try
        {
            if (strip == null)
            {
                Stream s = typeof(Uplink).Assembly.GetManifestResourceStream("previews." + key + "_anim.jpg");
                if (s != null) strip = Image.FromStream(s);
            }
            if (strip == null || a.Frames < 1 || strip.Height % a.Frames != 0) return null;
            foreach (int i in a.Off) if (i < 0 || i >= a.Frames) return null;
            foreach (int i in a.On) if (i < 0 || i >= a.Frames) return null;
            int w = strip.Width, h = strip.Height / a.Frames;
            if (w < 16 || h < 8 || w > 4 * h) return null;    // (not frames of a preview: the stills)
            img = new Bitmap(w, strip.Height, System.Drawing.Imaging.PixelFormat.Format24bppRgb);
            using (Graphics g = Graphics.FromImage(img))
            {
                g.CompositingMode = CompositingMode.SourceCopy;
                g.InterpolationMode = InterpolationMode.NearestNeighbor;
                g.DrawImage(strip, new Rectangle(0, 0, w, strip.Height), 0, 0, w, strip.Height, GraphicsUnit.Pixel);
            }
            fr = new PvStrip { Img = img, H = h };
            pvFrames[key] = fr;
            return fr;
        }
        catch (Exception e)
        {
            Log("preview " + key + ": " + e.Message);
            if (img != null) img.Dispose();
            return null;
        }
        finally { if (strip != null) strip.Dispose(); }
    }

    // the strips let go (the Graphics page left): read again when pointed at next time
    static void PvRelease()
    {
        foreach (PvStrip s in pvFrames.Values) if (s != null) s.Img.Dispose();
        pvFrames.Clear();
    }

    // plays the animation of what the preview shows, only while it can be seen (its page up, the window not minimized)
    // and the pointer or the keyboard is on it (the launcher left for another window with the pointer elsewhere: paused
    // until it comes back); else no timer runs
    static bool pvAway;
    static void PvAnimSync()
    {
        string key = null;
        if (pvCard != null && pvKey != null && PV_ANIM.ContainsKey(pvKey) && pvCard.Visible && form != null &&
            form.WindowState != FormWindowState.Minimized && !pvAway && PvFrames(pvKey) != null)
            key = pvKey;
        if (key == pvAnimKey) return;
        pvAnimKey = key;
        pvAnimAt = -1;
        if (pvAnimTimer == null)
        {
            pvAnimTimer = new System.Windows.Forms.Timer();
            pvAnimTimer.Tick += delegate { PvAnimTick(); };
        }
        pvAnimTimer.Stop();
        if (key != null)
        {
            pvAnimT0 = Environment.TickCount;
            pvAnimTimer.Interval = Math.Max(15, 1000 / PV_ANIM[key].Fps / 2);    // (twice a frame: steady steps)
            pvAnimTimer.Start();
        }
        pvCard.Live = key == null ? null : (Action<Graphics>)PreviewLive;
        PvAnimDirty();
    }

    static void PvAnimTick()
    {
        if (pvAnimKey == null) { pvAnimTimer.Stop(); return; }
        if (!pvCard.Visible || form.WindowState == FormWindowState.Minimized || pvAway) { PvAnimSync(); return; }
        int at = PvAnimFrame();
        if (at == pvAnimAt) return;
        pvAnimAt = at;
        PvAnimDirty();
    }

    static int PvAnimFrame()
    {
        PvAnim a = PV_ANIM[pvAnimKey];
        long ms = unchecked((uint)(Environment.TickCount - pvAnimT0));
        return (int)(ms * a.Fps / 1000 % a.On.Length);
    }

    static void PvAnimDirty()
    {
        if (pvCard == null) return;
        RectangleF r = RectangleF.Union(PvHalf(0), PvHalf(1));
        pvCard.Invalidate(Rectangle.Round(new RectangleF(r.X * K - 2, r.Y * K - 2, r.Width * K + 4, r.Height * K + 4)), false);
    }

    static void PreviewLive(Graphics g)
    {
        if (pvAnimKey == null || pvAnimKey != pvKey) return;
        PvStrip fr = PvFrames(pvAnimKey);
        if (fr == null) return;
        PvAnim a = PV_ANIM[pvAnimKey];
        int t = pvAnimAt < 0 ? PvAnimFrame() : pvAnimAt;
        for (int k = 0; k < 2; k++)
        {
            RectangleF r = PvHalf(k);
            int f = k == 0 ? a.Off[t] : a.On[t];
            DrawCover(g, fr.Img, new Rectangle(0, f * fr.H + 1, fr.Img.Width, fr.H - 2), r, false);   // (a row in: no line of the next frame)
            bool stop = k == 0 && a.Stop != null && a.Stop[t];             // (OFF held at the game's stop: said so)
            if (stop)
                using (GraphicsPath p = Round(new RectangleF(r.X + 1, r.Y + 1, r.Width - 2, r.Height - 2), 5))
                using (Pen l = new Pen(Color.FromArgb(230, 120, 40, 20), 2f)) g.DrawPath(l, p);
            PvChip(g, r, k, k == 0 ? (stop ? "OFF  ·  STOPS HERE" : "OFF") : "ON", stop);
        }
    }

    // a picture over a place, cut to fill it (not squeezed), corners rounded; dimmed (Custom's) or "no picture"
    static void DrawCover(Graphics g, Image img, RectangleF r, bool dim)
    {
        DrawCover(g, img, img == null ? Rectangle.Empty : new Rectangle(0, 0, img.Width, img.Height), r, dim);
    }

    // ... of a part of a picture (src: an animation's frame in its strip)
    static void DrawCover(Graphics g, Image img, Rectangle src, RectangleF r, bool dim)
    {
        GraphicsState st = g.Save();
        using (GraphicsPath p = Round(r, 5))
        {
            g.SetClip(p);
            if (img == null)
            {
                using (Brush b = new SolidBrush(Color.FromArgb(10, 20, 18))) g.FillPath(b, p);
                g.Restore(st);
                StrIn(g, "No picture", F11, CDim, r, TFMid);
                return;
            }
            float k = Math.Max(r.Width / src.Width, r.Height / src.Height), w = src.Width * k, h = src.Height * k;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            using (System.Drawing.Imaging.ImageAttributes ia = new System.Drawing.Imaging.ImageAttributes())
            {
                ia.SetWrapMode(WrapMode.TileFlipXY);                  // (no grey seam at the edges)
                g.DrawImage(img, Rectangle.Round(new RectangleF(r.X + (r.Width - w) / 2f, r.Y + (r.Height - h) / 2f, w, h)), src.X, src.Y, src.Width, src.Height, GraphicsUnit.Pixel, ia);
            }
            if (dim) using (Brush b = new SolidBrush(Color.FromArgb(170, 8, 17, 15))) g.FillPath(b, p);
            using (Pen l = new Pen(Color.FromArgb(40, 255, 255, 255))) g.DrawPath(l, p);
        }
        g.Restore(st);
    }

    // the preview pictures: Uplink's own (components\uplink\launcher\previews: new pictures come with an Uplink
    // update), else the copy built into this exe (build.bat: previews\*.jpg)
    static Image PvImage(string name)
    {
        Image img;
        if (pvImages.TryGetValue(name, out img)) return img;
        try
        {
            string f = Path.Combine(Path.Combine(UplinkDir, "launcher"), Path.Combine("previews", name));
            if (File.Exists(f)) img = Image.FromStream(new MemoryStream(File.ReadAllBytes(f)));
        }
        catch { }
        try
        {
            Stream s = img == null ? typeof(Uplink).Assembly.GetManifestResourceStream("previews." + name) : null;
            if (s != null) img = Image.FromStream(s);
        }
        catch { }
        pvImages[name] = img;
        return img;
    }

    static bool HadGfx()
    {
        if (Cfg("old_school") != "" || Cfg("hud_colours") != "") return true;
        foreach (string f in FX) if (Cfg("fx_" + f) != "") return true;
        return false;
    }

    // the preset in use: the one saved; none yet: Custom over an earlier launcher's switches, Modern for a new one
    static string PresetNow()
    {
        string p = Cfg("gfx_preset");
        return Array.IndexOf(PRESET_IDS, p) >= 0 ? p : HadGfx() ? "custom" : "modern";
    }

    // The old school water's ripples have no switch of their own (no row here, none in Uplink's menu): Original has none,
    // as the game of 1996, the other presets have them, Custom keeps them as they were (water_ripples, kept at each change
    // of preset, here and in Uplink's menu, taken over with its other settings). Told to Uplink (TN_WATER_RIPPLES). An
    // ini of an earlier launcher (none kept): none in Original, on otherwise.
    static bool Ripples()
    {
        string p = PresetNow();
        if (p == "original") return false;
        return p != "custom" || Cfg("water_ripples") != "0";
    }

    static void PickPreset(int i)
    {
        Set("water_ripples", (i < PRESET_VALUES.Length ? PRESET_IDS[i] != "original" : Ripples()) ? "1" : "0");
        Set("gfx_preset", PRESET_IDS[i]);
        if (i < PRESET_VALUES.Length)
        {
            presetting = true;
            for (int j = 0; j < GFX_KEYS.Length; j++) gfxSw[j].Checked = PRESET_VALUES[i][j] == 1;
            presetting = false;
        }
        PresetUi();
        SaveOptions();
    }

    // a switch changed by the player: the preset becomes Custom (the switches stay as they are)
    static void GfxTouched()
    {
        if (loading || presetting || PresetNow() == "custom") return;
        Set("water_ripples", Ripples() ? "1" : "0");          // (the preset's water ripples stay: see Ripples)
        Set("gfx_preset", "custom");
        PresetUi();
    }

    static void PresetUi()
    {
        string p = PresetNow();
        for (int i = 0; i < presetTiles.Length; i++)
            if (presetTiles[i] != null) { presetTiles[i].On = PRESET_IDS[i] == p; presetTiles[i].Invalidate(); }
        if (pvCard != null && (pvKey == null || pvKey.StartsWith("preset_"))) pvCard.Dirty();
        if (igGfxCard != null) igGfxCard.Dirty();
    }

    // ---- Settings: the window, the mouse, the game's keys, the tools; what is installed; the folder; updates; links
    static void BuildSettings(Surface pg)
    {
        const int CW = 281, RH = 29, X = 13, IW = CW - 26;
        EventHandler save = delegate { SaveOptions(); };
        // the game: its folder; the intro skipped; the cheats (off unless asked for; see Cheats); the saves
        Surface c = Card(pg, "GAME", COrange, null, 18, 16, MW - 36, 102);
        gameLine2 = new GameLine { Location = new Point(X, 32), Size = new Size(MW - 36 - 26 - 78, RH) };
        gameLine2.Click += delegate { GamesMenu(gameLine2); };
        c.Controls.Add(gameLine2);
        gameBtn2 = Key(c, MW - 36 - 13 - 70, 32, 70, 23, "Change");
        gameBtn2.Click += delegate { GamesMenu(gameLine2); };
        // the Looking Glass logo and the opening film skipped at the game's start
        introBox = Row(c, "Skip the intro videos", X, 64, 240, COrange, save);
        cheatTick = Row(c, "Cheats", X + 240 + 26, 64, 150, COrange, delegate {
            if (loading) return;
            SaveOptions(); FillMissions(); SaveOptions();     // (the list changes with it, and the mission picked with the list)
            ControlsLoad();
            Cmd nk = FindCmd("noclip");
            Status(cheatTick.Checked ? "Cheats on: START AT lists every mission. In a solo mission, " + (nk != null && nk.Sc > 0 ? ScanName(nk.Sc) : "the noclip key") +
                " turns noclip on and off." : "Cheats off: START AT lists the missions you have reached.", cheatTick.Checked ? CAmber : CGreen);
        });
        Key(c, MW - 36 - 13 - 70, 67, 70, 23, "Saves").Click += delegate { Saves(null); };

        int ay = BuildAccessibility(pg, 130) + 12;

        c = Card(pg, "UPDATES", COrange, null, 18, ay, CW, 124);
        verLabel = new LedLine { Text = "Uplink " + VerFull(VERSION), Location = new Point(X, 30), Size = new Size(IW, 27) };
        c.Controls.Add(verLabel);
        UpdSettingsRow(c, X, 54, IW);                         // Beta updates (RELEASE CHANNELS)
        checkBtn = Key(c, X, 84, 123, 28, "Check now");
        checkBtn.Click += delegate { UpdCheckNow(); };
        Key(c, X + 123 + 9, 84, 123, 28, "What's new").Click += delegate { WhatsNew(); };

        // the tools, each on its key (the rest: More)
        c = Card(pg, "TOOLS", COrange, null, 18 + CW + 12, ay, CW, 124);
        Key(c, X, 34, 123, 28, "Open the folder").Click += delegate { Process.Start("explorer.exe", "\"" + Root + "\""); };
        Key(c, X + 123 + 9, 34, 123, 28, "Repair").Click += delegate { Repair(); };
        toolsBtn = Key(c, X, 34 + 36, 123 + 9 + 123, 28, "More…");
        toolsBtn.Click += delegate { ToolsMenu().Show(toolsBtn, new Point(0, toolsBtn.Height + 2)); };
        ay += 124 + 12;

        // the benchmark (a recorded fight replayed by Uplink alone, data\benchmark_stress) and the recordings (demos,
        // clips), each on its key (the rest of the demos: More, Demos and benchmark). The benchmark is also in Uplink's
        // Esc menu, Options
        c = Card(pg, "BENCHMARK AND RECORDINGS", COrange, null, 18, ay, MW - 36, 98);
        benchText = new Txt { Text = "", F = F115, Ink = CDim, Location = new Point(X, 30), Size = new Size(MW - 36 - 26, RH) };
        c.Controls.Add(benchText);
        benchBtn = Key(c, X, 60, 175, 28, "Run the benchmark");
        benchBtn.Click += delegate { BenchRun(); };
        Key(c, X + 186, 60, 175, 28, "Results").Click += delegate { BenchShow(); };
        Key(c, X + 372, 60, 175, 28, "Recordings").Click += delegate { Recordings(); };
        ay += 98 + 12;

        // what is installed: green lights
        c = Card(pg, "INSTALLED", CBlue, null, 18, ay, MW - 36, 98);
        string[] names = { "Uplink", "Godot " + GODOT_VER, "Terra Nova Plus", "Terra Nova Plus (co-op)", "Python", "Steam (co-op only)" };
        int[] cell = { 0, 1, 2, 4, 3, 5 };
        leds = new LedLine[names.Length];
        for (int i = 0; i < names.Length; i++)
        {
            leds[i] = new LedLine { Text = names[i], Tag = names[i], Location = new Point(X + 190 * (cell[i] % 3), 32 + 27 * (cell[i] / 3)), Size = new Size(176, 27) };
            c.Controls.Add(leds[i]);
        }
        ay += 98 + 12;

        c = Card(pg, "COMMUNITY", CBlue, null, 18, ay, MW - 36, 74);
        c.Controls.Add(new Txt { Text = "Questions, co-op partners, bug reports.", F = F115, Ink = CDim, Location = new Point(X, 32), Size = new Size(260, RH) });
        Key(c, MW - 36 - 13 - 3 * 88 + 9, 33, 79, 28, "Discord").Click += delegate { Open(DISCORD); };
        Key(c, MW - 36 - 13 - 2 * 88 + 9, 33, 79, 28, "GitHub").Click += delegate { Open("https://github.com/" + UPLINK_REPO); };
        Key(c, MW - 36 - 13 - 88 + 9, 33, 79, 28, "Report a bug").Click += delegate { ReportAsk(); };
        ScrollPage(pg);
    }

    // ---- Settings > ACCESSIBILITY: the squadmates' subtitles (TN_SUBTITLES; their radio lines, under the crosshair),
    // their size (TN_SUBTITLE_SIZE 0-2: Normal, Large, Larger) and the colour-blind mode (TN_COLOUR_VISION: protan,
    // deutan, tritan; none: off), Uplink's colour_vision.gd. All off / Normal unless asked for. The same in Uplink's
    // Esc menu (Accessibility), at once there, taken over from viewer.cfg as its other settings (AdoptAccessibility).
    static Seg subSizeSeg;
    static Surface accCard;
    static Drop cvBox;
    static Txt cvNote;
    static readonly string[] CV_MODES = { "", "protan", "deutan", "tritan" };
    static readonly string[] CV_NAMES = { "Off", "Protanopia", "Deuteranopia", "Tritanopia" };
    static readonly string[] CV_NOTES = {
        "Uplink's marks in the game's colours.",
        "Red-green (red weak): target green turns cyan, hostile red turns raspberry.",
        "Red-green (green weak): target green turns cyan, hostile red turns magenta.",
        "Blue-yellow: target green turns yellow-green." };
    static Switch cvTick;                                      // Enemy triangles (TN_CV_TRIANGLES), off unless asked for

    // the card at y on the Settings page; returns its bottom
    static int BuildAccessibility(Surface pg, int y)
    {
        const int X = 13, RH = 29, H = 122;
        EventHandler save = delegate { SaveOptions(); };
        Surface c = accCard = Card(pg, "ACCESSIBILITY", CBlue, null, 18, y, MW - 36, H);
        c.Controls.Add(new Txt { Text = "Colour-blind mode", Location = new Point(X, 32), Size = new Size(160, RH) });
        cvBox = new Drop { Text = "Colour-blind mode", Items = new List<string>(CV_NAMES), Location = new Point(MW - 36 - 13 - 168, 35), Size = new Size(168, 23) };
        cvBox.Changed += delegate { CvNote(); SaveOptions(); };
        c.Controls.Add(cvBox);
        cvNote = new Txt { Text = CV_NOTES[0], F = F11, Ink = CDim, Location = new Point(X, 32 + RH + 2), Size = new Size(MW - 36 - 26, 20) };
        c.Controls.Add(cvNote);
        cvTick = Row(c, "Enemy triangles (a shape over hostile units)", X, 32 + RH + 26, 400, CBlue, save);
        return y + H;
    }

    static void CvNote() { cvNote.Text = CV_NOTES[Math.Max(0, cvBox.Selected)]; cvNote.Invalidate(); }

    static void AccessLoad()
    {
        subsTick.Checked = Cfg("subtitles") == "1";              // (off unless asked for)
        int z;
        subSizeSeg.Selected = int.TryParse(Cfg("subtitle_size"), out z) ? Math.Max(0, Math.Min(2, z)) : 0;
        cvBox.Selected = Math.Max(0, Array.IndexOf(CV_MODES, Cfg("colour_vision")));
        CvNote();
        cvTick.Checked = Cfg("cv_triangles") == "1";            // (off unless asked for)
    }

    static void AccessSave()
    {
        Set("subtitles", subsTick.Checked ? "1" : "0");
        Set("subtitle_size", subSizeSeg.Selected.ToString());
        Set("colour_vision", CV_MODES[Math.Max(0, cvBox.Selected)]);
        Set("cv_triangles", cvTick.Checked ? "1" : "0");
    }

    static void AccessEnv(Dictionary<string, string> env)
    {
        env["TN_SUBTITLES"] = Cfg("subtitles") == "1" ? "1" : "0";
        env["TN_SUBTITLE_SIZE"] = Cfg("subtitle_size") == "" ? "0" : Cfg("subtitle_size");
        env["TN_COLOUR_VISION"] = Cfg("colour_vision");
        env["TN_CV_TRIANGLES"] = Cfg("cv_triangles") == "1" ? "1" : "0";
    }

    // the settings of Uplink's Esc menu (Accessibility), as AdoptGameSettings takes the others
    static void AdoptAccessibility(Dictionary<string, string> s)
    {
        string v;
        if (s.TryGetValue("subtitle_size", out v) && (v == "0" || v == "1" || v == "2")) Set("subtitle_size", v);
        if (s.TryGetValue("colour_vision", out v) && Array.IndexOf(CV_MODES, v) >= 0) Set("colour_vision", v);
        if (s.TryGetValue("cv_triangles", out v) && (v == "0" || v == "1")) Set("cv_triangles", v);
    }

    // a card of a page that scrolls (ScrollPage) brought into view
    static void ScrollTo(Control card)
    {
        ScrollableControl host = card != null && card.Parent != null ? card.Parent.Parent as ScrollableControl : null;
        if (host != null) { host.ScrollControlIntoView(card); host.Invalidate(true); }
    }

    // a page taller than the window: its cards in a panel that scrolls (the mouse wheel, the bar on the right); the
    // cards keep their places, the bar takes no width from them. The view ends 16 px above the page's foot: the toast's
    // strip is there (Toast.Place), never over a card
    static void ScrollPage(Surface pg)
    {
        const int VH = MH - 16;
        int bottom = 0;
        foreach (Control k in pg.Controls) bottom = Math.Max(bottom, k.Bottom);
        if (bottom + 16 <= VH) return;
        Panel host = new Panel { Location = new Point(0, 0), Size = new Size(MW + 60, VH), BackColor = CBack };   // (wider than the page: Windows' own bar is out of sight)
        Surface inner = new Surface { Location = new Point(0, 0), Size = new Size(MW - 18, bottom + 16) };
        inner.Look = delegate(Graphics g) { g.Clear(CBack); };
        Control[] all = new Control[pg.Controls.Count];
        pg.Controls.CopyTo(all, 0);
        foreach (Control k in all) { pg.Controls.Remove(k); inner.Controls.Add(k); }
        host.Controls.Add(inner);
        host.AutoScroll = false;
        host.HorizontalScroll.Enabled = false;
        host.HorizontalScroll.Visible = false;
        host.HorizontalScroll.Maximum = 0;
        host.AutoScroll = true;
        host.Scroll += delegate { host.Invalidate(true); };
        host.MouseWheel += delegate { host.Invalidate(true); };
        pg.Controls.Add(host);
        try { SetWindowTheme(host.Handle, "DarkMode_Explorer", null); } catch { }
        ThinScroll bar = new ThinScroll { Host = host, Inner = inner, Location = new Point(MW - 12, 4), Size = new Size(8, VH - 8) };
        pg.Controls.Add(bar);
        bar.BringToFront();
        host.Paint += delegate { bar.Invalidate(); };
        inner.Move += delegate { bar.Invalidate(); };
    }

    // the bar of a page that scrolls: a thin rounded thumb in the launcher's colours (Windows' own bar is kept out of
    // sight, it still does the scrolling); drag it, or click above / below it for a page
    class ThinScroll : Control
    {
        public Panel Host; public Control Inner;
        bool over, drag; int grab;
        public ThinScroll() { SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true); }
        int View { get { return Host.ClientSize.Height; } }
        int Max { get { return Math.Max(1, Inner.Height - View); } }
        int Value { get { return Math.Max(0, Math.Min(Max, -Host.AutoScrollPosition.Y)); } }
        int ThumbH { get { return Math.Max(Height / 8, (int)((long)Height * View / Math.Max(1, Inner.Height))); } }
        int ThumbY { get { return (int)((long)(Height - ThumbH) * Value / Max); } }
        void Go(int v) { Host.AutoScrollPosition = new Point(0, Math.Max(0, Math.Min(Max, v))); Host.Invalidate(true); Invalidate(); }
        protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (e.Y >= ThumbY && e.Y < ThumbY + ThumbH) { drag = true; grab = e.Y - ThumbY; Capture = true; }
            else Go(Value + (e.Y < ThumbY ? -1 : 1) * View * 3 / 4);
            Invalidate();
        }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (drag && Height > ThumbH) Go((int)((long)(e.Y - grab) * Max / (Height - ThumbH)));
        }
        protected override void OnMouseUp(MouseEventArgs e) { drag = false; Capture = false; Invalidate(); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(CBack);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float w = drag || over ? Width : Width * 0.5f;
            using (GraphicsPath p = Round(new RectangleF(Width - w, ThumbY, w - 1, ThumbH - 1), w / 2f))
            using (Brush b = new SolidBrush(drag ? CTeal : over ? CButtonLine : CLine))
                g.FillPath(b, p);
        }
    }

    // a window's title bar in the launcher's colours (Windows 11; dark at least on Windows 10), not Windows' white one
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int value, int size);
    static void DarkBar(Form f)
    {
        EventHandler set = delegate {
            try
            {
                int on = 1, back = CBack.R | CBack.G << 8 | CBack.B << 16, ink = CText.R | CText.G << 8 | CText.B << 16, edge = CLine.R | CLine.G << 8 | CLine.B << 16;
                if (DwmSetWindowAttribute(f.Handle, 20, ref on, 4) != 0) DwmSetWindowAttribute(f.Handle, 19, ref on, 4);
                DwmSetWindowAttribute(f.Handle, 35, ref back, 4);
                DwmSetWindowAttribute(f.Handle, 36, ref ink, 4);
                DwmSetWindowAttribute(f.Handle, 34, ref edge, 4);
            }
            catch { }
        };
        if (f.IsHandleCreated) set(f, EventArgs.Empty);
        f.HandleCreated += set;
    }

    static void Open(string url) { try { Process.Start(url); } catch { } }

    // ---- the game's music device. It is Terra Nova Plus's setting ("music = ROLAND | FM | GAME'S OWN | AWE32" in the
    // TNPlus.ini next to its exe; no line: ROLAND), read from and written to the TN+ of PLAY (components\tnplus) and
    // the one of HOST (components\tnplus_coop): shown from the first of the two that says, written to both. A TN+
    // that is not installed yet gets the choice when its settings are first written (WriteTnpIni; "music" in our ini).
    // AWE32 plays the game's own AWE32 bank (SOUND\FF.SBK) with the samples of the card's ROM: TN+ wants the player's
    // own dump of that ROM as "awe32.raw" next to its TNPlus.exe, exactly 1 048 576 bytes (it checks nothing else),
    // and plays ROLAND when it is not there. That file is Creative's: never downloaded, never part of anything
    // of ours; the launcher only copies the player's own next to each TN+ it uses.
    static readonly string[] MUSIC = { "ROLAND", "FM", "GAME'S OWN", "AWE32" };
    static readonly string[] MUSIC_NAMES = { "Roland / GS", "FM", "Game's own", "AWE32" };
    const string AWE_FILE = "awe32.raw";
    const int AWE_SIZE = 1048576;
    const string AWE_TIP = "Your own dump of the AWE32 sound ROM (awe32.raw, 1 MB). Not included.";
    static Drop musicBox;
    static LedLine aweLed;
    static Btn aweBtn, aweUse;
    static string aweSeen, aweWhere;                          // a dump found elsewhere on the PC, and where in a word

    // a setting of a TNPlus.ini as TN+ reads it (the last line that says wins); null: no such line
    static string IniGet(string ini, string key)
    {
        string v = null;
        try
        {
            if (!File.Exists(ini)) return null;
            foreach (string l in File.ReadAllLines(ini))
            {
                Match m = Regex.Match(l, "^\\s*" + Regex.Escape(key) + "\\s*=(.*)$", RegexOptions.IgnoreCase);
                if (m.Success) v = m.Groups[1].Value.Trim();
            }
        }
        catch { }
        return v;
    }

    // ... and written: its line changed where it is, added when there is none (the rest of the file kept)
    static void IniSet(string ini, string key, string value)
    {
        List<string> lines = new List<string>(File.ReadAllLines(ini));
        string line = key + " = " + value;
        bool had = false;
        for (int i = 0; i < lines.Count; i++)
            if (Regex.IsMatch(lines[i], "^\\s*" + Regex.Escape(key) + "\\s*=", RegexOptions.IgnoreCase)) { lines[i] = line; had = true; }
        if (!had) lines.Add(line);
        File.WriteAllLines(ini, lines);
    }

    static int Music()
    {
        string v = IniGet(Path.Combine(TnpDir, "TNPlus.ini"), "music") ?? IniGet(Path.Combine(TnpCoopDir, "TNPlus.ini"), "music") ?? Cfg("music");
        return Math.Max(0, Array.IndexOf(MUSIC, v.ToUpperInvariant()));        // (anything else: ROLAND, as TN+ takes it)
    }

    static bool AweOk(string file)
    {
        try { return File.Exists(file) && new FileInfo(file).Length == AWE_SIZE; }
        catch { return false; }
    }

    // The ROM where TN+ will look: next to the TNPlus.exe of PLAY (and of HOST, once that build is there). One of
    // the two has it and not the other: copied across (both folders are the launcher's own)
    static bool AweHave()
    {
        string a = Path.Combine(TnpDir, AWE_FILE), b = Path.Combine(TnpCoopDir, AWE_FILE);
        try
        {
            if (AweOk(a) && !AweOk(b) && Directory.Exists(TnpCoopDir)) File.Copy(a, b, true);
            else if (AweOk(b) && !AweOk(a)) { Directory.CreateDirectory(TnpDir); File.Copy(b, a, true); }
        }
        catch (Exception e) { Log("AWE32 ROM, from one Terra Nova Plus to the other: " + e.GetType().Name); }
        return AweOk(a) && (AweOk(b) || !Directory.Exists(TnpCoopDir));
    }

    // A dump the player already has, in the likely places: the launcher's folder, the game's (a TN+ of his own kept
    // there, in it or in a folder of it), the folder of his own TN+ (tnplus_own: set by older launchers, which imported
    // its keys; read, no longer set), his desktop, downloads and documents (and their folders, one level). Only the name and the size are looked at.
    static string AweLook(out string where)
    {
        List<string[]> at = new List<string[]> { new[] { Root, "the launcher's folder", "0" } };
        string g = Cfg("game_dir"), own = Cfg("tnplus_own"), home = Environment.GetEnvironmentVariable("USERPROFILE");
        if (IsGame(g)) { at.Add(new[] { g, "the game folder", "1" }); at.Add(new[] { Path.Combine(g, "TNOVA"), "the game folder", "0" }); }
        if (own != "") at.Add(new[] { own, "your Terra Nova Plus", "0" });
        if (!string.IsNullOrEmpty(home))
            foreach (string sub in new[] { "", "OneDrive\\" })
                foreach (string d in new[] { "Downloads", "Desktop", "Documents" })
                    at.Add(new[] { Path.Combine(home, sub + d), d == "Desktop" ? "your desktop" : d, "1" });
        foreach (string[] a in at)
        {
            try
            {
                if (!Directory.Exists(a[0])) continue;
                List<string> dirs = new List<string> { a[0] };
                if (a[2] == "1") dirs.AddRange(Directory.GetDirectories(a[0]));
                foreach (string d in dirs)
                    if (AweOk(Path.Combine(d, AWE_FILE))) { where = a[1]; return Path.Combine(d, AWE_FILE); }
            }
            catch { }
        }
        where = null;
        return null;
    }

    // the Music line of the Settings page: the device, the light of the ROM, what Browse and "Use it" offer
    static void MusicUi()
    {
        if (musicBox == null) return;
        bool was = loading;
        loading = true;
        int m = Music();
        musicBox.Selected = m;
        loading = was;
        bool have = AweHave();
        aweSeen = have ? null : AweLook(out aweWhere);
        aweLed.On = have ? CGreen : aweSeen != null || m == 3 ? CAmber : CLedOff;
        aweLed.Text = have ? "AWE32 ROM found" : aweSeen != null ? "AWE32 ROM found in " + aweWhere : "AWE32 ROM not found";
        aweLed.Em = have || aweSeen != null ? null : m == 3 ? "Roland / GS plays instead" : "your own dump, not included";
        aweUse.Visible = aweSeen != null;
        aweLed.Width = (aweSeen != null ? aweUse.Left : aweBtn.Left) - S(8) - aweLed.Left;
        aweLed.Invalidate();
    }

    static void PickMusic()
    {
        if (loading) return;
        int m = musicBox.Selected;
        try { WriteMusic(m); }
        catch (Exception e) { Status("The music setting could not be written: " + e.Message, CRed); MusicUi(); return; }
        MusicUi();
        string next = busy ? " From the game's next start." : "";
        if (m == 3 && !AweHave())
            Status("AWE32 needs your own dump of the AWE32 sound ROM (awe32.raw, 1 MB, not included): " +
                   (aweSeen != null ? "one was found in " + aweWhere + ", click Use it." : "pick it with Browse.") + " Until then the game plays Roland / GS.", CAmber);
        else Status("Music: " + MUSIC_NAMES[m] + (m == 3 ? ", the game's own AWE32 bank with your ROM." : m == 2 ? ", as the game's own setup says." : ".") + next, CGreen);
    }

    // the device kept here and written to the TNPlus.ini of each TN+ there is (PLAY's and HOST's)
    static void WriteMusic(int m)
    {
        Set("music", MUSIC[m]); SaveCfg();
        foreach (string dir in new[] { TnpDir, TnpCoopDir })
            if (File.Exists(Path.Combine(dir, "TNPlus.ini"))) IniSet(Path.Combine(dir, "TNPlus.ini"), "music", MUSIC[m]);
    }

    static void AweBrowse()
    {
        using (OpenFileDialog d = new OpenFileDialog())
        {
            d.Title = "Pick your own dump of the AWE32 sound ROM (awe32.raw, 1 MB, not included)";
            d.Filter = "AWE32 ROM dump (awe32.raw, *.raw, *.bin, *.rom)|*.raw;*.bin;*.rom|All files|*.*";
            d.FileName = AWE_FILE;
            if (d.ShowDialog(form) != DialogResult.OK) return;
            AweTake(d.FileName);
        }
    }

    // the player's own dump copied next to each TN+ the launcher uses, under the name TN+ looks for. Nothing but its
    // size says what it is to TN+; the ROM's name in it ("1MGM", in its third or fourth word) is looked at for a warning
    static void AweTake(string file)
    {
        try
        {
            long n = File.Exists(file) ? new FileInfo(file).Length : -1;
            if (n != AWE_SIZE)
            {
                Status(n < 0 ? "That file could not be read." : "That file is " + n.ToString("N0", CultureInfo.InvariantCulture).Replace(",", " ") +
                       " bytes: a dump of the AWE32 ROM is exactly 1 048 576 bytes (1 MB). Nothing was copied.", CRed);
                return;
            }
            byte[] head = new byte[16];
            using (FileStream f = File.OpenRead(file)) f.Read(head, 0, 16);
            string h = Encoding.ASCII.GetString(head, 4, 8);
            bool named = h.StartsWith("M1MG") || h.Substring(2).StartsWith("M1MG");
            Directory.CreateDirectory(TnpDir);
            foreach (string dir in new[] { TnpDir, TnpCoopDir })
            {
                string to = Path.Combine(dir, AWE_FILE);
                if (Directory.Exists(dir) && !string.Equals(Path.GetFullPath(file), Path.GetFullPath(to), StringComparison.OrdinalIgnoreCase)) File.Copy(file, to, true);
            }
            Log("AWE32 ROM: the player's own dump copied next to Terra Nova Plus");
            MusicUi();
            Status("AWE32 ROM copied next to Terra Nova Plus." + (Music() == 3 ? " AWE32 music from the game's next start." : " Pick AWE32 in Music to hear it.") +
                   (named ? "" : " (The file lacks the ROM's name, 1MGM: if the music sounds wrong, it may be a different dump.)"), named ? CGreen : CAmber);
        }
        catch (Exception e) { Status("The AWE32 ROM could not be copied: " + e.Message, CRed); MusicUi(); }
    }

    static void SensLabel()
    {
        sensLabel.Em = "× " + (sensBar.Value / 10.0).ToString("0.0", CultureInfo.InvariantCulture);
        sensLabel.Invalidate();
    }

    // ---- the order wheel's page (In game, Customise): which order on which pane, the short press, its time, the
    // middle where nothing is picked. Kept in the ini (wheel_panes, tap_ground, tap_enemy, tap_ms, wheel_dead) and
    // given to Uplink when it starts (TN_ORDER_PANES, TN_ORDER_TAP_GROUND, TN_ORDER_TAP_ENEMY, TN_ORDER_TAP_MS,
    // TN_ORDER_DEAD); as the wheel comes: the six orders around, attack on an enemy, move on the ground, 0.20 s, 48
    static readonly int[] PANES0 = { 0, 1, 2, 3, 4, 5 };
    const int TAP_MS0 = 200, DEAD0 = 48;

    static int[] Panes()
    {
        string[] p = Cfg("wheel_panes").Split(',');
        int[] o = new int[6];
        if (p.Length != 6) return (int[])PANES0.Clone();
        for (int i = 0; i < 6; i++)
            if (!int.TryParse(p[i].Trim(), out o[i]) || o[i] < -1 || o[i] >= ORDERS.Length) return (int[])PANES0.Clone();
        return o;
    }

    static int Num(string key, int def, int lo, int hi)
    {
        int v;
        return int.TryParse(Cfg(key).Trim(), out v) ? Math.Max(lo, Math.Min(hi, v)) : def;
    }

    static void BuildWheel(Surface pg)
    {
        Link back = new Link { Text = "‹ Squad", Ink = CDim, F = F12, Location = new Point(18, 16), Size = new Size(64, 20) };
        back.Click += delegate { ShowPage(P_SQUAD); };
        pg.Controls.Add(back);
        pg.Controls.Add(new Txt { Text = "Order wheel", F = F14s, Location = new Point(86, 15), Size = new Size(140, 22) });
        wheel = new WheelPad { Text = "Order wheel", Location = new Point(26, 44), Size = new Size(300, 300), Panes = Panes() };
        wheel.Picked += delegate { WheelUi(); };
        wheel.Changed += delegate { SaveWheel(); };
        pg.Controls.Add(wheel);
        pg.Controls.Add(new Txt { Text = "Click a pane, then choose its order.", F = F11, Ink = CDim, Mid = true, Location = new Point(18, 350), Size = new Size(316, 16) });
        pg.Controls.Add(new Txt { Text = "Drag one pane onto another to swap them.", F = F11, Ink = CDim, Mid = true, Location = new Point(18, 366), Size = new Size(316, 16) });
        Btn reset = new Btn { Text = "Back to the default wheel", F = F115, Fill = Color.Transparent, Line = CButtonLine, Ink = CDim, Radius = 5, Location = new Point(18 + 79, 394), Size = new Size(158, 28) };
        reset.Click += delegate {
            wheel.Panes = (int[])PANES0.Clone();
            Set("tap_ground", "1"); Set("tap_enemy", "0"); Set("tap_ms", TAP_MS0.ToString()); Set("wheel_dead", DEAD0.ToString());
            SaveWheel(); wheel.Invalidate();
        };
        pg.Controls.Add(reset);
        const int X = 13, CX = 348, CW = MW - 18 - 348, IW = CW - 26;
        Surface c = Card(pg, "THIS PANE", CBlue, null, CX, 16, CW, 252);
        wheelPicks = new Radio[ORDERS.Length + 1];
        for (int i = 0; i < wheelPicks.Length; i++)
        {
            int k = i < ORDERS.Length ? i : -1;
            wheelPicks[i] = new Radio { Text = k < 0 ? "Nothing" : ORDERS[i], Location = new Point(X, 32 + 26 * i), Size = new Size(IW, 26) };
            wheelPicks[i].Click += delegate { SetPane(k); };
            c.Controls.Add(wheelPicks[i]);
        }
        c = Card(pg, "QUICK TAP", CBlue, null, CX, 280, CW, 204);
        List<string> orders = new List<string>(ORDERS);
        orders.Add("Nothing");
        c.Controls.Add(new Txt { Text = "On the ground", Location = new Point(X, 32), Size = new Size(92, 29) });
        tapGround = new Drop { Text = "On the ground", Items = orders, Location = new Point(X + IW - 128, 35), Size = new Size(128, 23) };
        tapGround.Changed += delegate { if (loading) return; Set("tap_ground", (tapGround.Selected < ORDERS.Length ? tapGround.Selected : -1).ToString()); SaveWheel(); };
        c.Controls.Add(tapGround);
        c.Controls.Add(new Txt { Text = "On an enemy", Location = new Point(X, 61), Size = new Size(92, 29) });
        tapEnemy = new Drop { Text = "On an enemy", Items = orders, Location = new Point(X + IW - 128, 64), Size = new Size(128, 23) };
        tapEnemy.Changed += delegate { if (loading) return; Set("tap_enemy", (tapEnemy.Selected < ORDERS.Length ? tapEnemy.Selected : -1).ToString()); SaveWheel(); };
        c.Controls.Add(tapEnemy);
        tapLabel = new Txt { Text = "Tap time", Location = new Point(X, 90), Size = new Size(110, 29) };
        c.Controls.Add(tapLabel);
        tapBar = new Slide { Text = "Tap time", Minimum = 10, Maximum = 35, Value = 20, Accent = CBlue, Location = new Point(X + IW - 104 - 6, 94), Size = new Size(116, 21) };
        tapBar.Changed += delegate { if (loading) return; Set("tap_ms", (tapBar.Value * 10).ToString()); SaveWheel(); };
        c.Controls.Add(tapBar);
        c.Controls.Add(new Txt { Text = "Wheel dead zone", Location = new Point(X, 119), Size = new Size(110, 29) });
        deadBar = new Slide { Text = "Wheel dead zone", Minimum = 6, Maximum = 26, Value = 12, Accent = CBlue, Location = new Point(X + IW - 104 - 6, 123), Size = new Size(116, 21) };
        deadBar.Changed += delegate { if (loading) return; Set("wheel_dead", (deadBar.Value * 4).ToString()); SaveWheel(); };
        c.Controls.Add(deadBar);
        c.Controls.Add(new Txt { Text = "A short press: that order at once.", F = F11, Ink = CDim, Location = new Point(X, 152), Size = new Size(IW, 18) });
        c.Controls.Add(new Txt { Text = "Held longer: the wheel opens.", F = F11, Ink = CDim, Location = new Point(X, 168), Size = new Size(IW, 18) });
    }

    // an order for the pane picked; the pane that had it takes this one's (an order is on one pane at most)
    static void SetPane(int order)
    {
        int[] p = wheel.Panes;
        int was = p[wheel.Sel], other = order >= 0 ? Array.IndexOf(p, order) : -1;
        if (was == order) return;
        if (other >= 0) p[other] = was;
        p[wheel.Sel] = order;
        SaveWheel();
        wheel.Invalidate();
    }

    static void SaveWheel()
    {
        if (loading) return;
        string[] s = new string[6];
        for (int i = 0; i < 6; i++) s[i] = wheel.Panes[i].ToString();
        Set("wheel_panes", string.Join(",", s));
        SaveCfg();
        WheelUi();
    }

    static void WheelUi()
    {
        bool was = loading;
        loading = true;
        int[] p = wheel.Panes;
        for (int i = 0; i < wheelPicks.Length; i++)
        {
            int k = i < ORDERS.Length ? i : -1;
            wheelPicks[i].On = p[wheel.Sel] == k;
            wheelPicks[i].Em = wheelPicks[i].On ? "here" : k >= 0 && Array.IndexOf(p, k) < 0 ? "unused" : null;
            wheelPicks[i].Invalidate();
        }
        int tg = Num("tap_ground", 1, -1, ORDERS.Length - 1), te = Num("tap_enemy", 0, -1, ORDERS.Length - 1);
        tapGround.Selected = tg < 0 ? ORDERS.Length : tg;
        tapEnemy.Selected = te < 0 ? ORDERS.Length : te;
        tapBar.Value = Num("tap_ms", TAP_MS0, 100, 350) / 10;
        deadBar.Value = Num("wheel_dead", DEAD0, 24, 104) / 4;
        tapLabel.Em = (tapBar.Value / 100.0).ToString("0.00", CultureInfo.InvariantCulture) + " s";
        tapLabel.Invalidate();
        loading = was;
    }

    // ---- the old school look's pixel size. Uplink keeps it itself (viewer.cfg in its own folder: [look] old_sharp =
    // 1, 2, 3 times the game's pixels, 0 the window's own) and changes it in game with its key (Shift+F12). That file
    // is the one place it is written: the launcher shows what it holds (read again each time the window comes to
    // the front) and writes the choice made here straight into it; Uplink reads it when it starts.
    static readonly int[] SHARP = { 1, 2, 3, 0 };
    static string ViewerCfg { get { return Path.Combine(GodotData, "viewer.cfg"); } }

    static void ReadSharp()
    {
        int k = 1;
        try
        {
            bool look = false;
            if (File.Exists(ViewerCfg))
                foreach (string raw in File.ReadAllLines(ViewerCfg))
                {
                    string l = raw.Trim();
                    Match m = Regex.Match(l, @"^old_sharp\s*=\s*(-?\d+)\s*$");
                    if (l.StartsWith("[")) look = l == "[look]";
                    else if (look && m.Success) k = int.Parse(m.Groups[1].Value);
                }
        }
        catch { }
        bool was = loading;
        loading = true;
        sharpSeg.Selected = Math.Max(0, Array.IndexOf(SHARP, k));
        loading = was;
    }

    static void WriteSharp()
    {
        if (loading) return;
        try
        {
            string line = "old_sharp=" + SHARP[sharpSeg.Selected];
            List<string> ls = File.Exists(ViewerCfg) ? new List<string>(File.ReadAllLines(ViewerCfg)) : new List<string>();
            int head = ls.FindIndex(l => l.Trim() == "[look]"), at = -1;
            for (int i = head + 1; head >= 0 && i < ls.Count && !ls[i].TrimStart().StartsWith("["); i++)
                if (Regex.IsMatch(ls[i], @"^\s*old_sharp\s*=")) at = i;
            if (at >= 0) ls[at] = line;
            else if (head >= 0) ls.Insert(head + 1, line);
            else { if (ls.Count > 0 && ls[ls.Count - 1].Trim() != "") ls.Add(""); ls.Add("[look]"); ls.Add(""); ls.Add(line); }
            Directory.CreateDirectory(GodotData);
            File.WriteAllLines(ViewerCfg, ls);
            Status("Old school pixels: " + sharpSeg.Items[sharpSeg.Selected] + " (from the next time Uplink starts).", CGreen);
        }
        catch (Exception e) { Status("The pixel size could not be saved: " + e.Message, CRed); }
    }

    // ---- the frame limit: none, a usual one, or one's own number
    static void FillCap()
    {
        List<string> l = new List<string> { "Unlimited", "60", "120", "144", "240" };
        if (capValue > 0 && !l.Contains(capValue.ToString())) l.Add(capValue.ToString());
        l.Add("Other…");
        bool was = loading;
        loading = true;
        capBox.Items = l;
        capBox.Selected = capValue > 0 ? l.IndexOf(capValue.ToString()) : 0;
        loading = was;
    }

    static void PickCap()
    {
        if (loading) return;
        string s = capBox.Items[capBox.Selected];
        int v = 0;
        if (s == "Other…")
        {
            using (NumAsk d = new NumAsk("Frame limit", "Frames per second, 20 to 1000:", capValue > 0 ? capValue.ToString() : "90"))
                v = d.ShowDialog(form) == DialogResult.OK && int.TryParse(d.Value.Trim(), out v) && v > 0 ? Math.Max(20, Math.Min(1000, v)) : capValue;
        }
        else int.TryParse(s, out v);
        capValue = v;
        FillCap();
        SaveOptions();
    }

    // a number asked for, in the launcher's colours
    class NumAsk : Form
    {
        TextBox box;
        public string Value { get { return box.Text; } }
        public NumAsk(string title, string what, string now)
        {
            Text = title; ClientSize = new Size(320, 124); FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterParent; BackColor = CBack; ForeColor = CText; Font = form.Font; ShowInTaskbar = false;
            Controls.Add(new Label { Text = what, Location = new Point(16, 16), Size = new Size(288, 20) });
            box = new TextBox { Text = now, Location = new Point(16, 42), Size = new Size(120, 24), BackColor = CButton, ForeColor = CText, BorderStyle = BorderStyle.FixedSingle, MaxLength = 4 };
            Controls.Add(box);
            Tile ok = new Tile("OK", null, CButton, CButtonLine, CText) { Location = new Point(96, 80), Size = new Size(100, 30), Small = true };
            ok.Click += delegate { DialogResult = DialogResult.OK; };
            Controls.Add(ok);
            Tile no = new Tile("Cancel", null, CButton, CButtonLine, CText) { Location = new Point(204, 80), Size = new Size(100, 30), Small = true };
            no.Click += delegate { DialogResult = DialogResult.Cancel; };
            Controls.Add(no);
            Shown += delegate { box.SelectAll(); box.Focus(); };
        }
        protected override void OnLoad(EventArgs e) { Dpi(this); base.OnLoad(e); }
        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (keyData == Keys.Enter) { DialogResult = DialogResult.OK; return true; }
            if (keyData == Keys.Escape) { DialogResult = DialogResult.Cancel; return true; }
            return base.ProcessCmdKey(ref msg, keyData);
        }
    }

    // ---- the pictures behind Play, Co-op and Maps: one JPEG each, screenshots of Uplink itself. Taken from Uplink's
    // own files when they are there (components\uplink\launcher\bg_*.jpg: a new picture comes with an Uplink update,
    // no new launcher needed), else from the copy built into this exe (build.bat), else none: the page stays dark.
    static readonly string[] HEROES = { "bg_play.jpg", "bg_coop.jpg", "bg_maps.jpg" };
    static Image[] heroes = new Image[3];

    static void LoadHeroes()
    {
        for (int i = 0; i < HEROES.Length; i++)
        {
            if (heroes[i] != null) continue;
            try
            {
                string f = Path.Combine(UplinkDir, "launcher", HEROES[i]);
                if (File.Exists(f)) heroes[i] = Image.FromStream(new MemoryStream(File.ReadAllBytes(f)));
            }
            catch { }
            try
            {
                Stream s = heroes[i] == null ? typeof(Uplink).Assembly.GetManifestResourceStream(HEROES[i]) : null;
                if (s != null) heroes[i] = Image.FromStream(s);
            }
            catch { }
            if (heroes[i] != null) pages[i].Dirty();
        }
    }

    // the picture over the whole page (cut, not squeezed), under the dark veil that lets the page's lines be read
    static void Hero(Graphics g, Image img)
    {
        g.Clear(CBack);
        if (img != null)
        {
            float k = Math.Max(MW / (float)img.Width, MH / (float)img.Height), w = img.Width * k, h = img.Height * k;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            using (System.Drawing.Imaging.ImageAttributes ia = new System.Drawing.Imaging.ImageAttributes())
            {
                ia.SetWrapMode(WrapMode.TileFlipXY);          // (no pale line where the picture ends)
                g.DrawImage(img, Rectangle.Round(new RectangleF((MW - w) / 2, 0, w, h)), 0, 0, img.Width, img.Height, GraphicsUnit.Pixel, ia);
            }
        }
        using (LinearGradientBrush b = new LinearGradientBrush(new Rectangle(0, -1, MW, MH + 2), Color.Black, Color.Black, 90f))
        {
            b.InterpolationColors = new ColorBlend { Positions = new[] { 0f, 0.24f, 0.55f, 0.92f, 1f }, Colors = new[] {
                Color.FromArgb(224, 8, 17, 15), Color.FromArgb(32, 8, 17, 15), Color.FromArgb(48, 8, 17, 15), Color.FromArgb(245, 8, 17, 15), Color.FromArgb(245, 8, 17, 15) } };
            g.FillRectangle(b, 0, 0, MW, MH);
        }
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
    }

    // the light a big button throws under itself
    static void Glow(Graphics g, Rectangle r, Color c)
    {
        r.Offset(0, 6);
        for (int i = 11; i >= 1; i--)
        {
            Rectangle q = r;
            q.Inflate(i * 2, i * 2);
            using (GraphicsPath p = Round(q, 6 + i * 2))
            using (Brush b = new SolidBrush(Color.FromArgb(7, c))) g.FillPath(b, p);
        }
    }

    // the 1v1 mode's place on the Co-op page: a dashed slot, a construction tape across it
    static void Tape(Graphics g, Rectangle slot)
    {
        using (GraphicsPath p = Round(slot, 5))
        using (Brush b = new SolidBrush(Color.FromArgb(176, 8, 17, 15)))
        using (Pen l = new Pen(Color.FromArgb(48, 255, 255, 255)) { DashStyle = DashStyle.Dash })
        { g.FillPath(b, p); g.DrawPath(l, p); }
        GraphicsState st = g.Save();
        g.TranslateTransform(slot.X + slot.Width / 2f, slot.Y + slot.Height / 2f);
        g.RotateTransform(-7f);
        RectangleF t = new RectangleF(-slot.Width / 2f - 7, -7.5f, slot.Width + 14, 15);
        for (int i = 3; i >= 1; i--)
            using (Brush sh = new SolidBrush(Color.FromArgb(40, 0, 0, 0))) g.FillRectangle(sh, t.X - i, t.Y + 2 - i, t.Width + 2 * i, t.Height + 2 * i);
        g.SetClip(t);
        using (Brush y = new SolidBrush(CTape)) g.FillRectangle(y, t);
        using (Brush d = new SolidBrush(CTapeInk))
            for (float x = t.Left - 30; x < t.Right + 30; x += 25.46f)
                g.FillPolygon(d, new[] { new PointF(x, t.Top), new PointF(x + 12.73f, t.Top), new PointF(x + 12.73f + 15, t.Bottom), new PointF(x + 15, t.Bottom) });
        using (Brush y = new SolidBrush(CTape)) g.FillRectangle(y, -46, t.Top + 1, 92, t.Height - 2);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;
        using (Font tf = new Font(F95b.FontFamily, 10f, FontStyle.Bold, GraphicsUnit.Pixel))   // (GDI+ under the scale: pixels as at 100 %)
        {
            float w = SpacedPlus(g, "VERSUS · WIP", tf, Color.Empty, 0, 0, 1.0f);
            SpacedPlus(g, "VERSUS · WIP", tf, CTapeInk, -w / 2, -6f, 1.0f);
        }
        g.Restore(st);
    }

    // ---- small builders
    static Surface Card(Control on, string title, Color accent, string hint, int x, int y, int w, int h)
    {
        Surface c = new Surface { Location = new Point(x, y), Size = new Size(w, h) };
        c.Look = delegate(Graphics g) {
            using (GraphicsPath p = Round(new Rectangle(0, 0, w - 1, h - 1), 7))
            using (Brush b = new SolidBrush(CPanel))
            using (Pen l = new Pen(CLine))
            { g.FillPath(b, p); g.DrawPath(l, p); }
            float tw = Spaced(g, title, F10b, accent, 13, 11, 1.2f);
            if (hint != null) Str(g, hint, F11, CDim, 13 + tw + 10, 10);
        };
        on.Controls.Add(c);
        return c;
    }

    static Surface GhostBox(int x, int y, int w, int h, Color line, Action<Graphics> more)
    {
        Surface c = new Surface { Location = new Point(x, y), Size = new Size(w, h) };
        c.Look = delegate(Graphics g) {
            using (GraphicsPath p = Round(new Rectangle(0, 0, w - 1, h - 1), 5))
            using (Brush b = new SolidBrush(Color.FromArgb(144, 8, 17, 15)))
            using (Pen l = new Pen(line))
            { g.FillPath(b, p); g.DrawPath(l, p); }
            if (more != null) more(g);
        };
        return c;
    }

    static Switch Row(Control on, string text, int x, int y, int w, Color accent, EventHandler changed)
    {
        Switch s = new Switch { Text = text, Accent = accent, Location = new Point(x, y), Size = new Size(w, 29) };
        s.CheckedChanged += changed;
        on.Controls.Add(s);
        return s;
    }

    static Btn Key(Control on, int x, int y, int w) { return Key(on, x, y + 3, w, 23, ""); }

    static Btn Key(Control on, int x, int y, int w, int h, string text)
    {
        Btn b = new Btn { Text = text, F = h > 24 ? F12 : F11, Fill = CButton, Line = CButtonLine, Ink = CText, Radius = 4, Location = new Point(x, y), Size = new Size(w, h) };
        on.Controls.Add(b);
        b.BringToFront();                                     // (over the switch whose line it sits on)
        return b;
    }

    static Btn Ghost(string text, int x, int y, int w)
    {
        return new Btn { Text = text, F = F12, Fill = Color.FromArgb(144, 8, 17, 15), Line = Color.FromArgb(48, 255, 255, 255), Ink = CText, Radius = 5,
            Location = new Point(x, y), Size = new Size(w, 30) };
    }

    // ---- drawing: text, sizes in pixels, as Windows draws it (GDI; the surfaces have no alpha, so it can lie on a picture)
    const TextFormatFlags TF = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;
    const TextFormatFlags TFLeft = TF | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis, TFMid = TFLeft | TextFormatFlags.HorizontalCenter,
        TFRight = TFLeft | TextFormatFlags.Right, TFPath = TF | TextFormatFlags.VerticalCenter | TextFormatFlags.PathEllipsis,
        TFWrap = TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.WordBreak;

    // (places and sizes are given as at 100 %; the fonts are already at the screen's scale)
    static void Str(Graphics g, string s, Font f, Color c, float x, float y) { TextRenderer.DrawText(g, s, f, new Point(S(x), S(y)), c, TF); }
    static float StrW(Graphics g, string s, Font f) { return TextRenderer.MeasureText(g, s, f, new Size(8000, 200), TF).Width / K; }
    static void StrIn(Graphics g, string s, Font f, Color c, RectangleF r, TextFormatFlags tf)
    {
        TextRenderer.DrawText(g, s, f, Rectangle.FromLTRB(S(r.Left), S(r.Top), S(r.Right), S(r.Bottom)), c, tf);
    }

    // letters set apart (the titles), each on a whole pixel, the same gap between all; its width, and nothing drawn
    // when the colour is Color.Empty
    static float Spaced(Graphics g, string s, Font f, Color c, float x, float y, float gap)
    {
        int px = S(x), x0 = px, py = S(y), gi = Math.Max(1, S(gap));
        foreach (char ch in s)
        {
            string t = ch.ToString();
            if (c != Color.Empty && ch != ' ') TextRenderer.DrawText(g, t, f, new Point(px, py), c, TF);
            px += TextRenderer.MeasureText(g, t, f, new Size(800, 200), TF).Width + gi;
        }
        return (px - x0 - gi) / K;
    }

    // the same through GDI+, for text that is turned (the tape)
    static float SpacedPlus(Graphics g, string s, Font f, Color c, float x, float y, float gap)
    {
        float x0 = x;
        using (Brush b = new SolidBrush(c))
            foreach (char ch in s)
            {
                string t = ch.ToString();
                if (c != Color.Empty) g.DrawString(t, f, b, x, y, SF);
                x += g.MeasureString(t, f, 4000, SF).Width + gap;
            }
        return x - x0 - gap;
    }

    static GraphicsPath Round(RectangleF r, float rad)
    {
        GraphicsPath p = new GraphicsPath();
        float d = rad * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    static GraphicsPath Round(Rectangle r, int rad) { return Round(new RectangleF(r.X, r.Y, r.Width, r.Height), rad); }

    static Color Mix(Color a, Color b, float k)
    {
        return Color.FromArgb((int)(a.A + (b.A - a.A) * k), (int)(a.R + (b.R - a.R) * k), (int)(a.G + (b.G - a.G) * k), (int)(a.B + (b.B - a.B) * k));
    }

    // what lies under a control: the nearest surface above it (a page's picture, a card), at the control's place
    static void PaintBack(Control c, Graphics g)
    {
        int x = c.Left, y = c.Top;
        for (Control p = c.Parent; p != null; x += p.Left, y += p.Top, p = p.Parent)
        {
            Surface s = p as Surface;
            if (s == null) continue;
            g.DrawImageUnscaled(s.Bmp, -x, -y);
            return;
        }
        g.Clear(CBack);
    }

    // a panel drawn once into a picture of its own (Look), which the controls on it take as their background
    class Surface : Panel
    {
        public Action<Graphics> Look;
        public Action<Graphics> Live;                         // drawn over the picture at each paint (the animated previews)
        Bitmap bmp;
        protected override void OnPaint(PaintEventArgs e)
        {
            if (Live == null) return;
            Graphics g = e.Graphics;
            g.ScaleTransform(K, K);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            Live(g);
        }
        public Surface() { BackColor = CBack; DoubleBuffered = true; ResizeRedraw = true; }
        public Bitmap Bmp
        {
            get
            {
                if (bmp != null && bmp.Size == ClientSize) return bmp;
                if (bmp != null) bmp.Dispose();
                bmp = new Bitmap(Math.Max(1, ClientSize.Width), Math.Max(1, ClientSize.Height), System.Drawing.Imaging.PixelFormat.Format32bppRgb);
                using (Graphics g = Graphics.FromImage(bmp))
                {
                    PaintBack(this, g);
                    g.ScaleTransform(K, K);
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
                    if (Look != null) Look(g);
                }
                return bmp;
            }
        }
        public void Dirty()
        {
            if (bmp != null) bmp.Dispose();
            bmp = null;
            foreach (Control c in Controls) { Surface s = c as Surface; if (s != null) s.Dirty(); }
            Invalidate(true);
        }
        protected override void OnPaintBackground(PaintEventArgs e) { e.Graphics.DrawImageUnscaled(Bmp, 0, 0); }
    }

    // a control drawn here. One that acts takes the keyboard too: Tab reaches it, Space or Enter is its click
    class Drawn : Control
    {
        protected bool over;
        protected bool acts;
        public Font F = F125;
        public Drawn(bool acts)
        {
            this.acts = acts;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            SetStyle(ControlStyles.Selectable, acts);
            TabStop = acts;
            if (acts) Cursor = Cursors.Hand;
        }
        protected bool Cue { get { return Focused && ShowFocusCues; } }
        public bool KeyFocus { get { return Cue; } }          // (focus reached with the keyboard)
        protected float W { get { return Width / K; } }        // (its size as at 100 %: what its drawing counts in)
        protected float H { get { return Height / K; } }
        protected Graphics Begin(PaintEventArgs e)
        {
            PaintBack(this, e.Graphics);
            e.Graphics.ScaleTransform(K, K);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            return e.Graphics;
        }
        protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (acts && CanFocus) Focus(); base.OnMouseDown(e); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            base.OnKeyDown(e);
            if (acts && !e.Handled && (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) && e.Modifiers == Keys.None) { e.Handled = true; OnClick(EventArgs.Empty); }
        }
        protected void Ring(Graphics g, RectangleF r, float rad)
        {
            if (!Cue) return;
            using (GraphicsPath p = Round(r, rad))
            using (Pen l = new Pen(Color.FromArgb(200, 255, 255, 255))) g.DrawPath(l, p);
        }
    }

    // a line of text (and a dimmer word after it)
    class Txt : Drawn
    {
        public Color Ink = CText;
        public string Em;
        public bool Mid;
        public Txt() : base(false) { }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            StrIn(g, Text, F, Ink, new RectangleF(0, 0, W, H), Mid ? TFMid : TFLeft);
            if (Em != null) StrIn(g, Em, F11, CDim, new RectangleF(StrW(g, Text, F) + 8, 1, W, H), TFLeft);
        }
    }

    // a word that is clicked
    class Link : Drawn
    {
        public Color Ink = CDim;
        public Link() : base(true) { F = F11; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            Color c = over ? Mix(Ink, Color.White, 0.45f) : Ink;
            StrIn(g, Text, F, c, new RectangleF(2, 0, W, H), TFLeft);
            if (Cue) using (Pen p = new Pen(c)) g.DrawLine(p, 2, H - 2, 2 + StrW(g, Text, F), H - 2);
        }
    }

    // a page's entry in the side bar: an orange bar and a lit line for the one shown
    class Nav : Drawn
    {
        public bool On;
        public Nav() : base(true) { F = F13; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            if (On || over || Cue)
                using (GraphicsPath p = Round(new RectangleF(0, 0, W - 1, H - 1), 5))
                using (Brush b = new SolidBrush(On ? Color.FromArgb(19, 38, 31) : Color.FromArgb(16, 31, 27))) g.FillPath(b, p);
            if (On)
                using (GraphicsPath p = Round(new RectangleF(12, (H - 14) / 2f, 4, 14), 2))
                using (Brush b = new SolidBrush(COrange)) g.FillPath(b, p);
            StrIn(g, Text, F, On ? Color.White : over || Cue ? CText : CDim, new RectangleF(25, 0, W - 25, H - 1), TFLeft);
        }
    }

    // a flat button: a key's name, a tool, a link on a picture
    class Btn : Drawn
    {
        public Color Fill, Line, Ink;
        public int Radius = 4;
        public Btn() : base(true) { F = F11; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            RectangleF r = new RectangleF(0.5f, 0.5f, W - 1, H - 1);
            using (GraphicsPath p = Round(r, Radius))
            {
                using (Brush b = new SolidBrush(Fill)) g.FillPath(b, p);
                if (over && Enabled) using (Brush b = new SolidBrush(Color.FromArgb(22, 255, 255, 255))) g.FillPath(b, p);
                using (Pen l = new Pen(Cue ? Color.FromArgb(200, 255, 255, 255) : over && Enabled ? Mix(Line, Color.White, 0.3f) : Line)) g.DrawPath(l, p);
            }
            StrIn(g, Text, F, Enabled ? Ink : Mix(Ink, CBack, 0.55f), new RectangleF(3, 0, W - 6, H - 1), TFMid);
        }
    }

    // PLAY, MAP VIEWER; PREPARING while their run gets ready (Busy), STOP once its window is up
    class Big : Drawn
    {
        public Color Fill, Ink;
        public bool Arrow, Stop, Busy;
        public Big() : base(true) { }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            bool prep = Busy && !Stop;
            Color f = Stop ? Color.FromArgb(236, 14, 26, 24) : prep ? Mix(Fill, CBack, 0.45f) : Fill, ink = Stop ? Color.White : prep ? CText : Ink;
            if (over) f = Mix(f, Color.White, Stop || prep ? 0.06f : 0.12f);
            using (GraphicsPath p = Round(new RectangleF(0.5f, 0.5f, W - 1, H - 1), 6))
            {
                using (Brush b = new SolidBrush(f)) g.FillPath(b, p);
                if (Stop || prep) using (Pen l = new Pen(Fill, 1.5f)) g.DrawPath(l, p);
                else if (Cue) using (Pen l = new Pen(Color.White, 1.5f)) g.DrawPath(l, p);
            }
            if (Cue && (Stop || prep))                            // (the keyboard's focus, inside the edge of STOP / PREPARING)
                using (GraphicsPath p = Round(new RectangleF(3f, 3f, W - 6, H - 6), 4))
                using (Pen l = new Pen(Color.White, 1.5f)) g.DrawPath(l, p);
            string t = Stop ? "STOP" : prep ? "PREPARING" : Text;
            bool arrow = Arrow && !Stop && !prep;
            // the label's font: its own, else a smaller one when it does not fit ("UPDATE + PLAY"); then the same
            // without the arrow. Measured here, so at every scale
            Font fn = F;
            float icon = Stop || arrow ? 34 : 0, tw = 0;
            for (int pass = 0; pass < 2; pass++)
            {
                foreach (Font o in new[] { F, F19b, F16b })
                {
                    if (o != F && o.Height > F.Height) continue;
                    fn = o; tw = Spaced(g, t, fn, Color.Empty, 0, 0, 1.6f);
                    if (tw + icon <= W - 20) break;
                }
                if (tw + icon <= W - 20 || !arrow) break;
                arrow = false; icon = 0;
            }
            float x = (W - tw - icon) / 2f - (arrow ? 4 : 0), cy = H / 2f;
            using (Brush b = new SolidBrush(Stop ? Fill : ink))
                if (Stop) g.FillRectangle(b, x + 2, cy - 7, 14, 14);
                else if (arrow) g.FillPolygon(b, new[] { new PointF(x + 4, cy - 8), new PointF(x + 17, cy), new PointF(x + 4, cy + 8) });
            Spaced(g, t, fn, ink, x + icon, cy - fn.Height / K / 2f, 1.6f);
        }
    }

    // HOST A GAME, JOIN A FRIEND: a name, a line under it, the edge in the player's colour
    class CoopTile : Drawn
    {
        public Color Accent;
        public string Desc;
        public bool Stop, Busy;
        public CoopTile() : base(true) { }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            Color a = Enabled ? Accent : Mix(Accent, CBack, 0.6f);
            using (GraphicsPath p = Round(new RectangleF(0.5f, 0.5f, W - 1, H - 1), 7))
            {
                using (Brush b = new SolidBrush(over && Enabled ? Color.FromArgb(232, 18, 34, 31) : Color.FromArgb(216, 8, 17, 15))) g.FillPath(b, p);
                GraphicsState st = g.Save();
                g.SetClip(p);
                using (Brush b = new SolidBrush(a)) g.FillRectangle(b, 0, 0, 4, H);
                g.Restore(st);
                using (Pen l = new Pen(Cue ? Color.White : a)) g.DrawPath(l, p);
            }
            bool prep = Busy && !Stop;
            Spaced(g, Stop ? "STOP" : prep ? "PREPARING" : Text, F16b, Enabled ? Color.White : CDim, 19, 17, 1.2f);
            Str(g, Stop ? "Close this session." : prep ? "Getting things ready." : Desc, F115, Enabled ? CSoft : Mix(CSoft, CBack, 0.5f), 19, 44);
            if (!Stop && !prep)
            {   // the co-op is experimental: said on both tiles, always (and once in words: CoopWarned)
                float tw = Spaced(g, "EXPERIMENTAL", F95b, Color.Empty, 0, 0, 1.2f);
                Spaced(g, "EXPERIMENTAL", F95b, Enabled ? COrange : Mix(COrange, CBack, 0.6f), W - tw - 14, 12, 1.2f);
            }
        }
    }

    // a graphics preset: its name and a line under it; the one in use edged in orange, a bar on its left
    class PresetTile : Drawn
    {
        public string Line;
        public bool On;
        public PresetTile() : base(true) { }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            RectangleF r = new RectangleF(0.5f, 0.5f, W - 1, H - 1);
            using (GraphicsPath p = Round(r, 6))
            {
                using (Brush b = new SolidBrush(On ? Color.FromArgb(30, 52, 44) : over ? Color.FromArgb(20, 38, 34) : Color.FromArgb(13, 26, 23))) g.FillPath(b, p);
                if (On)
                {
                    GraphicsState st = g.Save();
                    g.SetClip(p);
                    using (Brush b = new SolidBrush(COrange)) g.FillRectangle(b, 0, 0, 3, H);
                    g.Restore(st);
                }
                using (Pen l = new Pen(Cue ? Color.White : On ? COrange : over ? Mix(CLine, Color.White, 0.25f) : CLine, On || Cue ? 1.5f : 1f)) g.DrawPath(l, p);
            }
            Str(g, Text, F14s, On ? Color.White : over ? Color.White : CText, 12, 9);
            StrIn(g, Line, F11, On ? CSoft : CDim, new RectangleF(12, 31, W - 18, H - 33), TFWrap);
        }
    }

    // a switch: its name on the left, the pill on the right (PillOnly: the pill alone); greyed when not Enabled
    class Switch : Drawn
    {
        bool on;
        public Color Accent = COrange;
        public string Em;
        public bool PillOnly;
        public event EventHandler CheckedChanged;
        public Switch() : base(true) { }
        public bool Checked
        {
            get { return on; }
            set { if (on == value) return; on = value; Invalidate(); if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty); }
        }
        protected override void OnClick(EventArgs e) { Checked = !Checked; base.OnClick(e); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            bool lit = Enabled;
            if (!PillOnly)
            {
                StrIn(g, Text, F, lit ? CText : Mix(CText, CBack, 0.55f), new RectangleF(0, 0, W - 36, H), TFLeft);
                float x = StrW(g, Text, F) + 8;                   // (the word after it stops before the pill)
                if (Em != null) StrIn(g, Em, F11, CDim, new RectangleF(x, 1, Math.Max(0, W - 36 - x), H), TFLeft);
            }
            RectangleF r = new RectangleF(W - 32, (H - 16) / 2f, 30, 16);
            Color fill = on ? Accent : over && lit ? Mix(COff, CKnob, 0.25f) : COff, knob = on ? Color.White : CKnob;
            if (!lit) { fill = Mix(fill, CBack, 0.6f); knob = Mix(knob, CBack, 0.55f); }
            using (GraphicsPath p = Round(r, 8))
            using (Brush b = new SolidBrush(fill)) g.FillPath(b, p);
            using (Brush b = new SolidBrush(knob)) g.FillEllipse(b, r.X + (on ? 16 : 2), r.Y + 2, 12, 12);
            Ring(g, RectangleF.Inflate(r, 1.5f, 1.5f), 9.5f);
        }
    }

    // one of a few, side by side (the pixel size)
    class Seg : Drawn
    {
        public string[] Items = new string[0];
        int sel;
        public event EventHandler Changed;
        public Seg() : base(true) { F = F11; }
        public int Selected
        {
            get { return sel; }
            set { value = Math.Max(0, Math.Min(Items.Length - 1, value)); if (sel == value) return; sel = value; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }
        }
        protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Left) Selected = sel - 1;
            else if (e.KeyCode == Keys.Right) Selected = sel + 1;
        }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left) Selected = e.X * Items.Length / Math.Max(1, Width);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            RectangleF r = new RectangleF(0.5f, 0.5f, W - 1, H - 1);
            float w = r.Width / Items.Length;
            using (GraphicsPath p = Round(r, 4))
            {
                GraphicsState st = g.Save();
                g.SetClip(p);
                using (Brush b = new SolidBrush(CButton)) g.FillRectangle(b, r);
                using (Brush b = new SolidBrush(COrange)) g.FillRectangle(b, r.X + w * sel, r.Y, w, r.Height);
                using (Pen l = new Pen(CButtonLine))
                    for (int i = 1; i < Items.Length; i++) g.DrawLine(l, r.X + w * i, r.Y, r.X + w * i, r.Bottom);
                g.Restore(st);
                using (Pen l = new Pen(Cue ? Color.FromArgb(200, 255, 255, 255) : CButtonLine)) g.DrawPath(l, p);
            }
            for (int i = 0; i < Items.Length; i++)
                StrIn(g, Items[i], i == sel ? F10b : F, i == sel ? Color.FromArgb(30, 14, 0) : CDim, new RectangleF(r.X + w * i, 0, w, H - 1), TFMid);
        }
    }

    // a slider: a thin line, a round handle (the mouse, or the arrow keys)
    class Slide : Drawn
    {
        public int Minimum, Maximum = 10;
        public Color Accent = CBlue;
        int val;
        public event EventHandler Changed;
        public Slide() : base(true) { }
        public int Value
        {
            get { return val; }
            set { value = Math.Max(Minimum, Math.Min(Maximum, value)); if (val == value) return; val = value; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }
        }
        void At(int x) { Value = Minimum + (int)Math.Round((x / K - 6) * (Maximum - Minimum) / (double)Math.Max(1, W - 12)); }
        protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Left) Value = val - 1;
            else if (e.KeyCode == Keys.Right) Value = val + 1;
            else if (e.KeyCode == Keys.Home) Value = Minimum;
            else if (e.KeyCode == Keys.End) Value = Maximum;
        }
        protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) At(e.X); }
        protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); if (e.Button == MouseButtons.Left) At(e.X); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            float cy = H / 2f, x = 6 + (W - 12) * (val - Minimum) / (float)Math.Max(1, Maximum - Minimum);
            using (GraphicsPath p = Round(new RectangleF(6, cy - 2, W - 12, 4), 2))
            using (Brush b = new SolidBrush(COff)) g.FillPath(b, p);
            if (x > 8)
                using (GraphicsPath p = Round(new RectangleF(6, cy - 2, x - 6, 4), 2))
                using (Brush b = new SolidBrush(Accent)) g.FillPath(b, p);
            using (Brush b = new SolidBrush(Color.White)) g.FillEllipse(b, x - 6, cy - 6, 12, 12);
            if (Cue) using (Pen l = new Pen(Accent, 1.5f)) g.DrawEllipse(l, x - 8, cy - 8, 16, 16);
        }
    }

    // a list that drops down (Caption: the big one of the Play page, its name over its value)
    class Drop : Drawn
    {
        public List<string> Items = new List<string>();
        public string Caption;
        public int Rows = 12;
        int sel;
        public event EventHandler Changed;
        public Drop() : base(true) { F = F115; }
        public int Selected
        {
            get { return sel; }
            set { value = Math.Max(0, Math.Min(Items.Count - 1, value)); if (sel == value) { Invalidate(); return; } sel = value; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }
        }
        protected override bool IsInputKey(Keys k) { return k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Up && !e.Alt) Selected = sel - 1;
            else if (e.KeyCode == Keys.Down && !e.Alt) Selected = sel + 1;
            else if (e.KeyCode == Keys.F4 || e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter || e.KeyCode == Keys.Down) OnClick(EventArgs.Empty);
        }
        protected override void OnClick(EventArgs e)
        {
            base.OnClick(e);
            Popup(this, Math.Max(Width, 60), Items, sel, Caption != null ? 24 : 22, Rows, null, delegate(int i) { Selected = i; });
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            RectangleF r = new RectangleF(0.5f, 0.5f, W - 1, H - 1);
            string t = sel < Items.Count ? Items[sel] : "";
            using (GraphicsPath p = Round(r, Caption != null ? 6 : 4))
            {
                using (Brush b = new SolidBrush(Caption != null ? Color.FromArgb(200, 8, 17, 15) : CButton)) g.FillPath(b, p);
                if (over && Enabled) using (Brush b = new SolidBrush(Color.FromArgb(16, 255, 255, 255))) g.FillPath(b, p);
                using (Pen l = new Pen(Cue ? Color.FromArgb(200, 255, 255, 255) : Caption != null ? Color.FromArgb(40, 255, 255, 255) : CButtonLine)) g.DrawPath(l, p);
            }
            if (Caption != null)
            {
                Spaced(g, Caption, Px10, CDim, 12, 8, 1f);
                StrIn(g, t, F13, CText, new RectangleF(12, 22, W - 40, 22), TFLeft);
                Arrow(g, W - 19, 33);
            }
            else
            {
                StrIn(g, t, F, CText, new RectangleF(9, 0, W - 26, H - 1), TFLeft);
                Arrow(g, W - 14, H / 2f);
            }
        }
        static Font Px10 { get { return F10; } }
        static void Arrow(Graphics g, float x, float y)
        {
            using (Brush b = new SolidBrush(CDim)) g.FillPolygon(b, new[] { new PointF(x - 3.5f, y - 2), new PointF(x + 3.5f, y - 2), new PointF(x, y + 2.5f) });
        }
    }

    // the list of a Drop (and of Change, the game's folder): a dark box under its control; the mouse, or the arrows
    // and Enter; Esc or a click elsewhere closes it
    static void Popup(Control anchor, int width, IList<string> items, int selected, int rowH, int rows, DrawItemEventHandler paint, Action<int> picked)
    {
        rowH = S(rowH);
        if (paint == null)                                    // (as wide as its longest line)
            foreach (string s in items) width = Math.Max(width, TextRenderer.MeasureText(s, FBody).Width + S(16 + (items.Count > rows ? 18 : 0)));
        ListBox lb = new ListBox { DrawMode = DrawMode.OwnerDrawFixed, ItemHeight = rowH, BorderStyle = BorderStyle.None, BackColor = CButton, ForeColor = CText,
            IntegralHeight = false, Font = FBody, Size = new Size(width - 2, Math.Min(items.Count, rows) * rowH), Cursor = Cursors.Hand };
        foreach (string s in items) lb.Items.Add(s);
        if (selected >= 0 && selected < items.Count) lb.SelectedIndex = selected;
        lb.DrawItem += paint ?? DrawRow;
        ToolStripControlHost host = new ToolStripControlHost(lb) { Margin = Padding.Empty, Padding = Padding.Empty, AutoSize = false, Size = lb.Size };
        ToolStripDropDown dd = new ToolStripDropDown { Padding = new Padding(1), Margin = Padding.Empty, BackColor = CButtonLine, DropShadowEnabled = false };
        dd.Renderer = new ToolStripProfessionalRenderer(new DarkColors());
        dd.Items.Add(host);
        bool done = false;
        Action<int> pick = delegate(int i) { if (done || i < 0) return; done = true; dd.Close(); picked(i); };
        lb.MouseMove += delegate(object s, MouseEventArgs e) { int i = lb.IndexFromPoint(e.Location); if (i >= 0 && i != lb.SelectedIndex) lb.SelectedIndex = i; };
        lb.MouseUp += delegate(object s, MouseEventArgs e) { if (e.Button == MouseButtons.Left) pick(lb.IndexFromPoint(e.Location)); };
        lb.PreviewKeyDown += delegate(object s, PreviewKeyDownEventArgs e) { if (e.KeyCode == Keys.Enter) e.IsInputKey = true; };
        lb.KeyDown += delegate(object s, KeyEventArgs e) { if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { e.Handled = e.SuppressKeyPress = true; pick(lb.SelectedIndex); } };
        dd.Opened += delegate { try { SetWindowTheme(lb.Handle, "DarkMode_Explorer", null); } catch { } lb.Focus(); };
        dd.Closed += delegate { if (anchor.CanFocus) anchor.Focus(); };
        dd.Show(anchor, new Point(0, anchor.Height + S(2)));
    }

    static void DrawRow(object s, DrawItemEventArgs e)
    {
        bool sel = (e.State & DrawItemState.Selected) != 0;
        using (Brush b = new SolidBrush(sel ? Color.FromArgb(30, 62, 56) : CButton)) e.Graphics.FillRectangle(b, e.Bounds);
        if (e.Index < 0) return;
        TextRenderer.DrawText(e.Graphics, (string)((ListBox)s).Items[e.Index], FBody, new Rectangle(e.Bounds.X + S(7), e.Bounds.Y, e.Bounds.Width - S(9), e.Bounds.Height),
            sel ? Color.White : CText, TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
    }

    // the menus (Help, Tools) and the lists, dark
    class DarkColors : ProfessionalColorTable
    {
        public override Color MenuItemSelected { get { return Color.FromArgb(30, 62, 56); } }
        public override Color MenuItemBorder { get { return Color.FromArgb(30, 62, 56); } }
        public override Color MenuBorder { get { return CButtonLine; } }
        public override Color ToolStripDropDownBackground { get { return CButton; } }
        public override Color ImageMarginGradientBegin { get { return CButton; } }
        public override Color ImageMarginGradientMiddle { get { return CButton; } }
        public override Color ImageMarginGradientEnd { get { return CButton; } }
        public override Color SeparatorDark { get { return CButtonLine; } }
        public override Color SeparatorLight { get { return CButton; } }
    }

    static ContextMenuStrip Menu()
    {
        return new ContextMenuStrip { Renderer = new ToolStripProfessionalRenderer(new DarkColors()), BackColor = CButton, ForeColor = CText, ShowImageMargin = false, Font = FBody };
    }

    // one of several (the order of a pane): a round mark, a word on the right (here / unused)
    class Radio : Drawn
    {
        public bool On;
        public string Em;
        public Radio() : base(true) { }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            if (On || over || Cue)
                using (GraphicsPath p = Round(new RectangleF(0.5f, 0.5f, W - 1, H - 1), 4))
                using (Brush b = new SolidBrush(On ? Color.FromArgb(16, 42, 74) : Color.FromArgb(17, 34, 40))) g.FillPath(b, p);
            RectangleF c = new RectangleF(8, (H - 10) / 2f, 10, 10);
            if (On) using (Brush b = new SolidBrush(CBlue)) { g.FillEllipse(b, c); using (Pen r = new Pen(Color.FromArgb(16, 42, 74), 1.6f)) g.DrawEllipse(r, RectangleF.Inflate(c, -2.2f, -2.2f)); }
            else using (Pen l = new Pen(Color.FromArgb(74, 106, 98), 1.5f)) g.DrawEllipse(l, c);
            StrIn(g, Text, F, On ? Color.White : Color.FromArgb(185, 199, 193), new RectangleF(27, 0, W - 27, H - 1), TFLeft);
            if (Em != null) StrIn(g, Em, Px105, CDim, new RectangleF(0, 0, W - 8, H - 1), TFRight);
        }
        static Font Px105 { get { return F11; } }
    }

    // a status light, alone or with its line
    class Led : Drawn
    {
        public Color On = CLedOff;
        public Led() : base(false) { }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            using (Brush b = new SolidBrush(On)) g.FillEllipse(b, 0, 0, W - 1, H - 1);
        }
    }

    class LedLine : Drawn
    {
        public Color On = CLedOff;
        public string Em;                                     // a few words after it, dimmed
        public LedLine() : base(false) { }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            float cy = H / 2f;
            bool lit = On != CLedOff;
            if (lit) using (Brush h = new SolidBrush(Color.FromArgb(46, On))) g.FillEllipse(h, -2, cy - 7, 14, 14);
            using (Brush b = new SolidBrush(On)) g.FillEllipse(b, 1, cy - 4, 8, 8);
            StrIn(g, Text, F, lit ? CText : CDim, new RectangleF(17, 0, W - 17, H - 1), TFLeft);
            float ex = 17 + StrW(g, Text, F) + 8;
            if (Em != null && ex < W - 20) StrIn(g, Em, F11, CDim, new RectangleF(ex, 1, W - ex, H - 1), TFLeft);
        }
    }

    // what an install is doing (PanelTick fills it): the step, its MB and time left, a bar, the steps of the mode ticked.
    // The bar slides when the size is not known or while building (never a percentage that loops)
    class InstallPanel : Drawn
    {
        string l1 = "", l2 = "";
        float frac = -1;
        string[] names = new string[0];
        int now = -1;
        bool[] have = new bool[4];
        readonly System.Windows.Forms.Timer anim = new System.Windows.Forms.Timer { Interval = 40 };
        public InstallPanel() : base(false) { anim.Tick += delegate { Invalidate(BarRect()); }; }

        Rectangle BarRect() { return new Rectangle(S(16) - 1, S(58) - 1, Width - S(32) + 2, S(6) + 2); }
        public void Anim() { bool on = Visible && frac < 0; if (anim.Enabled != on) anim.Enabled = on; }

        // repainted only when something shown moved
        public void Set(string a, string b, float f, string[] n, int step, bool[] h)
        {
            bool same = a == l1 && b == l2 && (int)(f * 1000) == (int)(frac * 1000) && step == now && n.Length == names.Length;
            for (int i = 0; same && i < n.Length; i++) same = n[i] == names[i] && (i >= h.Length || h[i] == have[i]);
            l1 = a; l2 = b; frac = f; names = n; now = step; have = (bool[])h.Clone();
            Anim();
            if (!same) Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            float w = W, h = H;
            using (GraphicsPath p = Round(new RectangleF(0.5f, 0.5f, w - 1, h - 1), 6))
            {
                using (Brush b = new SolidBrush(Color.FromArgb(232, 8, 17, 15))) g.FillPath(b, p);
                GraphicsState st = g.Save();
                g.SetClip(p);
                using (Brush b = new SolidBrush(COrange)) g.FillRectangle(b, 0, 0, 3, h);
                g.Restore(st);
                using (Pen l = new Pen(Color.FromArgb(160, COrange))) g.DrawPath(l, p);
            }
            StrIn(g, l1, F14s, Color.White, new RectangleF(16, 9, w - 32, 22), TFLeft);
            StrIn(g, l2, F12, CSoft, new RectangleF(16, 34, w - 32, 18), TFLeft);

            RectangleF tr = new RectangleF(16, 58, w - 32, 6);
            using (GraphicsPath p = Round(tr, 3))
            {
                using (Brush b = new SolidBrush(COff)) g.FillPath(b, p);
                RectangleF fr;
                if (frac >= 0) fr = new RectangleF(tr.X, tr.Y, tr.Width * Math.Min(1f, frac), tr.Height);
                else
                {   // a segment 22 % wide going across, once every 1.6 s
                    float seg = tr.Width * 0.22f, t = (Environment.TickCount & 0x7fffffff) % 1600 / 1600f;
                    fr = new RectangleF(tr.X - seg + (tr.Width + seg) * t, tr.Y, seg, tr.Height);
                }
                if (fr.Width > 0.5f)
                {
                    GraphicsState st = g.Save();
                    g.SetClip(p);
                    using (Brush b = new SolidBrush(COrange)) g.FillRectangle(b, fr);
                    g.Restore(st);
                }
            }

            // the steps: ticked when done, amber the one being done, dim the ones to come
            float x = 16;
            for (int i = 0; i < names.Length && x + 14 < w - 16; i++)
            {
                bool done = i < now || (i < have.Length && have[i] && i != now), cur = i == now;
                if (done)
                    using (Pen k = new Pen(CGreen, 1.8f)) g.DrawLines(k, new[] { new PointF(x, 84), new PointF(x + 3, 87), new PointF(x + 8.5f, 80.5f) });
                else
                {
                    if (cur) using (Brush b = new SolidBrush(Color.FromArgb(46, CAmber))) g.FillEllipse(b, x - 3, 77, 14, 14);
                    using (Brush b = new SolidBrush(cur ? CAmber : CLedOff)) g.FillEllipse(b, x, 80, 8, 8);
                }
                StrIn(g, names[i], F11, done ? CText : cur ? Color.White : CDim, new RectangleF(x + 14, 74, w - 16 - x - 14, 20), TFLeft);
                x += StrW(g, names[i], F11) + 26;
            }
        }
    }

    // the game's folder: GOG / STEAM on green, then where it is
    class GameLine : Drawn
    {
        public string Dir;
        public bool GogOld;                                       // (no game, but GOG's 1.08 build is here)
        public GameLine() : base(true) { F = F12; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            float x = Badge(g, Dir, 0, H / 2f);
            StrIn(g, Dir ?? (GogOld ? "GOG's 1.08 build found: pick its Beta channel in GOG Galaxy"
                    : "No Terra Nova found: Change, then pick the folder that contains TNOVA"), F, Dir == null ? CSoft : over || Cue ? Color.White : CText,
                new RectangleF(x + 10, 0, W - x - 10, H - 1), TFPath);
        }
        public static float Badge(Graphics g, string dir, float x, float cy)
        {
            string t = dir == null ? "NONE" : Edition(dir);
            bool cd = dir != null && !CanStart(dir);              // (amber: TN+ can't start the game there, see CanStart)
            float w = Spaced(g, t, F10b, Color.Empty, 0, 0, 0.6f) + 16;
            using (GraphicsPath p = Round(new RectangleF(x, cy - 9, w, 18), 3))
            using (Brush b = new SolidBrush(dir == null ? Color.FromArgb(70, 24, 20) : cd ? Color.FromArgb(66, 46, 12) : Color.FromArgb(18, 58, 34))) g.FillPath(b, p);
            Spaced(g, t, F10b, dir == null ? CRed : cd ? CAmber : Color.FromArgb(95, 220, 134), x + 8, cy - 7, 0.6f);
            return x + w;
        }
    }

    // the order wheel as the game shows it: a flat-top hexagon of six panes. A click picks a pane (the arrow keys:
    // the next one), a pane dragged onto another swaps their orders
    class WheelPad : Drawn
    {
        public int[] Panes = (int[])PANES0.Clone();
        public int Sel;
        public event EventHandler Picked, Changed;
        int drag = -1, hot = -1;
        bool moved;
        Point from, at;
        public WheelPad() : base(true) { Cursor = Cursors.Default; }
        static PointF V(float r, int i) { double a = (-120 + 60 * i) * Math.PI / 180; return new PointF(150 + r * (float)Math.Cos(a), 150 + r * (float)Math.Sin(a)); }
        static PointF[] Pane(int i)
        {
            PointF a = V(134, i), b = V(134, i + 1), c = V(48, i + 1), d = V(48, i);
            float ux = (b.X - a.X) / 134 * 4.3f, uy = (b.Y - a.Y) / 134 * 4.3f;
            return new[] { new PointF(a.X + ux, a.Y + uy), new PointF(b.X - ux, b.Y - uy), new PointF(c.X - ux, c.Y - uy), new PointF(d.X + ux, d.Y + uy) };
        }
        int PaneAt(Point p)
        {
            for (int i = 0; i < 6; i++)
                using (GraphicsPath gp = new GraphicsPath()) { gp.AddPolygon(Pane(i)); if (gp.IsVisible(p)) return i; }
            return -1;
        }
        protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            int step = e.KeyCode == Keys.Right || e.KeyCode == Keys.Down ? 1 : e.KeyCode == Keys.Left || e.KeyCode == Keys.Up ? 5 : 0;
            if (step == 0) return;
            Sel = (Sel + step) % 6; Invalidate();
            if (Picked != null) Picked(this, EventArgs.Empty);
        }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            Point here = new Point((int)(e.X / K), (int)(e.Y / K));
            int p = PaneAt(here);
            if (e.Button != MouseButtons.Left || p < 0) return;
            Sel = drag = p; hot = -1; moved = false; from = at = here; Invalidate();
            if (Picked != null) Picked(this, EventArgs.Empty);
        }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            Point here = new Point((int)(e.X / K), (int)(e.Y / K));
            int p = PaneAt(here);
            Cursor = p >= 0 || drag >= 0 ? Cursors.Hand : Cursors.Default;
            if (drag < 0) return;
            at = here;
            if (Math.Abs(at.X - from.X) + Math.Abs(at.Y - from.Y) > 6) moved = true;
            hot = moved && p != drag ? p : -1;
            Invalidate();
        }
        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (drag >= 0 && moved && hot >= 0)
            {
                int t = Panes[drag]; Panes[drag] = Panes[hot]; Panes[hot] = t;
                Sel = hot;
                if (Changed != null) Changed(this, EventArgs.Empty);
            }
            drag = hot = -1; moved = false; Invalidate();
        }
        static void Words(Graphics g, string name, float cx, float cy, Color c)
        {
            string[] w = name.ToUpperInvariant().Split(' ');
            for (int j = 0; j < w.Length; j++)
            {
                float tw = Spaced(g, w[j], F105b, Color.Empty, 0, 0, 0.6f);
                Spaced(g, w[j], F105b, c, cx - tw / 2, cy - 6.5f * w.Length + 13 * j, 0.6f);
            }
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            for (int i = 0; i < 6; i++)
            {
                bool sel = i == Sel, empty = Panes[i] < 0, target = i == hot;
                PointF[] p = Pane(i);
                using (Brush b = new SolidBrush(sel ? Color.FromArgb(18, 58, 102) : empty ? Color.FromArgb(9, 20, 26) : Color.FromArgb(11, 29, 44))) g.FillPolygon(b, p);
                using (Pen l = new Pen(target ? COrange : sel ? CBlue : Color.FromArgb(39, 66, 92), target || sel ? 2f : 1f))
                {
                    if (empty && !sel && !target) l.DashStyle = DashStyle.Dash;
                    g.DrawPolygon(l, p);
                }
                if (empty || (i == drag && moved)) continue;
                double a = (-90 + 60 * i) * Math.PI / 180;
                Words(g, ORDERS[Panes[i]], 150 + 80.5f * (float)Math.Cos(a), 150 + 80.5f * (float)Math.Sin(a), sel ? Color.White : Color.FromArgb(185, 201, 216));
            }
            float w1 = Spaced(g, "ENTIRE", F9, Color.Empty, 0, 0, 1f), w2 = Spaced(g, "SQUAD", F9, Color.Empty, 0, 0, 1f);
            Spaced(g, "ENTIRE", F9, CDim, 150 - w1 / 2, 138, 1f);
            Spaced(g, "SQUAD", F9, CDim, 150 - w2 / 2, 151, 1f);
            if (Cue) using (Pen l = new Pen(Color.FromArgb(90, 255, 255, 255)) { DashStyle = DashStyle.Dot }) g.DrawPolygon(l, new[] { V(140, 0), V(140, 1), V(140, 2), V(140, 3), V(140, 4), V(140, 5) });
            if (drag >= 0 && moved && Panes[drag] >= 0) Words(g, ORDERS[Panes[drag]], at.X, at.Y - 14, COrange);
        }
    }

    // The start screen. PLAY and HOST A GAME start the game in a window of its own several seconds before Uplink's
    // window comes over it: that window, and the game's first screens in it, were seen meanwhile (03/12/2026: "a
    // window, then a piece of the intro in a window, then a cut, then the menu"). From the click until Uplink's window
    // is there, the screen Uplink opens on is black with the line Uplink's own loading screen shows (viewer.gd
    // _boot_hold_begin: same words, colour, font and size), so that one follows the other without a seam. Above every
    // window, never the active one (the game keeps the keyboard, and nothing changes hands when it goes). It goes when
    // Uplink's own start screen is drawn, when the start ends or fails, on a click, and after a minute at most.
    class StartCover : Form
    {
        readonly Font font;
        public StartCover()
        {
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; BackColor = Color.Black;
            Bounds = Screen.PrimaryScreen.Bounds;
            DoubleBuffered = true; Text = "";
            // the line at the size Uplink's window will draw it (viewer.gd _boot_hold_update): its height / 33. A size
            // that does not fit the screen as a window is opened fullscreen (live_bridge.py)
            int high = Bounds.Height;
            Match m = Regex.Match(Cfg("window"), @"^\s*(\d+)\s*x\s*(\d+)\s*$", RegexOptions.IgnoreCase);
            if (m.Success && !(int.Parse(m.Groups[1].Value) >= Bounds.Width && int.Parse(m.Groups[2].Value) >= Bounds.Height)) high = int.Parse(m.Groups[2].Value);
            float px = Math.Max(16, (float)Math.Round(high / 33.0));
            font = new Font(FontThere("Bahnschrift") ? "Bahnschrift" : "Segoe UI", px, FontStyle.Regular, GraphicsUnit.Pixel);
            Click += delegate { CoverHide("clicked"); };
        }
        static bool FontThere(string name) { try { using (Font t = new Font(name, 10f)) return t.Name == name; } catch { return false; } }
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams
        {
            get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80 | 0x8; return p; }   // never active, no button of its own, topmost
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAlias;
            using (StringFormat f = new StringFormat(StringFormat.GenericTypographic) { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            using (SolidBrush b = new SolidBrush(CAmber))
                e.Graphics.DrawString("Starting Terra Nova...", font, b, ClientRectangle, f);
        }
        protected override void Dispose(bool disposing) { if (disposing) font.Dispose(); base.Dispose(disposing); }
    }
    static StartCover cover;
    static int coverRun = 0;
    // Uplink writes this file once its own start screen is drawn (viewer.gd _boot_said); removed before each start
    static string StartScreenFile { get { return Path.Combine(GodotData, "start_screen.txt"); } }

    // Uplink's own window (the Godot this launcher started: its --path is our uplink folder), once it is there
    static IntPtr UplinkWindow()
    {
        foreach (Process g in Process.GetProcesses())
            try { if (g.ProcessName.StartsWith("Godot") && g.MainWindowHandle != IntPtr.Zero && OurUplink(g)) return g.MainWindowHandle; } catch { }
        return IntPtr.Zero;
    }

    // (keyed by the pid and its start time: a later program given the same pid by Windows is looked up afresh)
    static Dictionary<string, bool> ourUplink = new Dictionary<string, bool>();

    static bool OurUplink(Process p)
    {
        bool b = false;
        string key = ProcKey(p);
        lock (ourUplink)
        {
            if (ourUplink.TryGetValue(key, out b)) return b;
            if (UnreadLately(key)) return false;
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT CommandLine FROM Win32_Process WHERE ProcessId = " + p.Id))
                    foreach (ManagementObject o in s.Get())
                    {
                        string cl = (string)o["CommandLine"];
                        if (cl == null) { Elevated(p); return false; }       // (asked again UNREAD_MS later at most)
                        b = Regex.IsMatch(cl, Regex.Escape(UplinkDir) + "(?![^\\\\\" ])", RegexOptions.IgnoreCase);
                    }
            }
            catch { return false; }
            return ourUplink[key] = b;
        }
    }

    static void CoverShow()
    {
        if (Cfg("start_cover") == "0" || form == null || form.IsDisposed) return;       // (start_cover = 0 in the ini: as before)
        int run = ++coverRun;
        try { File.Delete(StartScreenFile); } catch { }
        try
        {
            form.Invoke((Action)delegate {
                if (cover != null && !cover.IsDisposed) cover.Close();
                cover = new StartCover();
                cover.Show();
            });
        }
        catch (Exception e) { Log("start screen: " + e.Message); return; }
        Log("start screen shown");
        new Thread(delegate () {
            DateTime t0 = DateTime.Now, seen = DateTime.MinValue;
            while (run == coverRun)
            {
                Thread.Sleep(100);
                double s = (DateTime.Now - t0).TotalSeconds;
                if (!busy || stopping) { CoverHide("the start ended"); return; }
                if (s > 60) { CoverHide("a minute"); return; }
                if (seen == DateTime.MinValue)
                {   // (no window of Uplink's after half a minute: something went wrong, the launcher's own lines say what)
                    if (UplinkWindow() != IntPtr.Zero) seen = DateTime.Now;
                    else if (s > 30) { CoverHide("no window of Uplink's after 30 s"); return; }
                    continue;
                }
                // Uplink's window is there (it came over the game's): once it says its own start screen is drawn (an
                // Uplink from before that file: 5 s after its window came)
                double w = (DateTime.Now - seen).TotalSeconds;
                bool uplinkUp = false;
                try { uplinkUp = File.Exists(StartScreenFile); } catch { }
                if (!uplinkUp && w < 5) continue;
                CoverHide(string.Format("Uplink's {0}, {1:0.0} s after the click", uplinkUp ? "start screen is drawn" : "window has been there for 5 s", s));
                return;
            }
        }) { IsBackground = true }.Start();
    }

    static void CoverHide(string why)
    {
        coverRun++;
        Ui(delegate {
            if (cover == null || cover.IsDisposed) return;
            cover.Close(); cover = null;
            Log("start screen gone: " + why);
        });
    }

    // what the launcher has to say: a small box at the top right of the page, gone by itself after a few seconds.
    // What went wrong (red) stays until the next one, or a click on it. On the pages of cards (Display to Settings,
    // the wheel) it is a strip of one line at the foot of the page, cut with "..." when longer: a click there opens
    // Help > Recent messages, where the whole text is.
    class Toast : Form
    {
        const int BAND_Y = 485, BAND_H = 15;                  // (the strip, in the window: x from the side bar, as at 100 %)
        string msg = "";
        Color edge = CBlue;
        bool stays, band, cut;
        DateTime until;
        readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer { Interval = 40 };
        public Toast()
        {
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; BackColor = CPanel;
            DoubleBuffered = true; Cursor = Cursors.Hand; Text = "";
            timer.Tick += delegate {
                double left = (until - DateTime.Now).TotalSeconds;
                if (stays || !Visible) return;
                if (left <= 0) { timer.Stop(); Hide(); }
                else if (left < 0.6) Opacity = 0.96 * left / 0.6;
            };
            Click += delegate {
                bool more = band && cut;
                timer.Stop(); Hide();
                if (more && form != null && !form.IsDisposed) form.BeginInvoke(new Action(RecentMessages));
            };
        }
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams
        {
            get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80; return p; }      // never the active window, no button of its own
        }
        public string Now { get { return Visible ? msg : ""; } }
        public void Drop() { timer.Stop(); Hide(); }
        public void Say(string s, Color c)
        {
            if (form == null || form.IsDisposed || !form.Visible) return;
            msg = s; Text = s;
            edge = c == CRed ? CRed : c == CAmber ? CAmber : CBlue;
            stays = c == CRed;
            Place();
            Opacity = 0.96;
            until = DateTime.Now.AddSeconds(Math.Min(12, 4 + s.Length * 0.05));
            if (!Visible && form.WindowState != FormWindowState.Minimized) Show(form);
            Invalidate();
            timer.Start();
        }
        public void Place()
        {
            if (form == null || !form.Visible || form.WindowState == FormWindowState.Minimized) return;
            // Where it covers nothing: on a page with a picture, at its top right under the page's first line (Co-op:
            // under the session's line); the pages of cards and lists are full, so there it is the strip at the foot
            // of the page (everything on them ends above it: Controls' buttons, Settings' scrolling view)
            band = pageNow > 2;
            if (band)
            {
                cut = TextRenderer.MeasureText(GM, msg, F11, new Size(8000, 200), TF).Width > S(MW - 36 - 18);
                ClientSize = new Size(S(MW - 36), S(BAND_H));
                using (GraphicsPath p = Round(new Rectangle(0, 0, Width, Height), 3)) Region = new Region(p);
                Location = form.PointToScreen(new Point(S(SB + 18), S(BAND_Y)));
                Invalidate();
                return;
            }
            cut = false;
            Size sz = TextRenderer.MeasureText(GM, msg, F12, new Size(S(330), 2000), TFWrap);
            ClientSize = new Size(sz.Width + S(28), sz.Height + S(17));
            using (GraphicsPath p = Round(new Rectangle(0, 0, Width, Height), 5)) Region = new Region(p);
            Location = form.PointToScreen(new Point(S(SB + MW - 18) - Width, S(pageNow == 1 ? 82 : 56)));
            Invalidate();
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(CPanel);
            using (Pen l = new Pen(CLine)) g.DrawRectangle(l, 0, 0, Width - 1, Height - 1);
            using (Brush b = new SolidBrush(edge)) g.FillRectangle(b, 0, 0, S(3), Height);
            Font f = band ? F11 : F12;
            TextFormatFlags tf = band ? TFLeft : TFWrap;
            RectangleF r = band ? new RectangleF(12, 0, Width / K - 18, Height / K) : new RectangleF(15, 8, Width / K - 26, Height / K - 8);
            StrIn(g, msg, f, CText, r, tf);
            int head = msg.IndexOf(": ");                     // "Photo mode: O ..." : its first words in the edge's colour
            if (head > 0 && head < 28) StrIn(g, msg.Substring(0, head), f, edge == CBlue ? Color.FromArgb(120, 176, 250) : edge, r, tf);
        }
    }

    static string NewsFile { get { return Path.Combine(UplinkDir, "WHATSNEW.txt"); } }

    static void ToggleLog()
    {
        logBox.Visible = !logBox.Visible; Fit();
        if (logBox.Visible) { logBox.SelectionStart = logBox.TextLength; logBox.ScrollToCaret(); }
    }

    static ContextMenuStrip HelpMenu()
    {
        ContextMenuStrip m = Menu();
        m.Items.Add("What's new", null, delegate { WhatsNew(); });
        m.Items.Add("Co-op guide", null, delegate { Open(CoopGuideUrl()); });
        m.Items.Add(logBox.Visible ? "Hide the log" : "Show the log", null, delegate { ToggleLog(); });
        m.Items.Add("Recent messages", null, delegate { RecentMessages(); });
        m.Items.Add("Report a bug...", null, delegate { ReportAsk(); });
        m.Items.Add("Copy system info", null, delegate { CopySystemInfo(); });
        m.Items.Add("Discord", null, delegate { Open(DISCORD); });
        m.Items.Add("Credits", null, delegate { Credits(); });
        return m;
    }

    // what the toast said, the last 20 (Help > Recent messages; in memory only). The same line again within 10 s (the
    // same colour and first 16 letters: "Waiting for Steam... (175 s left)") takes the place of the one before.
    class Said { public DateTime At; public string Text; public Color C; }
    static readonly List<Said> recent = new List<Said>();
    static void Remember(string s, Color c)
    {
        if (string.IsNullOrEmpty(s)) return;
        DateTime now = DateTime.Now;
        lock (recent)
        {
            Said last = recent.Count > 0 ? recent[recent.Count - 1] : null;
            if (last != null && last.C.ToArgb() == c.ToArgb() && (now - last.At).TotalSeconds < 10
                && string.Compare(last.Text, 0, s, 0, 16, StringComparison.Ordinal) == 0) recent.RemoveAt(recent.Count - 1);
            recent.Add(new Said { At = now, Text = s, C = c });
            while (recent.Count > 20) recent.RemoveAt(0);
        }
    }

    static void RecentMessages()
    {
        Said[] all;
        lock (recent) all = recent.ToArray();
        Form f = new Form { Text = "Recent messages", StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(560, 420), BackColor = CBack,
            FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, ShowInTaskbar = false, KeyPreview = true };
        try { f.Icon = form.Icon; } catch { }
        f.Controls.Add(new Label { Text = "RECENT MESSAGES", Font = Px(24f, 600), ForeColor = CAmber, AutoSize = true, Location = new Point(22, 16) });
        f.Controls.Add(new Panel { BackColor = CAmber, Location = new Point(24, 54), Size = new Size(90, 2) });
        Box box = new Box { Location = new Point(20, 70), Size = new Size(520, 290) };
        f.Controls.Add(box);
        RichTextBox rt = new RichTextBox { ReadOnly = true, BorderStyle = BorderStyle.None, BackColor = CPanel, ForeColor = CText, DetectUrls = false,
            Location = new Point(16, 12), Size = new Size(488, 266), ScrollBars = RichTextBoxScrollBars.Vertical, TabStop = false, Cursor = Cursors.Default };
        box.Controls.Add(rt);
        try { SetWindowTheme(rt.Handle, "DarkMode_Explorer", null); } catch { }   // (its scrollbar: dark, not Windows' white one)
        Font fTime = Px(12f, 400), fText = Px(13f, 400);
        int tab = TextRenderer.MeasureText("00:00:00", fTime).Width + S(12);   // (the texts in a column after the times)
        for (int i = all.Length - 1; i >= 0; i--)                 // (the newest first)
        {
            Said x = all[i];
            int argb = x.C.ToArgb();
            rt.SelectionTabs = new[] { tab }; rt.SelectionIndent = 0; rt.SelectionHangingIndent = tab;
            rt.SelectionFont = fTime; rt.SelectionColor = argb == CRed.ToArgb() ? CRed : argb == CAmber.ToArgb() ? CAmber : CDim;
            rt.AppendText(x.At.ToString("HH:mm:ss") + "\t");
            rt.SelectionFont = fText; rt.SelectionColor = CText;
            rt.AppendText(x.Text + (i > 0 ? "\n" : ""));
        }
        if (all.Length == 0) { rt.SelectionFont = fText; rt.SelectionColor = CDim; rt.AppendText("Nothing yet."); }
        Tile ok = new Tile("Close", null, CButton, CButtonLine, CText) { Location = new Point(560 - 20 - 110, 374), Size = new Size(110, 32), Small = true, Keyed = true };
        ok.Click += delegate { f.Close(); };
        f.Controls.Add(ok);
        f.KeyDown += delegate (object o, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) f.Close(); };
        f.Shown += delegate { rt.SelectionStart = 0; rt.SelectionLength = 0; rt.ScrollToCaret(); ok.Focus(); };
        Dpi(f);
        f.ShowDialog(form);
        f.Dispose();
    }

    // Help > Co-op guide: the guide of the Uplink installed here. A beta's (the beta channel, or a pre-release
    // installed) is on the beta branch: GitHub's front page shows the stable version's, whose keys differ. In French
    // when Windows is and this version has one (COOP.fr.md, from 2.8 beta 3)
    static string CoopGuideUrl()
    {
        return CoopGuideUrl(Cfg("upd_channel"), Installed, CultureInfo.CurrentUICulture.TwoLetterISOLanguageName,
            File.Exists(Path.Combine(UplinkDir, "COOP.fr.md")));
    }
    static string CoopGuideUrl(string channel, string installed, string lang, bool frGuide)
    {
        SemVer v = SemVer.Parse(installed);
        bool beta = channel == "beta" || (v != null && v.IsPre);
        return "https://github.com/" + UPLINK_REPO + "/blob/" + (beta ? "beta" : UPLINK_BRANCH) + "/COOP" + (lang == "fr" && frGuide ? ".fr" : "") + ".md";
    }

    // what changed, version by version (WHATSNEW.txt of the installed Uplink: a version number alone on its line, then
    // its "- " lines, continued on lines that start with spaces): can be read again at any time
    // Settings > COMMUNITY > Credits (and the Help menu): the people whose tests, reports and work went into Uplink
    static readonly string[] CREDITS = { "Murphplug (Callemann)", "GrummelFritz", "Breeley", "MinnieTheMoocher", "joerg", "latro", "zjorz" };
    static void Credits()
    {
        Form f = new Form { Text = "Credits", StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(420, 366), BackColor = CBack,
            FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, ShowInTaskbar = false };
        try { f.Icon = form.Icon; } catch { }
        DarkBar(f);
        f.Controls.Add(new Label { Text = "CREDITS", Font = Px(24f, 600), ForeColor = CAmber, AutoSize = true, Location = new Point(22, 16) });
        f.Controls.Add(new Panel { BackColor = CAmber, Location = new Point(24, 54), Size = new Size(90, 2) });
        f.Controls.Add(new Label { Text = "Terra Nova Uplink and Terra Nova Plus by skw-1337.", Font = Px(13f, 400), ForeColor = CText, AutoSize = true, Location = new Point(22, 72) });
        f.Controls.Add(new Label { Text = "Thanks for the tests, reports and ideas:", Font = Px(13f, 400), ForeColor = CDim, AutoSize = true, Location = new Point(22, 104) });
        f.Controls.Add(new Label { Text = string.Join("\n", CREDITS), Font = Px(15f, 600), ForeColor = CText, AutoSize = true, Location = new Point(34, 132) });
        f.Controls.Add(new Label { Text = "Terra Nova: Strike Force Centauri by Looking Glass Technologies.", Font = Px(11.5f, 400), ForeColor = CDim, AutoSize = true, Location = new Point(22, 330) });
        f.ShowDialog(form);
    }

    static void WhatsNew()
    {
        string text = "";
        try { if (File.Exists(NewsFile)) text = File.ReadAllText(NewsFile).Replace("\r\n", "\n"); } catch { }
        Form f = new Form { Text = "What's new", StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(600, 470), BackColor = CBack,
            FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, ShowInTaskbar = false };
        try { f.Icon = form.Icon; } catch { }
        Font head = Px(24f, 600);
        f.Controls.Add(new Label { Text = "WHAT'S NEW", Font = head, ForeColor = CAmber, AutoSize = true, Location = new Point(22, 16) });
        f.Controls.Add(new Panel { BackColor = CAmber, Location = new Point(24, 54), Size = new Size(90, 2) });
        Box box = new Box { Location = new Point(20, 70), Size = new Size(560, 334) };
        f.Controls.Add(box);
        RichTextBox rt = new RichTextBox { ReadOnly = true, BorderStyle = BorderStyle.None, BackColor = CPanel, ForeColor = CText, DetectUrls = false,
            Location = new Point(16, 12), Size = new Size(536, 310), ScrollBars = RichTextBoxScrollBars.Vertical, TabStop = false, Cursor = Cursors.Default };
        box.Controls.Add(rt);
        try { SetWindowTheme(rt.Handle, "DarkMode_Explorer", null); } catch { }   // (its scrollbar: dark, not Windows' white one)
        Font fVer = Px(17f, 600), fItem = Px(13f, 400);
        List<string> items = new List<string>();
        Action flush = delegate {
            foreach (string it in items)
            {
                rt.SelectionFont = fItem; rt.SelectionColor = CText; rt.SelectionIndent = S(8); rt.SelectionHangingIndent = S(16);
                rt.AppendText("\u2022  " + it + "\n");
            }
            items.Clear();
        };
        bool any = false;
        foreach (string raw in text.Split('\n'))
        {
            string l = raw.TrimEnd();
            if (l.StartsWith("- ")) items.Add(l.Substring(2).Trim());
            else if (l.StartsWith(" ") && items.Count > 0) items[items.Count - 1] += " " + l.Trim();
            else if (Regex.IsMatch(l, "^[0-9]+([.][0-9]+)+( (beta|rc) [0-9]+)?$"))     // ("2.7", "2.7.1", "2.8 beta 1")
            {
                flush();
                rt.SelectionIndent = 0; rt.SelectionHangingIndent = 0;
                if (any) { rt.SelectionFont = Px(7f, 400); rt.AppendText("\n"); }
                rt.SelectionFont = fVer; rt.SelectionColor = CAmber; rt.AppendText("Version " + l + "\n");
                any = true;
            }
        }
        flush();
        if (!any) { rt.SelectionFont = fItem; rt.SelectionColor = CDim; rt.AppendText("Nothing to show yet: click PLAY once so Uplink gets downloaded."); }
        rt.SelectionStart = 0; rt.SelectionLength = 0;
        Tile ok = new Tile("Close", null, CButton, CButtonLine, CText) { Location = new Point(600 - 20 - 110, 420), Size = new Size(110, 32), Small = true };
        ok.Click += delegate { f.Close(); };
        f.Controls.Add(ok);
        f.Shown += delegate { rt.SelectionStart = 0; rt.ScrollToCaret(); ok.Focus(); };
        Set("news_seen", Cfg("uplink_sha")); SaveCfg();
        Dpi(f);
        f.ShowDialog(form);
    }

    static void Fit()
    {
        form.ClientSize = new Size(S(SB + MW), S(MH + (logBox.Visible ? 152 : 0)));
        side.Height = form.ClientSize.Height;
        toast.Place();
    }

    static Font Pick(string[] families, float size, FontStyle style)
    {
        foreach (string f in families)
            using (Font t = Sized(f, size * DpiGdi / 72f, style))
                if (t.Name == f) return Sized(f, size * DpiGdi / 72f, style);
        return null;
    }

    // a panel with rounded corners and a thin border (the dialogs')
    class Box : Panel
    {
        public Box() { BackColor = CPanel; DoubleBuffered = true; ResizeRedraw = true; }
        protected override void OnPaintBackground(PaintEventArgs e)
        {
            e.Graphics.Clear(Parent != null ? Parent.BackColor : CBack);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (GraphicsPath p = Round(new Rectangle(0, 0, Width - 1, Height - 1), 10))
            using (Brush b = new SolidBrush(CPanel))
            using (Pen l = new Pen(CLine))
            { e.Graphics.FillPath(b, p); e.Graphics.DrawPath(l, p); }
        }
    }

    // a flat rounded button of the dialogs: an icon (Segoe's icon font) above its label, or the label alone (Small)
    class Tile : Control
    {
        public string Icon; public Color Fill, Line, Ink; public bool Small; bool over;
        public bool Keyed;                                        // Enter or Space presses it, a ring shows the keyboard's focus (not on Delete tiles)
        public Tile(string text, string icon, Color fill, Color line, Color ink)
        {
            Text = text; Icon = icon; Fill = fill; Line = line; Ink = ink; Cursor = Cursors.Hand;
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        }
        protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override bool IsInputKey(Keys k) { return Keyed && (k == Keys.Enter || k == Keys.Space) || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (Keyed && Enabled && (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) && e.Modifiers == Keys.None) { e.Handled = true; OnClick(EventArgs.Empty); return; }
            base.OnKeyDown(e);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : CBack);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            Color f = !Enabled ? Mix(Fill, CBack, 0.5f) : over ? ControlPaint.Light(Fill, 0.18f) : Fill;
            using (GraphicsPath p = Round(new Rectangle(0, 0, Width - 1, Height - 1), Small ? 8 : 10))
            using (Brush b = new SolidBrush(f))
            using (Pen l = new Pen(over && Enabled ? ControlPaint.Light(Line, 0.4f) : Line, Small ? 1f : 1.5f))
            { g.FillPath(b, p); g.DrawPath(l, p); }
            if (Keyed && Focused && ShowFocusCues)
                using (GraphicsPath p = Round(new Rectangle(2, 2, Width - 5, Height - 5), Small ? 6 : 8))
                using (Pen l = new Pen(Color.White, 1.5f)) g.DrawPath(l, p);
            Color ink = Enabled ? Ink : Mix(Ink, CBack, 0.5f);
            Font tf = Small ? FBody : FHead;
            Size ts = TextRenderer.MeasureText(Text, tf);
            if (Icon == null || FIcon == null || Small)
            {
                TextRenderer.DrawText(g, Text, tf, ClientRectangle, ink, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
                return;
            }
            Size isz = TextRenderer.MeasureText(Icon, FIcon);
            int top = (Height - isz.Height - ts.Height + 2) / 2;
            TextRenderer.DrawText(g, Icon, FIcon, new Rectangle(0, top, Width, isz.Height), ink, TextFormatFlags.HorizontalCenter);
            TextRenderer.DrawText(g, Text, tf, new Rectangle(0, top + isz.Height - 2, Width, ts.Height), ink, TextFormatFlags.HorizontalCenter);
        }
    }

    static ContextMenuStrip ToolsMenu()
    {
        ContextMenuStrip m = Menu();
        m.Items.Add("Open the folder", null, delegate { Process.Start("explorer.exe", "\"" + Root + "\""); });
        m.Items.Add("Check for updates now", null, delegate { UpdCheckNow(); });
        DemoMenu(m);
        m.Items.Add("Repair (download everything again)", null, delegate { Repair(); });
        UpdToolsItems(m);
        m.Items.Add(new ToolStripSeparator());
        m.Items.Add("Uninstall…", null, delegate { Uninstall(); });
        return m;
    }

    static void Ui(Action a)
    {
        if (form == null || form.IsDisposed) return;
        try { if (form.InvokeRequired) form.BeginInvoke(a); else a(); } catch { }
    }

    // what is going on: said in the toast (top right of the page, or the strip at the foot of a page of cards), kept
    // in Help > Recent messages and in the log
    static void Status(string s, Color c)
    {
        Remember(s, c);
        statusRed = c.ToArgb() == CRed.ToArgb();
        if (s.StartsWith("Downloading ")) stepSaid = StepOf(s);   // (what a failed download names: see FailOf)
        UxStatus(s);                                          // (what PLAY and the line under it show)
        Ui(delegate { if (toast != null) toast.Say(s, c); });
        Log("== " + s);
        int m = playing;
        if (m > 0) PlayStatus(m, s, c);                       // (a mission played on the copy: the map viewer is told too)
    }
    static bool statusRed;                                     // (the last line said why something did not happen)
    static void Progress(int pct)
    {
        if (pct > 0 && busy && phase == Phase.Preparing) SetPhase(Phase.Downloading);   // (a download said nothing first: PLAY waiting for Update now's)
        if (!dlActive) { if (pct > 0) fetchState = 1; else if (fetchState == 1) fetchState = 2; }   // (UFetch's: receiving, then received)
        Ui(delegate { barFill.Size = new Size(bar.Width * Math.Max(0, Math.Min(100, pct)) / 100, bar.Height); lastPct = pct; BarUi(); });
    }

    // the session line (co-op only), at the top of the Co-op page while a session runs
    static void Session(string s, Color c)
    {
        Ui(delegate {
            sessionLabel.Text = s + (sessionPing != "" && c == CGreen ? "   ·   " + sessionPing : "");
            sessionLed.On = c; sessionLed.Invalidate();
            sessionRow.Visible = s != "No session.";
        });
    }

    static void Log(string s)
    {
        string line = DateTime.Now.ToString("HH:mm:ss") + "  " + s;
        try { lock (mine) File.AppendAllText(LogPath, line + "\r\n"); } catch { }
        Ui(delegate { if (logBox != null) logBox.AppendText(line + "\r\n"); });
    }

    static void RefreshUi()
    {
        bool[] have = { File.Exists(Path.Combine(UplinkDir, "project.godot")), File.Exists(GodotExe), File.Exists(TnpExe), File.Exists(TnpCoopExe),
                        File.Exists(PythonExe), Process.GetProcessesByName("steam").Length > 0 };
        for (int i = 0; i < leds.Length; i++)
        {
            leds[i].On = have[i] ? CGreen : CLedOff;
            leds[i].Text = (string)leds[i].Tag + (i == 0 && have[0] && Cfg("uplink_sha").Length >= 7 ? " " + Cfg("uplink_sha").Substring(0, 7) : "");
            leds[i].Invalidate();
        }
        noUpd = NoUpdate;
        needInstall = !noUpd && (!have[0] || !have[1] || !have[2] || !have[4]);   // (what PLAY installs: INSTALL)
        uplinkMissing = !have[0];
        ButtonsUi();
        bool b = busy;
        gameBtn.Enabled = gameBtn2.Enabled = gameLine.Enabled = gameLine2.Enabled = toolsBtn.Enabled = checkBtn.Enabled = !b;
        BenchUi(b);
        UpdNowUi();                                           // (Update now: greyed while something runs)
        LoadHeroes();                                         // (a first installation: the pictures have just come)
        LegacyUi();                                           // (the map viewer may have put the game's files back)
    }

    // while something runs, the button that started it shows PREPARING, then STOP once the window of the run is up
    // (PLAY and MAP VIEWER: whatever runs); a click on either stops it (BusyClick)
    static void ButtonsUi()
    {
        if (playBtn == null) return;
        bool b = busy, up = b && phase == Phase.GameUp, glow = (playBtn.Stop || playBtn.Busy) != b;
        playBtn.Stop = mapBtn.Stop = up;
        playBtn.Busy = mapBtn.Busy = b && !up;
        hostBtn.Stop = up && running == Mode.Host;
        hostBtn.Busy = b && !up && running == Mode.Host;
        joinBtn.Stop = up && running == Mode.Join;
        joinBtn.Busy = b && !up && running == Mode.Join;
        hostBtn.Enabled = !b || running == Mode.Host;
        joinBtn.Enabled = !b || running == Mode.Join;
        playBtn.Text = PlayLabel();
        if (glow) { pages[0].Dirty(); pages[2].Dirty(); }
        foreach (Control c in new Control[] { playBtn, mapBtn, hostBtn, joinBtn }) c.Invalidate();
    }

    // ------------------------------------------------------------------ settings
    static void LoadCfg()
    {
        if (!File.Exists(Ini)) return;
        foreach (string l in File.ReadAllLines(Ini))
        {
            int e = l.IndexOf('=');
            if (e > 0 && !l.StartsWith(";")) cfg[l.Substring(0, e).Trim()] = l.Substring(e + 1).Trim();
        }
    }

    static void SaveCfg()
    {
        StringBuilder sb = new StringBuilder("; Terra Nova Uplink\r\n");
        lock (cfg) foreach (KeyValuePair<string, string> kv in cfg) sb.Append(kv.Key + " = " + kv.Value + "\r\n");
        try { File.WriteAllText(Ini, sb.ToString()); } catch { }
    }

    static string Cfg(string k) { string v; lock (cfg) return cfg.TryGetValue(k, out v) ? v : ""; }
    static void Set(string k, string v) { lock (cfg) cfg[k] = v; }

    static void LoadOptions()
    {
        int s = Array.IndexOf(SIZES, Cfg("window"));
        sizeBox.Selected = s >= 0 ? s : 3;                       // (nothing chosen yet, a new installation: Fullscreen)
        double sens;
        sensBar.Value = double.TryParse(Cfg("mouse"), NumberStyles.Float, CultureInfo.InvariantCulture, out sens) ?
            Math.Max(2, Math.Min(30, (int)Math.Round(sens * 10))) : 10;
        SensLabel();
        invertBox.Checked = Cfg("invert_y") == "1";
        crossBox.Selected = Math.Max(0, Array.IndexOf(CROSSHAIRS, Cfg("crosshair")));
        runTick.Checked = Cfg("shift_run") == "1";
        fpsBox.Checked = Cfg("fps_counter") == "1";              // (off unless asked for: ticket #13)
        hudTick.Checked = Cfg("hud_colours") != "0";             // (on unless turned off)
        editTick.Checked = Cfg("mission_editor") == "1";         // (off unless asked for)
        introBox.Checked = Cfg("skip_intro") == "1";
        lookTick.Checked = Cfg("instant_look") != "0";           // (on unless turned off)
        cheatTick.Checked = Cheats();                            // (off unless asked for)
        FillMissions();                                          // (the list depends on it)
        oldBox.Checked = Cfg("old_school") == "1";          // off unless the player turned it on (2.8: new installs start modern)
        wheelTick.Checked = Cfg("order_wheel") == "1";           // (off unless asked for)
        routesTick.Checked = Cfg("squad_routes") != "0";
        strictTick.Checked = Cfg("strict_orders") != "0";        // (on unless turned off)
        AccessLoad();
        for (int i = 0; i < FX.Length; i++) fxTicks[i].Checked = Cfg("fx_" + FX[i]) != "0";   // (the extras: on unless turned off)
        smokeTick.Checked = Cfg("fx_smoke") != "0"; mirrorTick.Checked = Cfg("fx_mirror") != "0";
        // the graphics preset: none saved yet, Custom over an earlier launcher's switches (kept as they are), a new
        // installation Modern (its values set)
        if (Array.IndexOf(PRESET_IDS, Cfg("gfx_preset")) < 0)
        {
            string p = PresetNow();
            Set("gfx_preset", p);
            if (p != "custom")
            {
                int pi = Array.IndexOf(PRESET_IDS, p);
                for (int j = 0; j < GFX_KEYS.Length; j++) gfxSw[j].Checked = PRESET_VALUES[pi][j] == 1;
            }
        }
        PresetUi();
        int cap;
        capValue = int.TryParse(Cfg("fps_cap"), out cap) && cap > 0 ? cap : 0;
        FillCap();
        padBox.Checked = Cfg("gamepad") == "1";                               // (off unless asked for; up to 2.7 it was on unless turned off)
        int mi;
        string start = Cfg("start_at") != "" ? Cfg("start_at") : Cfg("lab_mission");   // (1.x: the lab's selector)
        missionBox.Selected = int.TryParse(start, out mi) && mi >= 0 && mi < missionBox.Items.Count && (mi == 0 || OwnSave(Game())) ? mi : 0;
        ReadSharp();
    }

    // every option of the pages into the ini (at each change, before each start, when the window closes)
    static void SaveOptions()
    {
        if (sizeBox == null || loading) return;
        Set("mode", "coop");                                     // (the 1v1 mode is being redone: nothing here asks for it)
        Set("window", SIZES[sizeBox.Selected]);
        Set("mouse", (sensBar.Value / 10.0).ToString("0.0", CultureInfo.InvariantCulture));
        Set("invert_y", invertBox.Checked ? "1" : "0");
        Set("crosshair", CROSSHAIRS[crossBox.Selected]);
        Set("shift_run", runTick.Checked ? "1" : "0");
        Set("fps_counter", fpsBox.Checked ? "1" : "0");
        Set("hud_colours", hudTick.Checked ? "1" : "0");
        Set("mission_editor", editTick.Checked ? "1" : "0");
        Set("skip_intro", introBox.Checked ? "1" : "0");
        Set("instant_look", lookTick.Checked ? "1" : "0");
        Set("cheats", cheatTick.Checked ? "1" : "0");
        Set("old_school", oldBox.Checked ? "1" : "0");
        Set("order_wheel", wheelTick.Checked ? "1" : "0");
        Set("strict_orders", strictTick.Checked ? "1" : "0");
        Set("squad_routes", routesTick.Checked ? "1" : "0");
        AccessSave();
        for (int i = 0; i < FX.Length; i++) Set("fx_" + FX[i], fxTicks[i].Checked ? "1" : "0");
        Set("fx_smoke", smokeTick.Checked ? "1" : "0"); Set("fx_mirror", mirrorTick.Checked ? "1" : "0");
        Set("fps_cap", capValue > 0 ? Math.Max(20, Math.Min(1000, capValue)).ToString() : "0");
        Set("gamepad", padBox.Checked ? "1" : "0");
        Set("start_at", missionBox.Selected.ToString());
        SaveCfg();
    }

    static string UplinkDir { get { return Path.Combine(Comp, "uplink"); } }
    static string GodotExe { get { return Path.Combine(Comp, "godot", "Godot_v" + GODOT_VER + "-stable_win64.exe"); } }
    static string TnpDir { get { return Path.Combine(Comp, "tnplus"); } }                // TN+ (main): PLAY
    static string TnpExe { get { return Path.Combine(TnpDir, "TNPlus.exe"); } }
    static string TnpCoopDir { get { return Path.Combine(Comp, "tnplus_coop"); } }       // TN+ co-op build: HOST
    static string TnpCoopExe { get { return Path.Combine(TnpCoopDir, "TNPlus.exe"); } }
    static string PythonExe { get { return Path.Combine(Comp, "python", "python.exe"); } }
    // Uplink's own folder (Godot's user://: under %APPDATA%, which Godot reads from the environment). An Uplink that
    // comes with an override.cfg naming a folder of its own (a test copy) keeps its files there, as Godot does.
    static string GodotData
    {
        get
        {
            string a = Environment.GetEnvironmentVariable("APPDATA");
            if (string.IsNullOrEmpty(a)) a = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            try
            {
                string o = Path.Combine(UplinkDir, "override.cfg"), t = File.Exists(o) ? File.ReadAllText(o) : "";
                Match m = Regex.Match(t, "(?m)^\\s*config/custom_user_dir_name\\s*=\\s*\"([^\"]+)\"");
                if (m.Success && Regex.IsMatch(t, "(?m)^\\s*config/use_custom_user_dir\\s*=\\s*true")) return Path.Combine(a, m.Groups[1].Value);
            }
            catch { }
            return Path.Combine(a, "Godot", "app_userdata", "Terra Nova Uplink");
        }
    }

    // A test folder: with a file no_update.txt beside the exe, nothing is looked for on GitHub and nothing is
    // downloaded, built or replaced (Uplink, Terra Nova Plus, Godot, Python, the launcher itself): what is in
    // components\ is used as it is, and what is missing is said. Not for a normal installation.
    static bool NoUpdate { get { return File.Exists(Path.Combine(Root, "no_update.txt")); } }

    static void Missing(string what)
    {
        if (NoUpdate) throw new Exception(what + " is not in this folder, and updates are off here (no_update.txt).");
    }

    // ---- the TN+ co-op build before HOST A GAME, with updates off. components\tnplus_coop\TNPlus.exe is then whatever
    // was put there: on 02/12/2026 a host ran an older co-op build than his Uplink expected (the guest's missiles flew
    // flat) and only the bridge's log said so; with none there the launcher only said "not in this folder", and HOST
    // was clicked 8 times in 18 s. What this Uplink expects is in its live\coop_build.py (WANT, CAVE and its Piece
    // lines: the build that brought each piece, its site in the game, what the host reads without it). The exe names
    // its build in TN+'s version string ("1.2.3-coop6", kept in the exe as UTF-16) and carries the sites of its pieces
    // (TNPlusCoop.cs's At table, 4 bytes each): as expected when it names WANT or later, or when it carries every site.
    struct CoopPiece { public int Level; public string Name; public uint Site; public string Host; }

    // what components\uplink expects: WANT (0: it does not say, an Uplink from before 2.8 beta 3), CAVE, the pieces
    static int TnpCoopWant(out uint cave, out List<CoopPiece> pieces)
    {
        cave = 0;
        pieces = new List<CoopPiece>();
        string t;
        try { t = File.ReadAllText(Path.Combine(UplinkDir, "live", "coop_build.py")); } catch { return 0; }
        Match w = Regex.Match(t, @"(?m)^WANT\s*=\s*(\d+)"), c = Regex.Match(t, @"(?m)^CAVE\s*=\s*0x([0-9A-Fa-f]+)");
        if (!w.Success) return 0;
        if (c.Success) cave = Convert.ToUInt32(c.Groups[1].Value, 16);
        foreach (Match m in Regex.Matches(t, "Piece\\(\\s*(\\d+)\\s*,\\s*'(\\w+)'\\s*,\\s*0x([0-9A-Fa-f]+)\\s*,\\s*\"([^\"]*)\""))
            pieces.Add(new CoopPiece { Level = int.Parse(m.Groups[1].Value), Name = m.Groups[2].Value, Site = Convert.ToUInt32(m.Groups[3].Value, 16), Host = m.Groups[4].Value });
        return int.Parse(w.Groups[1].Value);
    }

    // the co-op build a TNPlus.exe names ("1.2.3-coop6"; "" none: not a co-op build, or one that does not say)
    static string TnpBuildName(byte[] b)
    {
        for (int k = 0; k < 2 && b.Length > 2; k++)
        {
            Match m = Regex.Match(Encoding.Unicode.GetString(b, k, (b.Length - k) & ~1), @"\d+\.\d+\.\d+-coop\d+(?:\.\d+)?");
            if (m.Success) return m.Value;
        }
        return "";
    }

    static bool HasU32(byte[] b, uint v)
    {
        byte b0 = (byte)v, b1 = (byte)(v >> 8), b2 = (byte)(v >> 16), b3 = (byte)(v >> 24);
        for (int i = 0; i + 3 < b.Length; i++)
            if (b[i] == b0 && b[i + 1] == b1 && b[i + 2] == b2 && b[i + 3] == b3) return true;
        return false;
    }

    // components\tnplus_coop\TNPlus.exe against what this Uplink expects: null when as expected (or nothing to say: no
    // exe, an Uplink that does not tell), else what is off, in a sentence. build: the version the exe names ("" none);
    // want: the build this Uplink expects (0: it does not say)
    static string TnpCoopOff(out string build, out int want)
    {
        build = "";
        uint cave;
        List<CoopPiece> pieces;
        want = TnpCoopWant(out cave, out pieces);
        byte[] b;
        try { b = File.ReadAllBytes(TnpCoopExe); } catch { return null; }
        build = TnpBuildName(b);
        Match lv = Regex.Match(build, @"-coop(\d+)");
        int level = lv.Success ? int.Parse(lv.Groups[1].Value) : -1;
        if (want == 0 || level >= want) return null;
        if (level < 0 && cave != 0 && !HasU32(b, cave))
            return "components\\tnplus_coop\\TNPlus.exe is not Terra Nova Plus (co-op): your friend wouldn't be able to play.";
        // an exe that names its build: what came after it (a piece can be a change inside the cave, with no site of
        // its own: coop7's). One that does not: the sites it carries
        int wanted = want;
        List<CoopPiece> miss = level >= 0 ? pieces.FindAll(p => p.Level > level && p.Level <= wanted)
                                          : pieces.FindAll(p => p.Level <= wanted && !HasU32(b, p.Site));
        if (miss.Count == 0) return null;                  // (a build that does not say coopN but has every piece)
        CoopPiece top = miss[0];
        foreach (CoopPiece p in miss) if (p.Level > top.Level) top = p;
        return "components\\tnplus_coop\\TNPlus.exe is an older co-op build of Terra Nova Plus (" + (build != "" ? build : "version unknown") +
            "); this Uplink needs coop" + want + " or later: " + top.Host + ".";
    }

    // before HOST A GAME with updates off: none there, said plainly what to do (not started); an older one, said what is
    // off and asked (No by default). false: not started
    static bool TnpCoopReady()
    {
        string dir = TnpCoopDir;
        if (!File.Exists(TnpCoopExe))
        {
            Log("HOST: no TN+ co-op build in " + dir + ", and updates are off here");
            MessageBox.Show(form, "Hosting needs Terra Nova Plus (co-op), and this folder doesn't have it.\r\n\r\n" +
                "Updates are off in this folder (no_update.txt), so the launcher doesn't download it. Put the TNPlus.exe of Terra Nova Plus (co-op) in:\r\n\r\n" +
                dir + "\r\n\r\n(whoever gave you this folder has it), then click HOST A GAME again.", TITLE, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            Status("Not started: put the TNPlus.exe of Terra Nova Plus (co-op) in components\\tnplus_coop, then click HOST A GAME again.", CRed);
            return false;
        }
        string build;
        int want;
        string off = TnpCoopOff(out build, out want);
        Log("HOST: TN+ co-op build " + (build != "" ? build : "(version unknown)") + (off != null ? ": " + off :
            want > 0 ? ", as this Uplink expects (coop" + want + ")" : " (this Uplink does not say which it expects)"));
        if (off == null) return true;
        if (MessageBox.Show(form, off + "\r\n\r\nUpdates are off in this folder (no_update.txt), so the launcher doesn't replace it. " +
                "Put the TNPlus.exe of this Uplink's Terra Nova Plus (co-op) in " + dir + " (whoever gave you this folder has it).\r\n\r\nHost anyway?",
                TITLE, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) == DialogResult.Yes)
        {
            Log("HOST: hosting anyway with that build");
            return true;
        }
        Status("Not started: put this Uplink's Terra Nova Plus (co-op) in components\\tnplus_coop, then click HOST A GAME again.", CAmber);
        return false;
    }

    // ------------------------------------------------------------------ the game folder (GOG, Steam, or picked)
    static bool IsGame(string d) { return !string.IsNullOrEmpty(d) && File.Exists(Path.Combine(d, "TNOVA", "DATA", "RESMISS.RES")); }
    static bool IsSteam(string d) { return d.IndexOf("steamapps", StringComparison.OrdinalIgnoreCase) >= 0; }

    // A folder TN+ can start the game in: the same test as its IsInstall (TNPlus.cs, both lines: _DOSBOX\dosbox-staging.exe
    // and the dosbox_terranova_windows.conf it starts it with), the DOSBox Staging of Steam's edition and GOG's Beta
    // channel. A copy installed from a CD has its own DOSBox: TN+ refuses it, so PLAY and HOST say so and start nothing
    static bool CanStart(string d)
    {
        return !string.IsNullOrEmpty(d) && File.Exists(Path.Combine(d, "_DOSBOX", "dosbox-staging.exe"))
            && File.Exists(Path.Combine(d, "_DOSBOX", "dosbox_terranova_windows.conf"));
    }

    // TN+ gives HD (which Uplink needs) only to an exe whose SHA-256 it knows (TNPlus.cs HdAvailable: TNOVA\__FF.EXE's
    // hash among its own, written in it as text). So that list is read in the TN+ about to start the game, never copied
    // here. False only when sure: no exe, or one that TN+ does not name. Anything unreadable: true, as before
    static bool TnpKnowsExe(string d, string tnp)
    {
        try
        {
            string exe = Path.Combine(d, "TNOVA", "__FF.EXE");
            return File.Exists(exe) && TnpKnows(File.ReadAllBytes(tnp), File.ReadAllBytes(exe));
        }
        catch { return true; }
    }

    // TN+'s French hashes were taken from a copy of the French CD exe with one byte changed (0xC3 at FR_ODD_BYTE, 0x53 on
    // the CD). The TN+ builds that take the CD exe (both lines, ExeSha in TNPlus.cs) hash a French exe found with 0x53
    // there as if it had 0xC3, so the untouched CD exe and the one they prepared are known too. The same rule here, on a
    // copy in memory (the player's file is never written): only when the exe's own hash is not named, only at the French
    // exe's size (English exes keep their own hash, as in ExeSha), and the hash it gives must be named in that TN+. The
    // hash list still comes from the TN+ itself; with a TN+ that lacks the rule, such an exe goes on to a game without
    // HD, as it did before this check (tests: live/test_launcher_exe.py)
    const int FR_ODD_BYTE = 0xE093C;
    static bool TnpKnows(byte[] tnp, byte[] exe)
    {
        if (HasUtf16(tnp, ShaOf(exe))) return true;
        if (exe.Length != FR_EXE || exe[FR_ODD_BYTE] != 0x53) return false;
        byte[] c = (byte[])exe.Clone();
        c[FR_ODD_BYTE] = 0xC3;
        return HasUtf16(tnp, ShaOf(c));
    }

    static string ShaOf(byte[] b)
    {
        using (System.Security.Cryptography.SHA256 h = System.Security.Cryptography.SHA256.Create()) return Hex(h.ComputeHash(b));
    }

    // s written in b as UTF-16 text (how .NET keeps a program's string constants)
    static bool HasUtf16(byte[] b, string s)
    {
        byte[] h = Encoding.Unicode.GetBytes(s);
        for (int i = 0; i + h.Length <= b.Length; i++)
            if (b[i] == h[0])
            {
                int k = 1;
                while (k < h.Length && b[i + k] == h[k]) k++;
                if (k == h.Length) return true;
            }
        return false;
    }

    // why PLAY or HOST stopped on this copy: nodosbox (no Steam / GOG DOSBox), noexe (TN+ doesn't know the exe),
    // noaddr (the bridge has no addresses for it, exit code 7; closed: the game it started was closed)
    static FailInfo NoStartInfo(string kind, bool closed = false)
    {
        string cd = CdStore(Game()) == null ? " Installed from a CD? Set up a CD copy can prepare a copy from your own CD." : "";   // (never for a Steam or GOG copy)
        if (kind == "nodosbox")
            return Fail(kind, "This copy has no DOSBox from Steam or GOG",
                "Uplink starts the game in the DOSBox Staging of the Steam edition and GOG's Beta channel." + (cd != "" ? cd : " More in the README."));
        if (kind == "noexe")
            return Fail(kind, "This game's exe isn't one Uplink can use",
                "Terra Nova Plus doesn't know this TNOVA\\__FF.EXE, so it can't give it the HD Uplink needs." + cd);
        return Fail("noaddr", "Uplink doesn't know this version of the game",
            "Uplink can't follow the game with this TNOVA\\__FF.EXE." + (closed ? " The game was closed." : ""));
    }

    // GOG Galaxy's default build (its "1.08", 2019) keeps the game in TN\ and runs it in DOSBox 0.74. Uplink needs the
    // build Steam ships (TNOVA\, DOSBox Staging in _DOSBOX\), which GOG offers as its Beta branch: say so instead of
    // "not found" (the same test as TN+ 1.2.4's)
    // (Galaxy's own labels: "More" is the sliders button next to Play, locales\en-US\final.json)
    const string OLD_GOG_WHY = "Uplink needs the newer build, the same as Steam's, which GOG offers as a beta.";
    const string OLD_GOG_HOW = "In GOG Galaxy, on the game's page, click More (the sliders button next to Play) > Manage installation > Configure... > Beta channels, pick Beta and let it update. " +
        "Saves from the old build are in its cloud_saves\\TN folder: copy the SAVE*.RES files into TNOVA. Then come back here.";
    const string OLD_GOG = "This is GOG Galaxy's default build of Terra Nova (1.08). " + OLD_GOG_WHY + "\r\n\r\n" + OLD_GOG_HOW;
    static bool IsOldGog(string d)
    {
        return !string.IsNullOrEmpty(d) && !IsGame(d)
            && (File.Exists(Path.Combine(d, "TN", "__FF.EXE")) || File.Exists(Path.Combine(d, "dosboxTerraNova.conf")));
    }

    // a game folder before PLAY, HOST, JOIN, MAP VIEWER or Saves: the one found, else GOG's 1.08 build explained, then the
    // folder picker (false: still none)
    static bool EnsureGame()
    {
        if (Game() != null) return true;
        string old = OldGog();
        if (old != null && MessageBox.Show(form, "GOG Galaxy's default build of Terra Nova (1.08) is in " + old + ". " + OLD_GOG_WHY + "\r\n\r\n" + OLD_GOG_HOW +
                "\r\n\r\n" + "Pick another Terra Nova folder now?", TITLE, MessageBoxButtons.YesNo) != DialogResult.Yes) return false;
        if (PickGame()) return false;                         // (a game installed from a CD: Set up a CD copy was opened)
        return Game() != null;
    }

    // the first GOG 1.08 folder among the places a Terra Nova can be (null: none)
    static string OldGog()
    {
        foreach (string c in Candidates())
            try
            {
                string d = Path.GetFullPath(c.Trim().Trim('"'));
                if (d.Length > 3) d = d.TrimEnd('\\');
                if (IsOldGog(d)) return d;
            }
            catch { }
        return null;
    }

    static bool IsEnglish(string d) { return ExeSize(d) == EN_EXE; }
    static bool IsFrench(string d) { return ExeSize(d) == FR_EXE; }

    // the game's own __FF.EXE (TN+ keeps the original next to its patched copy); 0: none
    static long ExeSize(string d)
    {
        foreach (string f in new[] { "__FF.EXE.tnplus-original", "__FF.EXE" })
        {
            string p = Path.Combine(d ?? "", "TNOVA", f);
            if (File.Exists(p)) return new FileInfo(p).Length;
        }
        return 0;
    }

    // Hosting: the co-op code knew the English exe only up to Uplink 2.8 beta 5 and TN+ 1.2.3-coop9. The French one
    // (GOG francised) hosts when both know it: this Uplink's live\coop_build.py names the French site of TN+'s co-op
    // pieces (FRENCH_SITE, its game_addr.py has the French addresses), and components\tnplus_coop\TNPlus.exe carries
    // that site (its French row: coop9.1 and later). Else the English one, as before.
    static bool CanHost(string d) { return IsEnglish(d) || (IsFrench(d) && TnpCoopFrench()); }

    static bool TnpCoopFrench()
    {
        string t;
        byte[] b;
        try { t = File.ReadAllText(Path.Combine(UplinkDir, "live", "coop_build.py")); b = File.ReadAllBytes(TnpCoopExe); }
        catch { return false; }
        Match s = Regex.Match(t, @"(?m)^FRENCH_SITE\s*=\s*0x([0-9A-Fa-f]+)");
        return s.Success && HasU32(b, Convert.ToUInt32(s.Groups[1].Value, 16));
    }

    // with updates on, the French game alone on the PC: HOST goes on, the updates may bring a co-op build that knows it
    // (Live looks again once they are done). With an English install too, HOST takes that one as before.
    static bool FrenchMayHost(string d)
    {
        return !NoUpdate && FrenchHostHow(d) != null && Installs().Find(IsEnglish) == null;
    }

    // what HOST says when the French game cannot host (null: not the French game, or this Uplink does not know it)
    static string FrenchHostHow(string d)
    {
        string t;
        try { t = File.ReadAllText(Path.Combine(UplinkDir, "live", "coop_build.py")); } catch { return null; }
        if (d == null || !IsFrench(d) || !Regex.IsMatch(t, @"(?m)^FRENCH_SITE\s*=")) return null;
        return "Your game is the French one: Terra Nova Plus (co-op) in " + TnpCoopDir + " cannot host on it yet.";
    }

    static string Game()
    {
        string g = Cfg("game_dir");
        if (IsGame(g)) return g;
        List<string> l = Installs();
        if (l.Count == 0) return null;
        Set("game_dir", l[0]); SaveCfg();
        return l[0];
    }

    static string Edition(string d)
    {
        if (IsSteam(d)) return "STEAM";
        try { if (Directory.GetFiles(d, "goggame-*.info").Length > 0 || d.IndexOf("GOG", StringComparison.OrdinalIgnoreCase) >= 0) return "GOG"; }
        catch { }
        return "GAME";
    }

    // every Terra Nova on the PC: those of the candidates that hold the game, each once
    static List<string> Installs()
    {
        List<string> l = new List<string>();
        foreach (string c in Candidates())
            try
            {
                string d = Path.GetFullPath(c.Trim().Trim('"'));
                if (d.Length > 3) d = d.TrimEnd('\\');
                if (IsGame(d) && !l.Exists(x => string.Equals(x, d, StringComparison.OrdinalIgnoreCase))) l.Add(d);
            }
            catch { }
        return l;
    }

    // where a Terra Nova can be: GOG's and Steam's own records, Windows' list of installed programs (any edition), the
    // usual game folders of every drive, and the folders added with Browse
    static IEnumerable<string> Candidates()
    {
        List<string> l = new List<string>();
        foreach (string k in new[] { @"SOFTWARE\WOW6432Node\GOG.com\Games", @"SOFTWARE\GOG.com\Games" })
            try
            {
                using (RegistryKey r = Registry.LocalMachine.OpenSubKey(k))
                    if (r != null)
                        foreach (string id in r.GetSubKeyNames())
                            using (RegistryKey gk = r.OpenSubKey(id))
                            {
                                string name = (gk.GetValue("gameName") ?? gk.GetValue("GAMENAME") ?? "") as string ?? "";
                                if ((id == GOG_ID || name.IndexOf("Terra Nova", StringComparison.OrdinalIgnoreCase) >= 0) && gk.GetValue("path") != null)
                                    l.Add((string)gk.GetValue("path"));
                            }
            }
            catch { }
        foreach (RegistryKey hive in new[] { Registry.LocalMachine, Registry.CurrentUser })
            foreach (string k in new[] { @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall", @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall" })
                try
                {
                    using (RegistryKey r = hive.OpenSubKey(k))
                        if (r != null)
                            foreach (string id in r.GetSubKeyNames())
                                using (RegistryKey u = r.OpenSubKey(id))
                                {
                                    string name = u == null ? null : u.GetValue("DisplayName") as string, at = u == null ? null : u.GetValue("InstallLocation") as string;
                                    if (name != null && at != null && name.IndexOf("Terra Nova", StringComparison.OrdinalIgnoreCase) >= 0) l.Add(at);
                                }
                }
                catch { }
        try
        {
            using (RegistryKey r = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam"))
                if (r != null && r.GetValue("SteamPath") != null)
                {
                    string sp = ((string)r.GetValue("SteamPath")).Replace('/', '\\');
                    l.Add(Path.Combine(sp, "steamapps", "common", GAME_SUB));
                    string vdf = Path.Combine(sp, "steamapps", "libraryfolders.vdf");
                    if (File.Exists(vdf))
                        foreach (Match m in Regex.Matches(File.ReadAllText(vdf), "\"path\"\\s+\"([^\"]+)\""))
                            l.Add(Path.Combine(m.Groups[1].Value.Replace("\\\\", "\\"), "steamapps", "common", GAME_SUB));
                }
        }
        catch { }
        foreach (DriveInfo dr in DriveInfo.GetDrives())
            try
            {
                if (dr.DriveType != DriveType.Fixed || !dr.IsReady) continue;
                l.Add(dr.RootDirectory.FullName);                          // a plain DOS install (X:\TNOVA)
                foreach (string sub in new[] { "", "GOG Games", "Games", @"Program Files (x86)\GOG Galaxy\Games", @"Program Files\GOG Galaxy\Games",
                                               @"SteamLibrary\steamapps\common", @"Steam\steamapps\common", @"Program Files (x86)\Steam\steamapps\common",
                                               "Program Files (x86)", "Program Files" })
                {
                    string at = Path.Combine(dr.RootDirectory.FullName, sub);
                    if (Directory.Exists(at)) l.AddRange(Directory.GetDirectories(at, "*Terra*Nova*"));
                }
            }
            catch { }
        foreach (string d in Cfg("game_dirs").Split('|'))
            if (d.Trim() != "") l.Add(d);
        return l;
    }

    static void ShowGame()
    {
        gameLine.Dir = gameLine2.Dir = Game();
        gameLine.GogOld = gameLine2.GogOld = gameLine.Dir == null && OldGog() != null;
        gameLine.Invalidate(); gameLine2.Invalidate();
        if (!loading) MusicUi();                              // (a ROM dump kept in that game's folder)
        LegacyUi();                                           // (an earlier beta's editor changed that game: Maps page)
        if (!loading) CdCard();                               // (a game installed from a CD: its card at once)
    }

    // Change (and a click on the folder's line): every Terra Nova found on the PC, looked for again each time, the
    // one in use picked; the last line takes any other folder
    static void GamesMenu(Control line)
    {
        if (busy) return;
        List<string> l = Installs();
        string g = Game();
        if (g != null && !l.Exists(x => string.Equals(x, g, StringComparison.OrdinalIgnoreCase))) l.Insert(0, g);
        l.Add("");
        l.Add(CD_ITEM);                                       // (a copy made from the player's own CD: CdHelpOpen)
        Popup(line, S(MW - 36), l, l.FindIndex(x => string.Equals(x, g, StringComparison.OrdinalIgnoreCase)), 26, 12, DrawGame, delegate(int i) {
            if (l[i] == "") { PickGame(); return; }
            if (l[i] == CD_ITEM) { CdHelpOpen(); return; }
            if (string.Equals(l[i], Cfg("game_dir"), StringComparison.OrdinalIgnoreCase) && gameLine.Dir != null) return;
            Set("game_dir", l[i]); SaveCfg(); FillMissions(); ShowGame(); RefreshUi();
            Log("game: " + l[i]);
        });
    }

    const string CD_ITEM = "|cd";
    // an install: GOG / STEAM on green, then its folder
    static void DrawGame(object s, DrawItemEventArgs e)
    {
        bool sel = (e.State & DrawItemState.Selected) != 0;
        using (Brush b = new SolidBrush(sel ? Color.FromArgb(30, 62, 56) : CButton)) e.Graphics.FillRectangle(b, e.Bounds);
        if (e.Index < 0) return;
        string d = (string)((ListBox)s).Items[e.Index];
        int x = e.Bounds.X + S(7);
        if (d != "" && d != CD_ITEM)
        {
            GraphicsState st = e.Graphics.Save();             // (the badge is drawn as on the pages: sizes as at 100 %)
            e.Graphics.ScaleTransform(K, K);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            x = S(GameLine.Badge(e.Graphics, d, x / K, (e.Bounds.Y + e.Bounds.Height / 2f) / K) + 8);
            e.Graphics.Restore(st);
        }
        // (the folder shortened here, "...\" in its middle, its last name kept: Windows' own path ellipsis let a long
        // one run past the list's edge at 150 %)
        Rectangle r = new Rectangle(x, e.Bounds.Y, e.Bounds.Right - x - S(8), e.Bounds.Height);
        TextFormatFlags tf = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix;
        TextRenderer.DrawText(e.Graphics, d == "" ? "Another folder… (the one that contains TNOVA)" : d == CD_ITEM ? "Set up a copy from your own CD…" : FitPath(e.Graphics, d, FBody, r.Width, tf), FBody,
            r, d == "" || d == CD_ITEM ? CSoft : sel ? Color.White : CText, tf | TextFormatFlags.EndEllipsis);
    }

    static string FitPath(IDeviceContext g, string path, Font f, int width, TextFormatFlags tf)
    {
        Func<string, bool> fits = t => TextRenderer.MeasureText(g, t, f, new Size(int.MaxValue, 100), tf).Width <= width;
        if (fits(path)) return path;
        int cut = path.LastIndexOf('\\');
        string tail = cut > 0 ? path.Substring(cut) : "";
        for (int a = (cut > 0 ? cut : path.Length) - 1; a >= 3; a--)
        {
            string t = path.Substring(0, a).TrimEnd('\\', ' ') + "…" + tail;
            if (fits(t)) return t;
        }
        return path;                                              // (then cut at its end: EndEllipsis)
    }

    // (true: the folder is a game installed from a CD, and Set up a CD copy was opened on it)
    static bool PickGame()
    {
        using (FolderBrowserDialog d = new FolderBrowserDialog())
        {
            d.Description = "Pick the Terra Nova folder (the one that contains TNOVA)";
            if (d.ShowDialog(form) != DialogResult.OK) return false;
            string p = d.SelectedPath;
            if (!IsGame(p) && IsGame(Path.GetDirectoryName(p) ?? "")) p = Path.GetDirectoryName(p);
            if (!IsGame(p))
            {
                bool old = IsOldGog(p) || IsOldGog(Path.GetDirectoryName(p) ?? "");
                MessageBox.Show(form, old ? OLD_GOG : "That folder has no TNOVA\\DATA\\RESMISS.RES: pick the folder that contains TNOVA.", TITLE);
                return false;
            }
            if (!Installs().Exists(x => string.Equals(x, p, StringComparison.OrdinalIgnoreCase)))
                Set("game_dirs", (Cfg("game_dirs") + "|" + p).Trim('|'));          // kept in the list
            Set("game_dir", p); SaveCfg(); ShowGame(); FillMissions(); RefreshUi();
        }
        if (!CdInstall(Game())) return false;
        Log("game: installed from a CD, Set up a CD copy opened");
        CdHelpOpen();                                         // (step 1 taken from it)
        return true;
    }

    // the first HOST A GAME / JOIN A FRIEND of this install: what to expect of the co-op, once (coop_warned)
    static bool CoopWarned()
    {
        if (Cfg("coop_warned") == "1") return true;
        if (MessageBox.Show(form, "Co-op is experimental." + Environment.NewLine + Environment.NewLine +
                "Two players, over Steam. Few people have tested it so far: expect rough edges (aim, sound, things out of step)." + Environment.NewLine + Environment.NewLine +
                "If something goes wrong, both players click \"Report a bug\" (Settings) and say which mission it was." + Environment.NewLine + Environment.NewLine +
                "This message is shown once.", TITLE, MessageBoxButtons.OKCancel, MessageBoxIcon.Information) != DialogResult.OK) return false;
        Set("coop_warned", "1"); SaveCfg();
        return true;
    }

    static bool Ask(string q)
    {
        bool yes = false;
        Action a = delegate { yes = MessageBox.Show(form, q, TITLE, MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes; };
        if (form.InvokeRequired) form.Invoke(a); else a();
        return yes;
    }

    // ---- what a run is doing, for PLAY (PREPARING, then STOP once a window of its own is up), the co-op tiles, MAP
    // VIEWER and the line under PLAY. Changed by SetPhase only (Background sets Preparing and Idle itself). Display
    // only: nothing decides on it but BusyClick's question
    enum Phase { Idle, Preparing, Downloading, Building, Starting, GameUp }
    static volatile Phase phase;
    static volatile int stepNow = -1;                         // the part being installed: 0 Uplink, 1 Godot, 2 TN+, 3 Python (-1: none)
    static volatile string upLine;                            // the line under PLAY once up, when no game runs (a demo's video, the film benchmark)
    static DateTime startClick;                               // (when the run began: a double click's second click is not a STOP)
    static bool needInstall, uplinkMissing, noUpd;            // (read by RefreshUi: the timer does not touch the disk)
    static LedLine playLine;
    static System.Windows.Forms.Timer uxTimer;
    // the install panel (above PLAY, or the tiles of the mode): shown once a run downloads or builds something
    static volatile bool installSeen;                         // (this run has downloaded or built something)
    static bool[] stepHave = new bool[4];                     // the parts there when the run began (ticked in the panel)
    static volatile string panelNote;                         // "Connection dropped: trying again (1 of 3)...", until bytes come again
    static long dlGot, dlTotal;                               // Download's bytes so far and in all (-1: not said), read with Interlocked
    static volatile bool dlActive;                            // (Download is receiving: its bytes are known)
    static volatile int fetchState;                           // since the last "Downloading" line: 0 nothing yet, 1 receiving, 2 received (unpacking)
    static volatile int lastPct;                              // the last Progress: the thin line at the foot shows while it is above 0
    static InstallPanel installPanel;
    // shown or not, by their own flags: Visible reads false while their page is hidden (see LayFail)
    static bool panelOn, failOn, playLineOn = true;

    static void SetPhase(Phase p)
    {
        if (p == Phase.Downloading || p == Phase.Building) installSeen = true;
        if (phase == p) return;
        phase = p;
        Ui(ButtonsUi);
    }

    // the lines said while a run gets ready tell what it does: "Downloading Godot..." (Install, the release path's
    // StageTree, UpdPrepWait), "Building Terra Nova Plus..." (UpdBuildTnp), "Building the new launcher..."
    static void UxStatus(string s)
    {
        Phase p = phase;
        if (!busy || (p != Phase.Preparing && p != Phase.Downloading && p != Phase.Building)) return;
        if (s.StartsWith("Downloading ")) { stepNow = StepNo(s, stepNow); fetchState = 0; panelNote = null; SetPhase(Phase.Downloading); }
        else if (s.StartsWith("Building ")) { stepNow = StepNo(s, stepNow); fetchState = 0; panelNote = null; SetPhase(Phase.Building); }
        else if (s.StartsWith("Connection dropped")) panelNote = s;
    }

    static int StepNo(string s, int keep)
    {
        if (s.Contains("Godot")) return 1;
        if (s.Contains("Terra Nova Plus")) return 2;
        if (s.Contains("Python")) return 3;
        if (s.Contains("Uplink") || s.Contains("launcher")) return 0;
        return keep;
    }

    // PLAY, HOST, JOIN or MAP VIEWER clicked while something runs: STOP, as before. Not the second click of a double
    // click, and asked first while a download or a build would be thrown away
    static void BusyClick()
    {
        if ((DateTime.Now - startClick).TotalMilliseconds < 800) return;
        Phase p = phase;
        if (p == Phase.Downloading && !Ask("Stop the download? It will start again next time.")) return;
        if (p == Phase.Building && !Ask(stepNow == 2 ? "Stop building Terra Nova Plus? It will start again next time." : "Stop the install? It will start again next time.")) return;
        if (!busy) return;                                    // (it ended while the question was open)
        StopNow();
    }

    static string PlayLabel()
    {
        return needInstall ? "INSTALL" : updOffered != null && !noUpd ? "UPDATE + PLAY" : "PLAY";
    }

    // the line under PLAY: what it is doing, else what a click would do
    static string PlayLineText(out Color led)
    {
        Mode? r = running;
        led = CAmber;
        if (busy)
            switch (phase)
            {
                case Phase.Downloading:
                case Phase.Building:
                    int now = stepNow, of = StepsOf(r, now);
                    return now >= 0 && now < of ? "Installing: step " + (now + 1) + " of " + of + "." : "Installing...";
                case Phase.Starting:
                    return r == Mode.Maps ? "Opening the map viewer..." : r == Mode.Join ? "Opening Uplink..." : "Starting the game...";
                case Phase.GameUp:
                    led = CGreen;
                    string up = upLine;
                    if (up != null) return up;
                    return r == Mode.Join ? "Uplink is open." : r == Mode.Maps ? "Map viewer open." : "In game. STOP closes the game and Uplink.";
                default:
                    return "Getting things ready...";
            }
        if (gameLine.Dir == null)
        {
            led = CRed;
            return "PLAY needs the game first.";               // (the line at the top says what to do)
        }
        if (noUpd) { led = CLedOff; return "Updates are off in this folder."; }
        if (uplinkMissing) return "First start: downloads about 300 MB once.";
        if (needInstall) return "A few parts are missing: INSTALL downloads them.";
        RelChan t = updOffered;
        if (t != null) return "Update ready: Uplink " + t.V.Full + ", installed before the game starts.";
        led = CGreen;
        return "Ready.";
    }

    // every 250 ms: the line under PLAY, and PLAY's label (an update found by a background check shows no other way)
    static void UxTick()
    {
        if (loading || playBtn == null || playLine == null || form == null || !form.Visible) return;
        string lab = PlayLabel();
        if (playBtn.Text != lab) { playBtn.Text = lab; playBtn.Invalidate(); }
        Color led;
        string t = PlayLineText(out led);
        if (playLine.Text != t || playLine.On != led) { playLine.Text = t; playLine.On = led; playLine.Invalidate(); }
        PanelTick();
        bool show = !(failOn && failCard.Parent == pages[0]) &&            // (the card says it then)
            !(panelOn && installPanel.Parent == pages[0]);                  // (and the install panel, right above it)
        if (playLineOn != show) { playLineOn = show; playLine.Visible = show; }
        CopiesTick();
    }

    // ---- the install panel: which step, its size and time left, the steps of the mode ticked as they are done.
    // Download (Godot, Python, the wheels, the heads path's zips) gives its bytes; the release path's downloads
    // (UFetch, RELEASE CHANNELS) only their .part file, so they show the MB received
    static readonly List<long[]> dlSamples = new List<long[]>();   // (ms, bytes) of the last seconds: the speed
    static int dlTicks;                                        // (a tick count: the time left is said once a second)
    static string dlLeft = "";

    // the steps of the mode: a guest and the map viewer 2 (Uplink, Godot), else 4. An update of the release path may
    // bring TN+ to a guest: 4 then. The panel and the line under PLAY count the same
    static int StepsOf(Mode? r, int now)
    {
        int of = r == Mode.Join || r == Mode.Maps ? 2 : 4;
        return now >= of ? 4 : of;
    }

    static string StepName(int i, Mode? m)
    {
        switch (i)
        {
            case 0: return "Uplink";
            case 1: return "Godot " + GODOT_VER;
            case 2: return m == Mode.Host ? "Terra Nova Plus's co-op build" : "Terra Nova Plus";
            case 3: return "Python";
        }
        return "";
    }

    // 4.2 MB, 41 MB
    static string Mb(long b)
    {
        double v = b / 1048576.0;
        return v < 10 ? v.ToString("0.0", CultureInfo.InvariantCulture) : Math.Floor(v).ToString("0", CultureInfo.InvariantCulture);
    }

    static string LeftText(double s)
    {
        if (s < 60)
        {
            int n = (int)Math.Ceiling(Math.Max(1, s));
            if (n > 10) n = (n + 4) / 5 * 5;
            return n >= 60 ? "about 1 min left" : "about " + n + " s left";
        }
        return "about " + (int)Math.Ceiling(s / 60) + " min left";
    }

    // the newest .part of the release path's downloads (UpdDir\s-<ref>.zip.part), written in the last seconds; else -1
    static long PartBytes()
    {
        try
        {
            if (!Directory.Exists(UpdDir)) return -1;
            FileInfo best = null;
            foreach (string f in Directory.GetFiles(UpdDir, "*.part"))
            {
                FileInfo i = new FileInfo(f);
                if (best == null || i.LastWriteTimeUtc > best.LastWriteTimeUtc) best = i;
            }
            if (best == null || (DateTime.UtcNow - best.LastWriteTimeUtc).TotalSeconds > 15) return -1;
            return best.Length;
        }
        catch { return -1; }
    }

    static void PanelTick()
    {
        if (installPanel == null) return;
        Mode? r = running;
        Phase p = phase;
        int pg = PageOf(r);
        bool show = busy && installSeen && (p == Phase.Preparing || p == Phase.Downloading || p == Phase.Building) &&
            !(failOn && failCard.Parent == pages[pg]);
        if (show && installPanel.Parent != pages[pg])
        {
            if (installPanel.Parent != null) installPanel.Parent.Controls.Remove(installPanel);
            pages[pg].Controls.Add(installPanel);
            installPanel.Bounds = new Rectangle(S(18), S(FAIL_Y[pg]), S(574), S(104));
        }
        if (panelOn != show)
        {
            panelOn = show;
            installPanel.Visible = show;
            if (show) installPanel.BringToFront();
            else { dlSamples.Clear(); dlLeft = ""; }
            BarUi();
        }
        if (!show) { installPanel.Anim(); return; }

        int now = stepNow, of = StepsOf(r, now);
        string l1 = now >= 0 && now < of ? "Step " + (now + 1) + " of " + of + " · " + StepName(now, r) : "Installing...";

        long bytes = -1, total = -1;
        int fs = fetchState;
        if (dlActive) { bytes = Interlocked.Read(ref dlGot); total = Interlocked.Read(ref dlTotal); }
        else if (fs == 1) bytes = PartBytes();
        float frac = -1;
        string l2;
        if (p == Phase.Building) l2 = "Building on your PC...";
        else if (p == Phase.Preparing) l2 = "Getting things ready...";
        else if (dlActive || fs == 1)
        {
            if (bytes < 0) l2 = "Connecting...";
            else if (total > 0)
            {
                long ms = Environment.TickCount & 0x7fffffff;
                if (dlSamples.Count > 0 && (bytes < dlSamples[dlSamples.Count - 1][1] || ms < dlSamples[dlSamples.Count - 1][0])) { dlSamples.Clear(); dlLeft = ""; }
                dlSamples.Add(new[] { ms, bytes });
                while (dlSamples.Count > 2 && ms - dlSamples[0][0] > 8000) dlSamples.RemoveAt(0);
                double span = (ms - dlSamples[0][0]) / 1000.0, speed = span > 0 ? (bytes - dlSamples[0][1]) / span : 0;
                if (++dlTicks % 4 == 0 || dlLeft == "")       // (said again once a second: no flicker)
                    dlLeft = span >= 3 && speed > 0 ? " · " + LeftText((total - bytes) / speed) : "";
                l2 = Mb(bytes) + " / " + Mb(total) + " MB" + dlLeft;
                frac = Math.Min(1f, bytes / (float)total);
            }
            else l2 = Mb(bytes) + " MB received";
        }
        else if (fs == 2) l2 = "Unpacking and checking...";
        else l2 = "Connecting...";
        string note = panelNote;
        if (note != null) l2 = note;
        if (total <= 0) { dlSamples.Clear(); dlLeft = ""; }

        string[] names = new string[of];
        for (int i = 0; i < of; i++) names[i] = i == 2 ? "Terra Nova Plus" : StepName(i, r);
        installPanel.Set(l1, l2, frac, names, now, stepHave);
    }

    // the thin line at the foot of the window: not under the install panel, which says the same
    static void BarUi()
    {
        if (bar == null) return;
        bool v = lastPct > 0 && !(panelOn && installPanel.Parent == pages[pageNow]);
        if (bar.Visible != v) bar.Visible = v;
    }

    static void Background(Action a)
    {
        if (busy) return;
        busy = true; stopping = false;
        phase = Phase.Preparing; stepNow = -1; upLine = null;
        installSeen = false; panelNote = null; fetchState = 0;
        gameCrashed = uplinkCrashed = viewerCrashed = false;
        startClick = DateTime.Now;
        Mode? m = running;                                    // (what was started: the card's page; Retry only after a Start)
        stepHave = new[] { File.Exists(Path.Combine(UplinkDir, "project.godot")), File.Exists(GodotExe),
                           File.Exists(m == Mode.Host ? TnpCoopExe : TnpExe), File.Exists(PythonExe) };   // (what the panel ticks from the start)
        bool again = fromStart;
        fromStart = false;
        stepSaid = null;
        FailHide();
        RefreshUi();
        new Thread(delegate () {
            try { a(); }
            catch (Exception e)
            {
                if (stopping) { Status("Stopped.", CText); Log("start cut by STOP (" + e.Message + ")"); }
                else { Log(e.ToString()); FailShow(FailOf(e, m), m, again); }
            }
            phase = Phase.Idle;
            busy = false;
            running = null;
            Progress(0);
            if (pendingBench) { pendingBench = false; Ui(delegate { RefreshUi(); BenchRun(); }); }
            else Ui(RefreshUi);
        }) { IsBackground = true }.Start();
    }

    // what a failed start says, in one line (the map viewer's mission line). After STOP any failure is STOP's doing
    // (Windows refuses to start a program that STOP closed while it was being started: "access denied")
    static string FailText(Exception e, bool byStop)
    {
        if (byStop) return "Stopped.";
        FailInfo f = FailOf(e, running);
        return f.Title + ". " + f.Cause;
    }

    // ---- a failed start (or install, repair, update) said in plain words on a card: what failed, the likely cause,
    // and what to do (Retry, Show the log, Report a bug, Repair...). The exception itself goes to the log only.
    // The card lies on the page of what was started (Play, Co-op, Maps), above its buttons
    class FailInfo { public string Kind, Title, Cause; }
    static Surface failCard;
    static Link failX;
    static Btn failRetry, failLog, failReport, failRepair, failReadme, failCd;
    static string failTitle = "", failCause = "";
    static Mode? failMode;                                    // what Retry starts again (null: no Retry)
    static bool fromStart;                                    // (set by Start just before its Background)
    static volatile string stepSaid;                          // what the last "Downloading ..." line named

    // "Downloading Godot 4.7 (about 90 MB, once)..." -> "Godot 4.7"
    static string StepOf(string s)
    {
        s = s.Substring(12);
        if (s.StartsWith("and building ")) s = s.Substring(13);
        int i = s.IndexOf(" ("); if (i > 0) s = s.Substring(0, i);
        i = s.IndexOf("..."); if (i > 0) s = s.Substring(0, i);
        return s.Trim();
    }

    // a message written for the player, as a sentence: its first letter up, a full stop at its end
    static string Sentence(string s)
    {
        s = (s ?? "").Trim();
        if (s == "") return s;
        s = char.ToUpperInvariant(s[0]) + s.Substring(1);
        return s.EndsWith(".") || s.EndsWith("!") || s.EndsWith("?") ? s : s + ".";
    }

    static FailInfo Fail(string kind, string title, string cause) { return new FailInfo { Kind = kind, Title = title, Cause = cause }; }

    static FailInfo FailOf(Exception e, Mode? mode)
    {
        string m = e.Message ?? "", l = m.ToLowerInvariant();
        System.ComponentModel.Win32Exception w = e as System.ComponentModel.Win32Exception;
        int wc = w != null ? w.NativeErrorCode : 0, h = e.HResult & 0xFFFF;
        WebException we = e as WebException;
        HttpWebResponse wr = we != null ? we.Response as HttpWebResponse : null;
        int code = wr != null ? (int)wr.StatusCode : 0;
        bool first = !File.Exists(Path.Combine(UplinkDir, "project.godot"));
        string go = mode == Mode.Host ? "HOST A GAME" : mode == Mode.Join ? "JOIN A FRIEND" : mode == Mode.Maps ? "MAP VIEWER" : "PLAY";
        if (m == ReadOnlyText() || l.Contains("read-only for you") || (e is UnauthorizedAccessException && !FolderWritable()))
            return Fail("readonly", "Uplink can't write to its folder", "Move the Terra Nova Uplink folder to one of yours (Documents, for example) and start it from there.");
        if (DiskFull(e) || m == DiskText())
            return Fail("disk", "Not enough disk space", "Free some space on the drive of the Terra Nova Uplink folder, then try again.");
        if ((e is IOException && (h == 0x20 || h == 0x21)) || e is UnauthorizedAccessException)   // (sharing / lock violation; denied in a folder we can write to: a file held)
            return Fail("inuse", "A file of Uplink is in use", "Close the game and Uplink, wait a moment (an antivirus scan can hold files), then try again.");
        if (e is PathTooLongException || l.Contains("path is too long"))
            return Fail("path", "The folder's path is too long", "Move the Terra Nova Uplink folder higher up (C:\\Games, for example), then try again.");
        if (l.Contains("github's limit") || code == 403 || code == 429)
            return Fail("limit", "GitHub is limiting downloads for now", "Wait a few minutes, then try again.");
        if (l.Contains("antivirus") || wc == 5 || wc == 225 || wc == 226)
            return Fail("antivirus", l.Contains("antivirus") ? "An antivirus took a part of Uplink away" : "Windows refused to start a part of Uplink",
                "Often the antivirus: allow the Terra Nova Uplink folder in it, then try again. Repair downloads that part again.");
        if (e is FileNotFoundException || e is DirectoryNotFoundException || wc == 2 || wc == 3)
            return Fail("missing", "A part of Uplink is missing", "Maybe the antivirus removed it. Repair downloads it again.");
        if (l.Contains("updates are off here"))
        {
            int i = m.IndexOf(" ("), j = m.IndexOf(" is not in this folder");
            string what = j > 0 ? m.Substring(0, i > 0 && i < j ? i : j) : "A part of Uplink";
            return Fail("updoff", what + " is missing", "Updates are off in this folder (no_update.txt), so it can't be downloaded.");
        }
        if (l.Contains("didn't build") || l.Contains("build.bat"))
            return Fail("build", l.Contains("launcher") ? "The new launcher could not be built" : "Terra Nova Plus could not be built",
                "Windows' C# compiler stopped on an error. Repair tries again; the log has the details.");
        if (l.Contains("embedded python") || l.Contains("no wheel"))
            return Fail("python", "Python could not be set up", "Repair downloads it again. If that fails too, report a bug.");
        if (l.Contains("sha-256") || l.Contains("is damaged") || e is InvalidDataException)
            return Fail("damaged", "A download was damaged", "Nothing was installed. Try again: it will be downloaded again.");
        if (l.Contains("another uplink launcher is installing"))
            return Fail("locked", "Another Uplink launcher is installing", "Wait until it is done, or close it, then try again.");
        if (we != null || e is UpdNetError || e is System.Net.Sockets.SocketException || (e is IOException && e.InnerException is System.Net.Sockets.SocketException) ||
            l.Contains("can't be checked") || l.Contains("the download failed") || l.Contains("not reachable") || l.Contains("timeout") ||
            l.Contains("timed out") || l.Contains("the download was cut") || l.Contains("remote name"))
        {
            if (first) return Fail("offline", "No internet, and Uplink is not installed yet", "Uplink needs the internet once, to download about 300 MB. Connect, then press " + go + ".");
            string step = stepSaid;
            if (string.IsNullOrEmpty(step)) step = l.Contains("terra nova plus") ? "Terra Nova Plus" : "A part of Uplink";
            return Fail("net", step + " could not be downloaded", "The connection dropped or the server did not answer. Check your connection, then try again.");
        }
        if (playError != "" && m == playError)                 // (live\mission_play.py's own words: why the mission did not start)
            return Fail("mission", "The mission could not be started", Sentence(m));
        if (mode == null)                                      // (an update, a roll back: their messages are written for the player)
            return Fail("other", "That didn't work", Sentence(m));
        return Fail("other", "Uplink could not start", "The log says what went wrong (Show the log). Report a bug makes a zip to send on Discord.");
    }

    // Uplink's folders take a new file (a test file, made and deleted). False only when Windows says no: "access
    // denied" in a folder that takes files is a file held (an antivirus scan, the game), not a read-only folder
    static bool FolderWritable()
    {
        foreach (string d in new[] { Root, Comp })
            try
            {
                if (!Directory.Exists(d)) continue;
                string t = Path.Combine(d, ".write-test-" + Process.GetCurrentProcess().Id);
                File.WriteAllText(t, "x");
                File.Delete(t);
            }
            catch (UnauthorizedAccessException) { return false; }
            catch { }
        return true;
    }

    static int PageOf(Mode? m) { return m == Mode.Host || m == Mode.Join ? 1 : m == Mode.Maps ? 2 : 0; }
    static readonly int[] FAIL_Y = { 286, 250, 222 };          // the card's top on Play, Co-op, Maps (above their buttons)

    static void BuildFail()
    {
        const int W = 574, H = 104;
        failCard = new Surface { Location = new Point(18, FAIL_Y[0]), Size = new Size(W, H), Visible = false };
        failCard.Look = delegate(Graphics g) {
            using (GraphicsPath p = Round(new RectangleF(0.5f, 0.5f, W - 1, H - 1), 6))
            {
                using (Brush b = new SolidBrush(Color.FromArgb(232, 8, 17, 15))) g.FillPath(b, p);
                GraphicsState st = g.Save();
                g.SetClip(p);
                using (Brush b = new SolidBrush(CRed)) g.FillRectangle(b, 0, 0, 3, H);
                g.Restore(st);
                using (Pen l = new Pen(Color.FromArgb(200, CRed))) g.DrawPath(l, p);
            }
            StrIn(g, failTitle, F14s, Color.White, new RectangleF(16, 9, W - 16 - 34, 22), TFLeft);
            StrIn(g, failCause, F12, CSoft, new RectangleF(16, 33, W - 32, 34), TFWrap | TextFormatFlags.TextBoxControl | TextFormatFlags.EndEllipsis);
        };
        failX = new Link { Text = "×", F = F12, Ink = CDim, Location = new Point(W - 28, 8), Size = new Size(18, 18) };
        failX.Click += delegate { FailHide(); };
        failCard.Controls.Add(failX);
        failRetry = Key(failCard, 16, 68, 96, 26, "Retry");
        failRetry.Fill = COrange; failRetry.Line = COrange; failRetry.Ink = Color.FromArgb(30, 14, 0);
        failRetry.Click += delegate { if (busy || failMode == null) return; Mode r = failMode.Value; FailHide(); Start(r); };
        failLog = Key(failCard, 16, 68, 108, 26, "Show the log");
        failLog.Click += delegate { if (!logBox.Visible) ToggleLog(); else { logBox.SelectionStart = logBox.TextLength; logBox.ScrollToCaret(); } };
        failReport = Key(failCard, 16, 68, 108, 26, "Report a bug");
        failReport.Click += delegate { ReportAsk(); };
        failRepair = Key(failCard, 16, 68, 88, 26, "Repair...");
        failRepair.Click += delegate { Repair(); };
        failReadme = Key(failCard, 16, 68, 88, 26, "README");
        failReadme.Click += delegate { Open("https://github.com/" + UPLINK_REPO + "#quick-start"); };
        failCd = Key(failCard, 16, 68, 150, 26, "Set up a CD copy...");   // (the game's copy: one made from the player's own CD)
        failCd.Click += delegate { CdHelpOpen(); };
    }

    // the buttons this failure needs, side by side from the left
    static void LayFail(FailInfo f)
    {
        bool repair = f.Kind == "antivirus" || f.Kind == "missing" || f.Kind == "build" || f.Kind == "python";
        bool copy = f.Kind == "nodosbox" || f.Kind == "noexe";   // (the game's copy: nothing to report, the README says more)
        Btn[] all = { failRetry, failLog, failReport, failRepair, failReadme, failCd };
        bool cd = copy && CdStore(Game()) == null;            // (Set up a CD copy: never for a Steam or GOG copy)
        bool[] on = { failMode != null, true, !copy, repair, copy, cd };  // (not read back from Visible: false while the card is hidden)
        bool crash = f.Kind == "crash" || f.Kind == "crashstart" || f.Kind == "uplinkcrash" || f.Kind == "viewercrash";
        failRetry.Text = !crash ? "Retry" : failMode == Mode.Play ? "Play again" : failMode == Mode.Host ? "Host again" : "Start again";
        int x = 16;
        for (int i = 0; i < all.Length; i++)
        {
            all[i].Visible = on[i];
            if (!on[i]) continue;
            all[i].Left = S(x);
            x += (int)Math.Round(all[i].Width / K) + 8;
        }
    }

    // said: in the log, as the last red line (statusRed), to the map viewer's mission line; then the card, on the page
    // of what failed. A toast only when another page is shown (on that page the card says it)
    static void FailShow(FailInfo f, Mode? m, bool again, bool quiet = false)
    {
        string line = f.Title + ". " + f.Cause;
        if (!quiet)
        {
            statusRed = true;
            Log("== " + line);
            Remember(line, CRed);
            int pm = playing;
            if (pm > 0) PlayStatus(pm, line, CRed);
        }
        Ui(delegate {
            if (failCard == null) return;
            cdCard = quiet;
            failTitle = f.Title; failCause = f.Cause;
            failMode = again ? m : null;
            Surface pg = pages[PageOf(m)];
            if (failCard.Parent != pg)
            {
                if (failCard.Parent != null) failCard.Parent.Controls.Remove(failCard);
                pg.Controls.Add(failCard);
            }
            failCard.Bounds = new Rectangle(S(18), S(FAIL_Y[PageOf(m)]), S(574), S(104));
            LayFail(f);
            failCard.Dirty();
            failOn = true;
            failCard.Visible = true;
            failCard.BringToFront();
            if (toast != null && !quiet) { if (pageNow != PageOf(m)) toast.Say(line, CRed); else toast.Drop(); }
        });
    }

    static void FailHide() { Ui(delegate { if (failCard != null) { failOn = false; failCard.Visible = false; } }); }

    // a game installed from a CD, picked as the game: its card on the Play page at once (quiet: not a failure, no toast),
    // not only once PLAY has refused it. Another game picked: that card goes (a failure's card stays)
    static bool cdCard;
    static void CdCard()
    {
        string g = Game();
        if (!busy && CdInstall(g)) { if (!cdCard || !failOn) { Log("game: installed from a CD, no DOSBox from Steam or GOG: " + g); FailShow(NoStartInfo("nodosbox"), Mode.Play, false, true); } }
        else if (cdCard) { cdCard = false; FailHide(); }
    }

    // ---- the game or Uplink closed by itself: said only on evidence, never guessed. The bridge's lines when the game
    // went (live\tnre.py: DOSBox's own "ABORT" line, or its exit code 0x3 / 0xc0000409 / 0xc0000005: an error of the
    // game, a crash; 0 is its own exit, 1 killed), Godot's crash handler ("Program crashed", on stderr), or DOSBox's
    // stderr.txt in the game's _DOSBOX folder written during this start with an ABORT in it. No evidence: the old
    // words ("The game was closed.", "Uplink was closed..."). An "Illegal read" alone is not taken: DOSBox can say it
    // and go on
    static volatile bool gameCrashed, uplinkCrashed, viewerCrashed;   // (viewer: the map viewer's own Godot)
    static volatile int lastLineAt;                           // (Environment.TickCount of the last line read from a program)
    static readonly Regex GAME_END = new Regex(@"the game was closed \(DOSBox pid \d+ ended, exit code (0x[0-9a-fA-F]+)\)");

    static void CrashScan(string tag, string l)
    {
        if (l == null) return;
        if (l.Contains("DOSBox said: ") && l.Contains("ABORT")) gameCrashed = true;
        Match m = GAME_END.Match(l);
        if (m.Success)
        {
            string c = m.Groups[1].Value.ToLowerInvariant();
            if (c == "0x3" || c == "0xc0000409" || c == "0xc0000005") gameCrashed = true;
        }
        if (l.Contains("Program crashed"))
        {   // (the map viewer's Godot is started from here: tag Godot; Uplink in a game is the bridge's: tag python)
            if (tag == "Godot") viewerCrashed = true; else uplinkCrashed = true;
        }
    }

    // the last lines of a program that just ended may still be on their way (read on another thread): a moment for them
    static void LinesSettle()
    {
        int t0 = Environment.TickCount;
        while (Environment.TickCount - lastLineAt < 300 && Environment.TickCount - t0 < 1500) Thread.Sleep(50);
    }

    // DOSBox's stderr.txt (Terra Nova Plus starts it with -noconsole from the game's _DOSBOX folder, a file written anew at
    // each start): written since this start and in the last 120 s, with an ABORT line in its last 4 KB
    static bool DosboxAborted(DateTime since)
    {
        try
        {
            string g = Game();
            if (g == null) return false;
            string f = Path.Combine(g, "_DOSBOX", "stderr.txt");
            if (!File.Exists(f)) return false;
            DateTime w = File.GetLastWriteTime(f);
            if (w < since.AddSeconds(-2) || (DateTime.Now - w).TotalSeconds > 120) return false;
            using (FileStream s = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                int n = (int)Math.Min(4096, s.Length), got = 0;
                s.Seek(-n, SeekOrigin.End);
                byte[] b = new byte[n];
                while (got < n) { int r = s.Read(b, got, n - got); if (r <= 0) break; got += r; }
                return Encoding.UTF8.GetString(b, 0, got).Contains("ABORT");
            }
        }
        catch { return false; }
    }

    static FailInfo CrashInfo(string kind)
    {
        const string GAME = "DOSBox stopped on an error. Report a bug makes a zip with its last lines.",
                     OWN = "It stopped on an error. Report a bug makes a zip with its log.";
        if (kind == "crashstart") return Fail(kind, "The game closed during start-up", GAME);
        if (kind == "uplinkcrash") return Fail(kind, "Uplink closed by itself", OWN);
        if (kind == "viewercrash") return Fail(kind, "The map viewer closed by itself", OWN);
        return Fail("crash", "The game closed by itself", GAME);
    }

    // a crash card's "Play again": only for what PLAY or HOST started themselves (not a demo, not the editor's play)
    static bool CrashAgain(string sandbox) { return sandbox == null && demoRun == null && (running == Mode.Play || running == Mode.Host); }

    // ------------------------------------------------------------------ play / host / join / map viewer
    static void Start(Mode m)
    {
        if (busy) return;
        if (stopper != null && stopper.IsAlive) { Status("Still stopping: click again in a moment.", CAmber); return; }
        AdoptNow();                                          // (what Uplink's menu changed: before the options are given)
        SaveOptions();
        if (!EnsureGame()) return;
        if (gameLine.Dir == null) { FillMissions(); ShowGame(); RefreshUi(); }   // (found meanwhile: GOG switched to Beta)
        if (m == Mode.Host && !CanHost(Game()) && !FrenchMayHost(Game()))
        {   // a game the co-op code does not know (see CanHost): another install of the PC that it knows
            string en = Installs().Find(d => CanHost(d) && CanStart(d));   // (only a copy PLAY / HOST can start: CanStart)
            if (en == null)
            {
                string old = OldGog(), fr = FrenchHostHow(Game());
                MessageBox.Show(form, "Hosting needs the English version of the game (Steam's, or GOG's in English), and none was found. Add one with Change." +
                    (old != null ? "\r\n\r\n" + "GOG's build in " + old + " is the old 1.08. " + OLD_GOG_HOW : "") + (fr != null ? "\r\n\r\n" + fr : ""), TITLE);
                return;
            }
            Set("game_dir", en); SaveCfg(); ShowGame(); FillMissions(); RefreshUi();
            Log("hosting: the " + (IsEnglish(en) ? "English" : "French") + " game, " + en);
        }
        if (m == Mode.Host && NoUpdate && !TnpCoopReady()) return;   // (updates off: the TN+ co-op build that is there)
        sessionName = sessionPing = "";
        coopRun = m == Mode.Host || m == Mode.Join;
        running = m;
        fromStart = true;
        Background(delegate {
            if (m == Mode.Play || m == Mode.Host) Live(m == Mode.Host, 0);
            else if (m == Mode.Join) Join();
            else Maps();
        });
    }

    // PLAY and HOST A GAME: the game through TN+ (its co-op build to host), then the bridge, which opens Uplink live
    // playMission > 0 (the mission editor's "Play this mission", see Maps): the game is then taken into that mission,
    // on the editor's sandbox copy laid over the game (sandbox: its folder, see SandboxPlay)
    static void Live(bool host, int playMission, string sandbox = null)
    {
        gameCrashed = uplinkCrashed = false;                  // (the map viewer's plays: each its own)
        if (!CanStart(Game()))
        {   // (before anything is fetched or started: TN+ would refuse this folder)
            Log((host ? "HOST" : "PLAY") + ": not started, no _DOSBOX\\dosbox-staging.exe in " + Game());
            FailShow(NoStartInfo("nodosbox"), Uplink.running, false);
            return;
        }
        Status("Getting things ready...", CAmber);
        KeepCopies(Game(), 5000, host ? "HOST" : "PLAY");     // (before an update goes in, and START AT's save)
        Install(host ? Mode.Host : Mode.Play);
        if (host && !CanHost(Game()))
        {   // (the French game, and the co-op build just put in place by the updates does not know it)
            string fr = FrenchHostHow(Game());
            Log("HOST: not started, " + (fr ?? "the game is not one the co-op code knows"));
            Status("Not started: " + (fr ?? "hosting needs the English version of the game."), CRed);
            return;
        }
        if (phase != Phase.GameUp) SetPhase(Phase.Starting);  // (the map viewer's Play this mission: its window stays up)
        bool running;
        if (!Preflight(host, out running) || (host && !SteamUp())) return;
        if (sandbox == null && !host && Procs("Name = 'dosbox-staging.exe'").Exists(p => Mine(p) && p.Cmd.IndexOf("uplink_sandbox.conf", StringComparison.OrdinalIgnoreCase) >= 0))
        {   // a game left on the sandbox copy runs its edited files: Uplink would read the game's own
            if (!Ask("The game is running on the mission editor's copy. Close it and start it again on the game's own files?"))
            { Status("Close the game first.", CRed); return; }
            CloseOurGame();
            if (Procs("Name = 'dosbox-staging.exe'").Exists(p => Mine(p)))
            { Status("The game could not be closed: close it, then click PLAY again.", CRed); return; }
            List<Proc> his = Procs("Name = 'dosbox-staging.exe'").FindAll(PlayersGame);   // (as Preflight: the player's own is attached to)
            ownGame = false;
            running = his.Count > 0;
            attachPid = running ? his[0].Id : 0;
        }
        if (sandbox != null || demoRun != null)
        {   // the copy needs a game started from here, with it laid over the game: one of ours is closed first (asked).
            // Another DOSBox can't be: TN+ would only attach to it, and the mission would run on the game's own files
            List<Proc> dos = Procs("Name = 'dosbox-staging.exe'");
            if (dos.Exists(p => !Mine(p)))
            { Status("A game started outside Uplink is running (DOSBox): close it, then " + (demoRun != null ? "choose the demo again" : "click Play this mission again") + ".", CRed); return; }
            if (dos.Count > 0)
            {
                if (!Ask(demoRun != null ? "Close the game and start it again for the demo?" : "Close the game and start mission " + playMission + " on the mission editor's copy?")) return;
                CloseOurGame();
                if (Procs("Name = 'dosbox-staging.exe'").Count > 0)
                { Status("The game could not be closed: close it, then " + (demoRun != null ? "choose the demo again" : "click Play this mission again") + ".", CRed); return; }
            }
            running = false;
            attachPid = 0;
        }
        string dir = host ? TnpCoopDir : TnpDir, exe = host ? TnpCoopExe : TnpExe;
        wholeMenus = !running || (ownGame && WholeMenusIni(dir));   // (see Env)
        string load = null;
        int pick;
        if (playMission <= 0 && int.TryParse(Cfg("start_at"), out pick) && pick > 0)
        {
            if (!Cheats() && pick > Reached(Game()))
            { Status("START AT: you have not reached that mission yet (Cheats, in Settings, lists them all).", CRed); return; }
            load = MakeSave(Game(), pick - 1, host ? COOP_SAVE : PLAY_SAVE);
            if (load == null) return;
        }
        Process tnp = null;
        DateTime gameFrom = DateTime.Now;                     // (DOSBox's stderr.txt: only one written since then counts)
        if (!running)
        {
            if (!TnpKnowsExe(Game(), exe))
            {   // (TN+ would start the game without HD: Uplink could not draw it)
                Log((host ? "HOST" : "PLAY") + ": not started, " + Path.Combine(Game(), "TNOVA", "__FF.EXE") + " is not one " + exe + " knows");
                FailShow(NoStartInfo("noexe"), Uplink.running, false);
                return;
            }
            WriteTnpIni(dir, Game());
            if (host) SyncKeys();
            string conf = null;
            if (sandbox != null && (conf = SandboxPlay(playMission, sandbox)) == null) return;    // (said why)
            if (sandbox == null && demoRun != null && (conf = DemoPlay(demoRun)) == null) return;
            Status("Starting the game (Terra Nova Plus" + (host ? ", co-op build" : "") + (sandbox != null ? ", on the mission editor's copy" : "") + ")...", CAmber);
            if (host) Session("Starting the game...", CAmber);
            if (conf == null)
            {
                conf = Path.Combine(dir, host ? "coop_host.conf" : "uplink_live.conf");
                List<string> lines = new List<string> { "# Terra Nova Uplink: the game in a window behind Uplink's (Uplink draws it)" };
                lines.AddRange(LiveSdl());
                File.WriteAllLines(conf, lines);
            }
            PruneMstat(Game(), host);
            CoverShow();                                        // (the game's window and first screens: never seen)
            // (the game's window is never closed by an Alt + F4 that reaches it: the bridge sends it the player's keys
            // and the order wheel's F1 - F7, and an Alt pressed with them closed the game in the middle of a mission.
            // SDL reads this from the environment, which TN+ hands down to DOSBox)
            Dictionary<string, string> genv = new Dictionary<string, string>();
            genv["SDL_WINDOWS_NO_CLOSE_ON_ALT_F4"] = "1";
            gameFrom = DateTime.Now;
            tnp = Run(exe, "--launch --conf \"" + conf + "\"", dir, genv, false);
        }
        else Log("the game is already running: Uplink attaches to it (it needs TN+ Display HD 848x480)");
        // the bridge needs the game's code loaded: tried every few seconds until it stays up
        Status("Waiting for the game to load...", CAmber);
        Process bridge = null;
        DateTime t0 = DateTime.Now;
        while (!stopping)
        {
            if ((tnp == null || tnp.HasExited) && !GameOpen())
            {   // (a game run as administrator: not readable from here, not "closed")
                LinesSettle();
                if (gameCrashed || DosboxAborted(gameFrom)) FailShow(CrashInfo("crashstart"), Uplink.running, CrashAgain(sandbox));
                else
                {
                    bool admin = ElevatedGame();
                    Status(admin ? ADMIN_HINT : "The game was closed.", admin ? CRed : CText);
                }
                Session("No session.", CDim); return;
            }
            if ((DateTime.Now - t0).TotalMinutes > 5)
            {   // (a game on the sandbox copy is not left behind: a later PLAY would attach to it)
                if (sandbox != null && tnp != null) CloseOurGame();
                Status("The game didn't load in 5 minutes: see the log (Help > Show the log).", CRed); return;
            }
            Thread.Sleep(3000);
            if (stopping) break;
            bridge = Bridge(host, dir, sandbox);
            DateTime b0 = DateTime.Now;
            while (!stopping && !bridge.HasExited && (DateTime.Now - b0).TotalSeconds < 12) Thread.Sleep(250);
            if (!bridge.HasExited) break;
            if (bridge.ExitCode == 7)
            {   // (live_bridge.py: a game exe it has no addresses for, trying again changes nothing)
                bool closed = tnp != null && CloseOurGame();
                FailShow(NoStartInfo("noaddr", closed), Uplink.running, false);
                Session("No session.", CDim); return;
            }
            Log("bridge not ready yet (" + bridge.ExitCode + "), trying again");
        }
        if (stopping && !quitting && bridge != null && !bridge.HasExited)
        {   // STOP while the bridge was being started: STOP may have closed what it knew before this one came. (Not when
            // the launcher's window is closed in those seconds: the game goes on without it, live\said.py, and its
            // Uplink with no bridge would stay on a still picture)
            try { Log("closing the bridge started during STOP (" + bridge.Id + ")"); bridge.Kill(); bridge.WaitForExit(3000); } catch { }
        }
        if (stopping || bridge == null) return;
        SetPhase(Phase.GameUp);
        Process starter = null;
        if (playMission > 0)
        {   // a save of ours set on the mission, then the game's menus driven into it (live\mission_play.py)
            Status("Starting mission " + playMission + " in the game...", CAmber);
            Dictionary<string, string> penv = new Dictionary<string, string>();
            penv["PYTHONIOENCODING"] = "utf-8";
            Proc game = TheGame(dir);
            playError = "";
            starter = Run(PythonExe, "-u \"" + Path.Combine(UplinkDir, "live", "mission_play.py") + "\" --game \"" + Game() +
                "\" --mission " + playMission + " --start" + (game != null ? " --pid " + game.Id : "") + (sandbox != null ? SandboxArgs(sandbox) : demoRun != null ? DemoArgs(demoRun) : ""), UplinkDir, penv, true);
        }
        else if (host)
            Status(load != null ? "Uplink is open. In the game: Load Game, then \"" + load + "\". Invite your friend from Uplink's list (top right)." :
                "Uplink is open: invite your friend from its list (top right), go to Mission Outfitting, wait for READY.", CGreen);
        else
            Status(load != null ? "Uplink is open. In the game: Load Game, then \"" + load + "\"." :
                "Uplink is open: click in its window to take the mouse, Esc for Uplink's menu, " + ScanName(FreelookScan()) + " for the game's cursor, " + KeyName(OldKey()) +
                " for the old school look" + (SharpKey() != "" ? " (" + KeyName(SharpKey()) + ": finer pixels)." : "."), CGreen);
        int n = 0;
        bool again = false;
        while (!stopping && !bridge.HasExited)
        {
            Thread.Sleep(500);
            if (tnp != null && ++n % 4 == 0) KeepGameBehind();
            if (starter != null && starter.HasExited)
            {
                if (starter.ExitCode == 0)
                    Status(demoRun != null ? (demoRun.Mode == "rec" ? "Recording: play the mission, then STOP (or the game's Exit). Your game's folder is not changed." :
                        demoRun.Mode == "bench" ? "Benchmark running: hands off until the result shows." : "The demo is playing: you get the controls back when it ends.") :
                        "Mission " + playMission + (sandbox != null ? " started on the mission editor's copy (your game is not changed)." : " started.") + (playMission == 18 || playMission == 28 ?
                        " (In a mission of your own the game drops the player alone, in a standard suit.)" : ""), CGreen);
                else Status(playError != "" ? playError : "The mission could not be started: see the log (Help > Show the log).", CRed);
                starter = null;
            }
            if (sandbox != null && PlayAgain(sandbox)) { again = true; break; }
        }
        if (again)
        {   // Play this mission again: the game closed as STOP closes it (its window asked first), the bridge and its Uplink
            // end with it; Maps then takes the request, left in place, and starts the game afresh on the copy
            Status("Play this mission again: closing the game to start it with your changes...", CAmber);
            try { if (starter != null && !starter.HasExited) { starter.Kill(); starter.WaitForExit(3000); } } catch { }
            CloseOurGame();
            try { if (!bridge.WaitForExit(8000)) { Log("the bridge did not end with the game: closed"); bridge.Kill(); bridge.WaitForExit(3000); } } catch { }
            foreach (Proc p in Procs())
                if (IsLive(p) && Mine(p)) Kill(p.Id);
            TakeRequest();
            ClipsFinish();
            return;
        }
        bool bench = TakeRequest() == "bench" && !host && !coopRun && demoRun == null && sandbox == null;
        if (!stopping)
        {
            bool closed = tnp != null && CloseOurGame();
            LinesSettle();
            // (the bridge's evidence came before this launcher closed anything: it ends when the game goes. The file's,
            // only when the game is gone without being closed from here)
            bool crash = !bench && (gameCrashed || (!closed && !GameOpen() && DosboxAborted(gameFrom)));
            bool upCrash = !bench && !crash && uplinkCrashed;
            bool admin = !crash && !upCrash && !closed && !bench && !GameOpen() && ElevatedGame();
            if (crash || upCrash) FailShow(CrashInfo(crash ? "crash" : "uplinkcrash"), Uplink.running, CrashAgain(sandbox));
            else Status(bench ? "Closed: starting the benchmark..." : closed ? "Closed." : admin ? ADMIN_HINT :
                !GameOpen() ? "The game was closed." :
                "Uplink was closed. Click " + (host ? "HOST A GAME" : "PLAY") + " to open it again.", bench ? CAmber : admin ? CRed : CText);
            Session("No session.", CDim);
            if (bench) pendingBench = true;
        }
        if (!quitting) KeepCopies(Cfg("game_dir"), 3000, "after the game");
        ClipsFinish();
    }

    // the game's window tucked right behind Uplink's: out of sight, but not minimized (on the menus the bridge
    // photographs it, PrintWindow, which a minimized window can't give). Left alone while it is in front (the player
    // brought it up); put back behind when it comes up by itself
    static WRect lastUp;

    static void KeepGameBehind()
    {
        IntPtr up = IntPtr.Zero;
        foreach (Process g in Process.GetProcesses())
            try { if (g.ProcessName.StartsWith("Godot") && g.MainWindowHandle != IntPtr.Zero && Ours(g, UplinkDir)) { up = g.MainWindowHandle; break; } } catch { }
        if (up == IntPtr.Zero) return;
        WRect ur;
        if (!GetWindowRect(up, out ur)) return;
        bool still = ur.Left == lastUp.Left && ur.Top == lastUp.Top;   // not while Uplink is being dragged
        lastUp = ur;
        foreach (Process d in Process.GetProcessesByName("dosbox-staging"))
            try
            {
                d.Refresh();
                IntPtr h = d.MainWindowHandle;
                if (h == IntPtr.Zero || GetForegroundWindow() == h || !(Ours(d, TnpDir) || Ours(d, TnpCoopDir))) continue;
                WRect r;
                GetWindowRect(h, out r);
                bool iconic = IsIconic(h);
                if (iconic) ShowWindow(h, 4);                      // restored without taking the focus
                if (iconic || (still && (r.Left != ur.Left || r.Top != ur.Top)))
                {   // under Uplink's window, at its place: moved only once Uplink has stopped moving
                    SetWindowPos(h, up, ur.Left, ur.Top, 0, 0, 0x0001 | 0x0010);
                    Log("game window behind Uplink");
                }
            }
            catch { }
    }

    // only what this launcher started: its DOSBox (our conf, in tnplus\ or tnplus_coop\) and its Uplink (in uplink\).
    // Another DOSBox game or another Uplink open on the PC is left where it is. Looked up once per process
    static Dictionary<string, bool> ours = new Dictionary<string, bool>();

    static bool Ours(Process p, string dir)
    {
        bool b;
        string pk = ProcKey(p), key = pk + "|" + dir;
        if (ours.TryGetValue(key, out b)) return b;
        if (UnreadLately(pk)) return false;
        try
        {
            using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT CommandLine FROM Win32_Process WHERE ProcessId = " + p.Id))
                foreach (ManagementObject o in s.Get())
                {
                    string cl = (string)o["CommandLine"];
                    if (cl == null) { Elevated(p); return false; }           // (asked again UNREAD_MS later at most)
                    b = cl.IndexOf(dir + "\\", StringComparison.OrdinalIgnoreCase) >= 0;
                }
        }
        catch { return false; }
        return ours[key] = b;
    }

    // Windows gives no command line of a program run as administrator to a launcher that is not: such a DOSBox, TN+ or
    // Uplink cannot be told ours (kept behind, closed, found again). Said once per program in the log, not guessed. Not
    // kept for good (a program just started may not have it yet), but asked again UNREAD_MS later at most: another
    // program run as administrator (a Godot editor, another DOSBox game) no longer costs a WMI query at every look
    // (UplinkWindow every 100 ms, KeepGameBehind every 2 s)
    // A program younger than YOUNG_MS (its command line not written yet) is asked again UNREAD_YOUNG_MS later, and is not
    // said in the log: a brand-new Uplink window was found up to 5 s late. Kept by pid and start time (ProcKey).
    static HashSet<string> elevatedSaid = new HashSet<string>();
    static Dictionary<string, DateTime> unreadUntil = new Dictionary<string, DateTime>();
    const int UNREAD_MS = 5000, UNREAD_YOUNG_MS = 300, YOUNG_MS = 2000;
    const string ADMIN_HINT = "The game runs as administrator: start the launcher as administrator too, or remove the admin flag.";

    static bool UnreadLately(string key)
    {
        DateTime t;
        lock (unreadUntil) return unreadUntil.TryGetValue(key, out t) && DateTime.UtcNow < t;
    }

    static void Elevated(Process p)
    {
        string key = ProcKey(p);
        DateTime start = StartUtc(p.Id);
        bool young = start != DateTime.MinValue && (DateTime.UtcNow - start).TotalMilliseconds < YOUNG_MS;
        lock (unreadUntil) unreadUntil[key] = DateTime.UtcNow.AddMilliseconds(young ? UNREAD_YOUNG_MS : UNREAD_MS);
        if (young) return;
        string n = "?";
        try { n = p.ProcessName; } catch { }
        lock (elevatedSaid) if (!elevatedSaid.Add(key)) return;
        Log(n + " pid " + p.Id + ": its command line can't be read (run as administrator?). If it is the game or Uplink: start Steam, the game and Uplink the same way");
        // the game's own programs (not a Godot: the player's own editor may run as administrator): said on the status line,
        // only when no game of ours is open (another DOSBox game run as administrator is not the player's Terra Nova)
        if (busy && (n.Equals("dosbox-staging", StringComparison.OrdinalIgnoreCase) || n.Equals("TNPlus", StringComparison.OrdinalIgnoreCase)) &&
            !GameOpen())
            Status(ADMIN_HINT, CRed);
    }

    // a DOSBox whose command line and file can't be read: one run as administrator (the launcher is not)
    static bool ElevatedGame()
    {
        return Procs("Name = 'dosbox-staging.exe'").Exists(p => p.Cmd == "" && p.Exe == "" && StartUtc(p.Id) != DateTime.MinValue &&
                                                               (DateTime.UtcNow - StartUtc(p.Id)).TotalMilliseconds >= YOUNG_MS);
    }

    // pid and start time: a pid Windows gives again to another program is another key
    static string ProcKey(Process p) { return p.Id + "@" + StartUtc(p.Id).Ticks; }

    // A process's start time and whether it still runs, with the rights Windows gives even for a program run as
    // administrator (PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE; Process.HasExited / StartTime ask for more, and
    // threw "access denied" there: read as exited)
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr h, out long created, out long exited, out long kernel, out long user);
    const uint PROC_QUERY_LIMITED = 0x1000, PROC_SYNCHRONIZE = 0x100000;

    // 1: running, 0: exited or gone, -1: can't tell (access refused)
    static int ProcState(int pid, out DateTime startUtc)
    {
        startUtc = DateTime.MinValue;
        IntPtr h = OpenProcess(PROC_QUERY_LIMITED | PROC_SYNCHRONIZE, false, pid);
        if (h == IntPtr.Zero && Marshal.GetLastWin32Error() == 5)
            h = OpenProcess(PROC_SYNCHRONIZE, false, pid);                // (some give the wait alone: no start time)
        if (h == IntPtr.Zero) return Marshal.GetLastWin32Error() == 5 ? -1 : 0;
        try
        {
            long c, e, k, u;
            if (GetProcessTimes(h, out c, out e, out k, out u) && c > 0) startUtc = DateTime.FromFileTimeUtc(c);
            return WaitForSingleObject(h, 0) == 0x102 ? 1 : 0;           // (WAIT_TIMEOUT: still running)
        }
        finally { CloseHandle(h); }
    }

    static DateTime StartUtc(int pid)
    {
        DateTime t;
        try { ProcState(pid, out t); } catch { t = DateTime.MinValue; }
        return t;
    }

    static Process Bridge(bool host, string dir, string sandbox = null)
    {
        Dictionary<string, string> env = Env();
        env["PYTHONIOENCODING"] = "utf-8";
        env["PYTHONUNBUFFERED"] = "1";
        // Uplink's Esc menu, Options, Run the benchmark: it writes "bench" in this file, then quits (Live, TakeRequest).
        // Offered when the benchmark is there, in a game of one's own (no co-op, no demo, not the editor's copy)
        TakeRequest();
        env["TN_LAUNCHER_REQUEST"] = LauncherRequestFile;
        if (!host && !coopRun && demoRun == null && sandbox == null && BenchReady()) env["TN_BENCH_AVAILABLE"] = "1";
        // the clip key's folder (Uplink's Record on/off: live_bridge.py clip_start): not in a demo, it has its own film
        if (demoRun == null) env["TN_CLIP_DIR"] = ClipsDir;
        if (sandbox != null)
        {   // the mission editor's mission played on its copy: Uplink (started by the bridge) reads the missions there
            env["TN_SANDBOX_DIR"] = sandbox;
            env["TN_SANDBOX_PLAY"] = "1";
        }
        // the game this launcher started: with another DOSBox open too, the bridge would not know which one to read
        // (always named: the bridge's own fallback, "the only DOSBox open", would pick any DOSBox of the PC)
        if (demoRun != null && !host)
        {   // (the run's speed, the order wheel, the strict orders and noclip are this bridge's writes into the game,
            // which the game's recorder never sees: off while a demo is recorded or played. The squad's routes: as recorded)
            env["TN_DEMO"] = demoRun.Mode == "rec" ? "rec" : "play";
            env["TN_DEMO_LOOK"] = demoRun.Mode == "rec" ? Path.Combine(EditorPlayDir, "look.txt") : Path.Combine(demoRun.Dir, "look.txt");
            env["TN_RUN"] = "0"; env["TN_ORDER_WHEEL"] = "0"; env["TN_STRICT_ORDERS"] = "0"; env["TN_CHEATS"] = "0";
            env["TN_ROUTES"] = demoRun.Routes;
            if (demoRun.Mode == "bench") { env["TN_BENCH"] = BenchFile; env["TN_BENCH_TITLE"] = demoRun.Title ?? ""; }
            else
            {   // the film (demo_tape.py): all the bridge tells Uplink, kept while the mission is recorded, or played
                // when the demo has none yet. Not during a benchmark: nothing more than a normal game there
                string tape = Path.Combine(EditorPlayDir, "tape.bin");
                try { File.Delete(tape); } catch { }
                if (demoRun.Mode == "rec" || !File.Exists(Path.Combine(demoRun.Dir, "tape.gz"))) env["TN_TAPE"] = tape;
            }
        }
        Proc game = TheGame(dir);
        if (game != null) env["TNRE_PID"] = game.Id.ToString();
        return Run(PythonExe, "-u \"" + Path.Combine(UplinkDir, "live", "live_bridge.py") + "\" --launch --hud --play" +
            (host ? " --guest-remote" : "") + " --res " + Cfg("window") + (host && Cfg("mode") == "versus" ? " --versus" : ""),
            UplinkDir, env, true);
    }

    static void Join()
    {
        Status("Getting things ready...", CAmber);
        Install(Mode.Join);
        SetPhase(Phase.Starting);
        bool running;
        if (!Preflight(false, out running, true) || !SteamUp()) return;
        Status("Opening Uplink...", CAmber);
        Session("Opening Uplink...", CAmber);
        string size = Cfg("window");
        string win = size == "native" ? "" : "--resolution " + size + " ";
        Dictionary<string, string> env = Env();
        List<string> km = new List<string>();                  // his keys (Game keys): Uplink turns them before sending
        foreach (KeyValuePair<int, int> kv in KeyMap()) km.Add(kv.Key.ToString("X2") + ":" + kv.Value.ToString("X2"));
        env["TN_KEYS"] = string.Join(",", km.ToArray());
        Process g = Run(GodotExe, "--path \"" + UplinkDir + "\" " + win + "-- --live --coop-guest --live-port 47831 --play --play-port 47834" +
            (size == "native" ? " --native" : ""), UplinkDir, env, true);
        SetPhase(Phase.GameUp);
        Status("Uplink is open: click JOIN next to your friend (they must have clicked HOST A GAME first).", CGreen);
        while (!stopping && !g.HasExited) Thread.Sleep(500);
        if (!stopping) { Status("Uplink was closed.", CText); Session("No session.", CDim); }
    }

    static void Maps()
    {
        Status("Getting things ready...", CAmber);
        Install(Mode.Maps);
        SetPhase(Phase.Starting);
        bool editor = Cfg("mission_editor") == "1";
        Status("Opening the map viewer...", CAmber);
        string size = Cfg("window");
        string win = size == "native" ? "" : "--resolution " + size + " ";
        // the mission editor's "Play this mission": the map viewer writes the mission's number and file in this file; the
        // game is then started from here as PLAY does, with the editor's copy laid over it, and taken into that mission
        Dictionary<string, string> env = Env();
        string req = PlayRequestFile;
        try { File.Delete(req); } catch { }
        try { File.Delete(PlayStatusFile); } catch { }
        env["TN_PLAY_REQUEST"] = req;
        env["TN_OLDSCHOOL"] = "0";                             // ("Old school look" is the live game's: here its key turns it on)
        Process g = Run(GodotExe, "--path \"" + UplinkDir + "\" " + win + (size == "native" ? "-- --native" : ""), UplinkDir, env, true);
        viewerNow = g;                                         // (STOP asks it first: ViewerAnswer)
        SetPhase(Phase.GameUp);
        string open = "Map viewer open: right mouse button to look, WASD to move, Tab for the mission list." + (editor ? " F6: the mission editor." : "");
        Status(open, CGreen);
        while (!stopping && !g.HasExited)
        {
            Thread.Sleep(500);
            string path;
            int play = PlayRequest(req, out path);
            if (play <= 0) continue;
            string sandbox = SandboxDir(Game()), why = SandboxRefusal(play, path, sandbox);
            if (why != null) { Status(why, CRed); PlayStatus(play, why, CRed); }
            else
            {
                playing = play;
                try { Live(false, play, sandbox); }
                catch (Exception e) { PlayStatus(play, FailText(e, stopping), CRed); throw; }
                finally { playing = 0; }
            }
            if (!stopping && !g.HasExited && !statusRed) Status(open, CGreen);    // (a refusal stays said)
        }
        if (!stopping)
        {
            LinesSettle();
            if (viewerCrashed) FailShow(CrashInfo("viewercrash"), Mode.Maps, true);
            else Status("Uplink was closed.", CText);
        }
    }

    // the mission the map viewer asked to play (first line of the request file, which is taken away unless only looked
    // at: take false), else 0; path: its file (second line), "" when not given
    static string playError = "";
    static string PlayRequestFile { get { return Path.Combine(Comp, "play_request.txt"); } }

    static int PlayRequest(string req, out string path, bool take = true)
    {
        path = "";
        try
        {
            if (!File.Exists(req)) return 0;
            string[] l = File.ReadAllLines(req);
            if (take) File.Delete(req);
            int n;
            if (l.Length > 1) path = l[1].Trim();
            return l.Length > 0 && int.TryParse(l[0].Trim(), out n) && n > 0 && n < 128 ? n : 0;
        }
        catch { return 0; }
    }

    // "Play this mission" pressed again while the game runs on the copy: the copy's files are laid over the game when it
    // starts, so a change since needs a new start. True: a request that can be played, left for Maps (the game is then
    // closed and started again). One that can't is said and taken away, and the game goes on
    static bool PlayAgain(string sandbox)
    {
        string req = PlayRequestFile, path;
        int play = PlayRequest(req, out path, false);
        if (play <= 0) return false;
        string why = SandboxRefusal(play, path, sandbox);
        if (why == null) { Log("Play this mission again (mission " + play + ") while the game runs on the copy"); return true; }
        try { File.Delete(req); } catch { }
        Status(why, CRed);
        PlayStatus(play, why, CRed);
        return false;
    }

    // What became of the map viewer's last request, for the mission editor to show (components\play_status.txt): the
    // first line "<state> <mission>" (state: wait, ok, no, end), the second this launcher's line. Each line said while a
    // mission is being played on the copy (playing: its number) goes there too, see Status
    static volatile int playing;
    static readonly object playLock = new object();
    static string PlayStatusFile { get { return Path.Combine(Comp, "play_status.txt"); } }

    static void PlayStatus(int mission, string line, Color c)
    {
        string state = c.ToArgb() == CRed.ToArgb() ? "no" : c.ToArgb() == CAmber.ToArgb() ? "wait" : c.ToArgb() == CGreen.ToArgb() ? "ok" : "end";
        try
        {
            lock (playLock)
            {
                string tmp = PlayStatusFile + ".tmp";
                File.WriteAllText(tmp, state + " " + mission + "\r\n" + line + "\r\n");
                if (File.Exists(PlayStatusFile)) File.Replace(tmp, PlayStatusFile, null); else File.Move(tmp, PlayStatusFile);
            }
        }
        catch (Exception e) { Log("play_status.txt: " + e.Message); }
    }

    // ---- the mission editor's sandbox: a copy of the game's TNOVA\DATA that the editor reads and writes (Godot makes
    // and refreshes it at the map viewer's start, scripts\tn_data.gd), one per game folder:
    // components\editor_sandbox\<key>\TNOVA\DATA. The editor never writes the game. "Play this mission" lays the copy's
    // changed files over the game with a DOSBox overlay (components\editor_play, emptied and filled at each play)
    static string SandboxKey(string game)
    {
        if (string.IsNullOrEmpty(game)) return null;
        if (game.IndexOf("steamapps", StringComparison.OrdinalIgnoreCase) >= 0) return "steam";
        if (game.IndexOf("gog", StringComparison.OrdinalIgnoreCase) >= 0) return "gog";
        // (another folder: "game-" and the first 8 hex digits of the md5 of its full path in lower case, UTF-8)
        string full = Path.GetFullPath(game).TrimEnd('\\', '/').ToLowerInvariant();
        using (System.Security.Cryptography.MD5 h = System.Security.Cryptography.MD5.Create())
            return "game-" + Hex(h.ComputeHash(Encoding.UTF8.GetBytes(full))).Substring(0, 8);
    }

    static string SandboxDir(string game)
    {
        string key = SandboxKey(game);
        return key == null ? null : Path.Combine(Comp, "editor_sandbox", key);
    }

    static string SandboxData(string sandbox) { return Path.Combine(sandbox, "TNOVA", "DATA"); }
    static string EditorPlayDir { get { return Path.Combine(Comp, "editor_play"); } }

    // mission_play.py's arguments for the copy: the save goes into the overlay, the mission is looked for in the copy
    static string SandboxArgs(string sandbox)
    {
        return " --out \"" + Path.Combine(EditorPlayDir, "TNOVA") + "\" --data \"" + SandboxData(sandbox) + "\" --overlay";
    }

    // Uplink's own side files beside the missions: never laid over the game
    static bool SandboxSideFile(string name)
    {
        string n = name.ToLowerInvariant();
        return n.Contains(".uplink-") || n == "uplink-scripts.json" || n.EndsWith(".tmp") || n.EndsWith(".old");
    }

    // An earlier beta's mission editor saved into the game itself: Uplink's side files in the game's TNOVA\DATA
    // (MISSn.RES.uplink-original beside the changed MISSn.RES, uplink-scripts.json...: editor_sandbox.gd legacy_files).
    // Only read here. The map viewer's editor puts the game's files back ("Put the game's files back")
    static bool legacyEdits;

    static bool LegacyEdits(string game)
    {
        try
        {
            string data = Path.Combine(game, "TNOVA", "DATA");
            if (!Directory.Exists(data)) return false;
            foreach (string f in Directory.EnumerateFiles(data))
            {
                string n = Path.GetFileName(f).ToLowerInvariant();
                if (n.Contains(".uplink-") || n == "uplink-scripts.json") return true;
            }
        }
        catch { }
        return false;
    }

    // the Maps page's line about it and the editor's own text, as the game in use is (looked at again at a change of
    // game and after each session: the map viewer may have put the files back)
    static void LegacyUi()
    {
        string g = Cfg("game_dir");
        bool now = IsGame(g) && LegacyEdits(g);
        if (legacyBox == null || (now == legacyEdits && legacyBox.Visible == now)) return;
        if (now != legacyEdits) Log(now ? "the game's DATA holds files of an earlier beta's mission editor (" + Edition(g) + ")" : "the game's DATA has no editor files now");
        legacyEdits = now;
        legacyBox.Visible = now;
        pages[2].Dirty();
    }

    // why the map viewer's request can't be played (null: it can): only a mission file of the copy is
    static string SandboxRefusal(int mission, string path, string sandbox)
    {
        if (sandbox == null) return "No game found: pick it on the Play page (Change).";
        string data = Path.GetFullPath(SandboxData(sandbox)).TrimEnd('\\') + "\\", full = null;
        try { if (path != "") full = Path.GetFullPath(path); } catch { }
        if (full == null || !full.StartsWith(data, StringComparison.OrdinalIgnoreCase) || full.IndexOf('\\', data.Length) >= 0 ||
            !string.Equals(Path.GetFileName(full), "MISS" + mission + ".RES", StringComparison.OrdinalIgnoreCase) || !File.Exists(full))
        {
            Log("play request refused: " + (path == "" ? "no file given" : path) + " is not a mission of " + data);
            return "Mission " + mission + " not started: only the mission editor's copy can be played from here (open the map viewer again).";
        }
        return null;
    }

    // a folder of ours deleted whole: only components\editor_play or one sandbox, never anything else nor a link out of
    // them. True when it is gone
    static bool DeleteOwnDir(string dir)
    {
        try
        {
            string full = Path.GetFullPath(dir).TrimEnd('\\'), comp = Path.GetFullPath(Comp).TrimEnd('\\');
            bool ok = string.Equals(full, comp + "\\editor_play", StringComparison.OrdinalIgnoreCase) ||
                (string.Equals(Path.GetDirectoryName(full), comp + "\\editor_sandbox", StringComparison.OrdinalIgnoreCase) &&
                 Regex.IsMatch(Path.GetFileName(full), "^(steam|gog|game-[0-9a-f]{8})$"));
            if (!ok) { Log("not deleted, not the mission editor's folder: " + full); return false; }
            if (!Directory.Exists(full)) return true;
            if ((File.GetAttributes(full) & FileAttributes.ReparsePoint) != 0) { Log("not deleted, a link: " + full); return false; }
            if (full.EndsWith("\\editor_play", StringComparison.OrdinalIgnoreCase)) KeepCopies(null, 3000, "before components\\editor_play is emptied");
            DeleteTree(full);
            return !Directory.Exists(full);
        }
        catch (Exception e) { Log("could not delete " + dir + ": " + e.Message); return false; }
    }

    // but: the folders in it that stay
    static void DeleteTree(string dir, params string[] but)
    {
        File.SetAttributes(dir, FileAttributes.Normal);       // (a read-only folder can't be deleted)
        if ((File.GetAttributes(dir) & FileAttributes.ReparsePoint) != 0)
            try { Directory.Delete(dir); return; }            // (a link: itself only)
            catch (IOException e) { if ((e.HResult & 0xFFFF) != 0x91) throw; }   // (not empty: no link, OneDrive marks its folders so too)
        bool stay = false;
        foreach (string d in Directory.GetDirectories(dir))
            if (Array.Exists(but, b => string.Equals(b, d, StringComparison.OrdinalIgnoreCase))) stay = true;
            else { DeleteTree(d, but); stay |= Directory.Exists(d); }
        foreach (string f in Directory.GetFiles(dir)) { File.SetAttributes(f, FileAttributes.Normal); File.Delete(f); }
        if (!stay) Directory.Delete(dir);
    }

    static bool SameBytes(string a, string b)
    {
        FileInfo fa = new FileInfo(a), fb = new FileInfo(b);
        if (fa.Length != fb.Length) return false;
        using (FileStream sa = File.OpenRead(a), sb = File.OpenRead(b))
        {
            byte[] x = new byte[1 << 16], y = new byte[1 << 16];
            int n;
            while ((n = sa.Read(x, 0, x.Length)) > 0)
            {
                int m = 0;
                while (m < n) { int k = sb.Read(y, m, n - m); if (k <= 0) return false; m += k; }
                for (int i = 0; i < n; i++) if (x[i] != y[i]) return false;
            }
        }
        return true;
    }

    // "Play this mission" on the copy, before the game starts. 1. components\editor_play emptied, then filled with the
    // copy's files that differ from the game's (or that the game lacks), and the marker UPLINKSB.TXT. 2. Our save made
    // there (live\mission_play.py --overlay: before DOSBox starts, which reads the overlay's folder once). 3. The DOSBox
    // conf TN+ is given last: TN+'s own confs are read first, and with autoexec_section = overwrite only this conf's
    // [autoexec] runs. It mounts the game, lays editor_play over it (DOSBox needs the absolute path for an overlay),
    // and stops if the marker is not seen. Returns the conf, or null when a step failed (said: the game is not started)
    static string SandboxPlay(int mission, string sandbox)
    {
        string game = Path.GetFullPath(Game()).TrimEnd('\\'), play = Path.GetFullPath(EditorPlayDir), step = "the copy's files";
        try
        {
            if (!DeleteOwnDir(play)) throw new Exception("components\\editor_play could not be emptied");
            string to = Path.Combine(play, "TNOVA", "DATA"), real = Path.Combine(game, "TNOVA", "DATA");
            Directory.CreateDirectory(to);
            int n = 0;
            foreach (string f in Directory.GetFiles(SandboxData(sandbox)))
            {
                string name = Path.GetFileName(f), r = Path.Combine(real, name), o = Path.Combine(to, name);
                if (SandboxSideFile(name) || (File.Exists(r) && SameBytes(f, r))) continue;
                File.Copy(f, o);
                if (!SameBytes(f, o)) throw new IOException(name + " was not copied whole (disk full?)");
                n++;
            }
            File.WriteAllText(Path.Combine(play, "UPLINKSB.TXT"), "Terra Nova Uplink: the mission editor's copy, laid over the game by DOSBox.\r\n");
            Log("sandbox play: " + n + " file(s) of the copy laid over the game");

            step = "the save";
            Status("Making the save of mission " + mission + "...", CAmber);
            playError = "";
            Dictionary<string, string> penv = new Dictionary<string, string>();
            penv["PYTHONIOENCODING"] = "utf-8";
            Process mp = Run(PythonExe, "-u \"" + Path.Combine(UplinkDir, "live", "mission_play.py") + "\" --game \"" + Game() + "\" --mission " + mission +
                SandboxArgs(sandbox), UplinkDir, penv, true);
            if (!mp.WaitForExit(60000)) { try { mp.Kill(); } catch { } throw new Exception("live\\mission_play.py did not answer"); }
            mp.WaitForExit();                                   // (its last lines read)
            if (mp.ExitCode != 0) throw new Exception(playError != "" ? playError : "live\\mission_play.py failed, see the log (Help > Show the log)");

            step = "the game's conf";
            return OverlayConf(game, play);
        }
        catch (Exception e)
        {
            Log("sandbox play, " + step + ": " + e);
            Status("Mission " + mission + " not started (" + step + "): " + e.Message.TrimEnd('.') + ".", CRed);
            return null;
        }
    }

    // the DOSBox conf that lays the folder `play` over the game (a DOSBox overlay: the game's folder is not written)
    static string OverlayConf(string game, string play)
    {
        {
            List<string> cd = new List<string>();               // the edition's CD (Steam _ISO, GOG CD), its path made whole
            foreach (string l in File.ReadAllLines(Path.Combine(game, "_DOSBOX", "dosbox_terranova_windows_launch.conf")))
                if (Regex.IsMatch(l, @"^\s*imgmount\s", RegexOptions.IgnoreCase))
                    cd.Add(Regex.Replace(Regex.Replace(l.Trim(), @"""\.\.\\", ("\"" + game + "\\").Replace("$", "$$")),
                        @"(?<=\s)\.\.\\(\S+)", ("\"" + game + "\\").Replace("$", "$$") + "$1\""));
            if (cd.Count == 0) throw new Exception("no imgmount line in _DOSBOX\\dosbox_terranova_windows_launch.conf");
            bool mixer = false;                                 // TN+'s stereo fix (off when its TNPlus.ini does not say)
            string ini = Path.Combine(TnpDir, "TNPlus.ini");
            if (File.Exists(ini))
                foreach (string l in File.ReadAllLines(ini))
                {
                    Match m = Regex.Match(l, @"^\s*stereo_fix\s*=(.*)$", RegexOptions.IgnoreCase);
                    if (m.Success) mixer = m.Groups[1].Value.Trim() != "0";
                }
            List<string> conf = new List<string> { "# Terra Nova Uplink: the mission editor's copy laid over the game (a DOSBox overlay: the game's folder is not written)" };
            conf.AddRange(LiveSdl());
            conf.AddRange(new[] { "[dosbox]", "autoexec_section = overwrite", "[autoexec]" });
            if (mixer) conf.Add("mixer sb reverse /noshow");
            conf.Add("mount C \"" + game + "\"");
            conf.Add("mount -t overlay C \"" + play.TrimEnd('\\') + "\"");
            conf.Add("IF NOT EXIST C:\\UPLINKSB.TXT EXIT");
            conf.AddRange(cd);
            conf.AddRange(new[] { "C:", "CD \\TNOVA", "CALL TN.BAT", "EXIT" });
            string path = Path.Combine(TnpDir, "uplink_sandbox.conf");
            File.WriteAllLines(path, conf);
            return path;
        }
    }

    // ---- demos and the benchmark (live\demo.py: the game's own recorder, TN.CFG "rec 1" / "play NAME"). The game is
    // started on a DOSBox overlay as for the mission editor's play (components\editor_play): its TN.CFG, the recording
    // and the save the mission starts from are the overlay's, the game's folder is never written. A demo is a folder of
    // Demos\ (demo.rec, start.res, demo.json, look.txt: the player's mouse turns, which the bridge writes into the game)
    class DemoRun { public string Mode, Dir, Title, Routes; public int Mission; }   // Mode: rec, play, bench
    static DemoRun demoRun;
    static string DemosDir { get { return Path.Combine(Root, "Demos"); } }
    static string BenchFile { get { return Path.Combine(DemosDir, "last_benchmark.json"); } }
    static string BenchDemoDir { get { return Path.Combine(UplinkDir, "data", "benchmark"); } }

    static string DemoArgs(DemoRun d)
    {
        string a = " --out \"" + Path.Combine(EditorPlayDir, "TNOVA") + "\" --overlay";
        if (d.Mode != "rec") a += " --base \"" + Path.Combine(d.Dir, "start.res") + "\"";
        if (d.Mode != "rec" && File.Exists(Path.Combine(d.Dir, "DATA", "MISS" + d.Mission + ".RES"))) a += " --data \"" + Path.Combine(d.Dir, "DATA") + "\"";
        return a;
    }

    static void DemoPy(string script, string args, string what, int wait = 60000)
    {
        playError = "";
        Dictionary<string, string> penv = new Dictionary<string, string>();
        penv["PYTHONIOENCODING"] = "utf-8";
        Process mp = Run(PythonExe, "-u \"" + Path.Combine(UplinkDir, "live", script) + "\" " + args, UplinkDir, penv, true);
        if (!mp.WaitForExit(wait)) { try { mp.Kill(); } catch { } throw new Exception("live\\" + script + " did not answer"); }
        mp.WaitForExit();
        if (mp.ExitCode != 0) throw new Exception(playError != "" ? playError : what + " failed, see the log (Help > Show the log)");
    }

    // before the game starts: the overlay emptied, the recorder asked for (or the demo laid in), our save made in it
    static string DemoPlay(DemoRun d)
    {
        string game = Path.GetFullPath(Game()).TrimEnd('\\'), play = Path.GetFullPath(EditorPlayDir), step = "the overlay";
        try
        {
            if (!DeleteOwnDir(play)) throw new Exception("components\\editor_play could not be emptied");
            Directory.CreateDirectory(Path.Combine(play, "TNOVA"));
            File.WriteAllText(Path.Combine(play, "UPLINKSB.TXT"), "Terra Nova Uplink: a demo's files, laid over the game by DOSBox.\r\n");
            step = "the recorder";
            DemoPy("demo.py", (d.Mode == "rec" ? "record" : "play") + " --game \"" + Game() + "\" --overlay \"" + play + "\"" +
                (d.Mode != "rec" ? " --demo \"" + d.Dir + "\"" : ""), "live\\demo.py");
            step = "the save";
            Status("Making the save of mission " + d.Mission + "...", CAmber);
            DemoPy("mission_play.py", "--game \"" + Game() + "\" --mission " + d.Mission + DemoArgs(d), "live\\mission_play.py");
            step = "the game's conf";
            return OverlayConf(game, play);
        }
        catch (Exception e)
        {
            Log("demo, " + step + ": " + e);
            Status("Not started (" + step + "): " + e.Message.TrimEnd('.') + ".", CRed);
            return null;
        }
    }

    // a demo's mission, name and squad routes setting (demo.json), null when the folder is not a demo
    static DemoRun DemoRead(string dir, string mode)
    {
        try
        {
            string j = File.ReadAllText(Path.Combine(dir, "demo.json"));
            Match m = Regex.Match(j, "\"mission\"\\s*:\\s*(\\d+)"), n = Regex.Match(j, "\"name\"\\s*:\\s*\"([^\"]*)\""), r = Regex.Match(j, "\"routes\"\\s*:\\s*\"([01])\"");
            if (!m.Success || !File.Exists(Path.Combine(dir, "demo.rec")) || !File.Exists(Path.Combine(dir, "start.res"))) return null;
            return new DemoRun { Mode = mode, Dir = dir, Mission = int.Parse(m.Groups[1].Value), Title = n.Success ? n.Groups[1].Value : Path.GetFileName(dir),
                Routes = r.Success ? r.Groups[1].Value : "1" };
        }
        catch { return null; }
    }

    // ---- Uplink's requests (TN_LAUNCHER_REQUEST): its Esc menu's "Run the benchmark" writes "bench" there, then quits
    static string LauncherRequestFile { get { return Path.Combine(Comp, "uplink_request.txt"); } }

    // what Uplink asked for ("" nothing), the file removed: read once
    static string TakeRequest()
    {
        try
        {
            if (!File.Exists(LauncherRequestFile)) return "";
            string r = File.ReadAllText(LauncherRequestFile).Trim();
            File.Delete(LauncherRequestFile);
            Log("Uplink asked: " + r);
            return r;
        }
        catch (Exception e) { Log("Uplink's request: " + e.Message); return ""; }
    }

    // Settings, BENCHMARK AND RECORDINGS: the benchmark's key (greyed while something runs, or without its files) and
    // the line above it (the last result)
    static void BenchUi(bool b)
    {
        if (benchBtn == null) return;
        bool ok = BenchReady();
        benchBtn.Enabled = !b && ok;
        string last = BenchLine();
        benchText.Text = !ok ? "The benchmark's film is missing or damaged: Settings > Repair installs it again." :
            last != null ? "Last result: " + last + "." : "A fixed fight (mission 12, about 2 minutes), replayed by Uplink alone. Hands off while it runs.";
        benchText.Invalidate();
    }

    // ---- The clips (Uplink's Record on/off key, live_bridge.py clip_start): Demos\Clips, a folder each, tape.gz + demo.json
    static string ClipsDir { get { return Path.Combine(DemosDir, "Clips"); } }

    static DemoRun ClipRead(string dir)
    {
        try
        {
            string j = File.ReadAllText(Path.Combine(dir, "demo.json"));
            if (!Regex.IsMatch(j, "\"kind\"\\s*:\\s*\"clip\"")) return null;
            Match m = Regex.Match(j, "\"mission\"\\s*:\\s*(\\d+)"), n = Regex.Match(j, "\"name\"\\s*:\\s*\"([^\"]*)\"");
            return new DemoRun { Mode = "clip", Dir = dir, Mission = m.Success ? int.Parse(m.Groups[1].Value) : 0,
                Title = n.Success ? n.Groups[1].Value : Path.GetFileName(dir), Routes = "1" };
        }
        catch { return null; }
    }

    // a clip Uplink's Quit or STOP cut before the bridge packed it (tape.raw left): packed now (demo_tape.py finish).
    // Never while a game runs (the clip may be recording)
    static void ClipsFinish()
    {
        try
        {
            if (!Directory.Exists(ClipsDir)) return;
            foreach (string d in Directory.GetDirectories(ClipsDir))
            {
                if (!File.Exists(Path.Combine(d, "tape.raw"))) continue;
                Process p = Run(PythonExe, "-u \"" + Path.Combine(UplinkDir, "live", "demo_tape.py") + "\" finish --dir \"" + d + "\"", UplinkDir, null, true);
                if (!p.WaitForExit(180000)) { try { p.Kill(); } catch { } }
                Log("clip packed: " + Path.GetFileName(d) + (File.Exists(Path.Combine(d, "tape.gz")) ? "" : " (failed)"));
            }
        }
        catch (Exception e) { Log("clips: " + e.Message); }
    }

    // a folder to the Recycle Bin (SHFileOperation, undo allowed; Windows warns when the drive has none)
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct ShFileOp
    {
        public IntPtr hwnd; public uint wFunc; public string pFrom; public string pTo; public ushort fFlags;
        [MarshalAs(UnmanagedType.Bool)] public bool fAnyOperationsAborted; public IntPtr hNameMappings; public string lpszProgressTitle;
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHFileOperation(ref ShFileOp op);

    static bool ToRecycleBin(string dir, IntPtr owner)
    {
        string full = Path.GetFullPath(dir).TrimEnd('\\');
        string top = Path.GetFullPath(DemosDir).TrimEnd('\\');
        string parent = Path.GetDirectoryName(full);
        if (!(string.Equals(parent, top, StringComparison.OrdinalIgnoreCase) || string.Equals(parent, top + "\\Clips", StringComparison.OrdinalIgnoreCase) ||
              (string.Equals(parent, top + "\\Benchmarks", StringComparison.OrdinalIgnoreCase) && File.Exists(full))) ||
            (File.GetAttributes(full) & FileAttributes.ReparsePoint) != 0)
        { Log("not deleted, not a recording's folder: " + full); return false; }
        ShFileOp op = new ShFileOp { hwnd = owner, wFunc = 3, pFrom = full + "\0\0", fFlags = 0x40 | 0x10 | 0x4000 | 0x4 };   // DELETE: ALLOWUNDO, NOCONFIRMATION, WANTNUKEWARNING, SILENT
        int r = SHFileOperation(ref op);
        if (r != 0 || op.fAnyOperationsAborted) Log("recycle bin: " + full + ", code " + r);
        return !Directory.Exists(full) && !File.Exists(full);
    }

    static long DirBytes(string dir)
    {
        long n = 0;
        try { foreach (string f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories)) n += new FileInfo(f).Length; } catch { }
        return n;
    }

    static string Bytes(long n) { return n >= 1L << 30 ? (n / (double)(1L << 30)).ToString("0.0") + " GB" : (n / (double)(1L << 20)).ToString("0.0") + " MB"; }

    // Settings, Recordings: the demos (Demos) and the clips (Demos\Clips) with their size, to watch, play or delete
    // (to the Recycle Bin, not lost). The benchmark's own (data\benchmark) is not listed: it comes with Uplink
    static void Recordings()
    {
        if (!busy) { Cursor.Current = Cursors.WaitCursor; ClipsFinish(); Cursor.Current = Cursors.Default; }
        Form d = new Form { Text = "Recordings", ClientSize = new Size(900, 400), FormBorderStyle = FormBorderStyle.FixedDialog,
            MaximizeBox = false, MinimizeBox = false, StartPosition = FormStartPosition.CenterParent, BackColor = CBack, ForeColor = CText,
            Font = form.Font, ShowInTaskbar = false };
        ListBox list = new ListBox { Location = new Point(12, 12), Size = new Size(520, 300), BackColor = CPanel, ForeColor = CText,
            BorderStyle = BorderStyle.None, Font = Pt(new[] { "Consolas" }, 10f, FontStyle.Regular) };
        d.Controls.Add(list);
        // the selected one: its picture (preview.jpg, Uplink's view a moment after it started) and what it is
        PictureBox pic = new PictureBox { Location = new Point(548, 12), Size = new Size(340, 192), BackColor = CPanel, SizeMode = PictureBoxSizeMode.Zoom };
        d.Controls.Add(pic);
        Label info = new Label { Location = new Point(548, 212), Size = new Size(340, 100), ForeColor = CText, BackColor = CBack };
        d.Controls.Add(info);
        Label total = new Label { Location = new Point(12, 318), Size = new Size(876, 22), ForeColor = CDim, BackColor = CBack };
        d.Controls.Add(total);
        List<string> dirs = new List<string>();
        Func<string, bool> clip = delegate (string dir) { return ClipRead(dir) != null; };
        Func<string, bool> writing = delegate (string dir) { return File.Exists(Path.Combine(dir, "tape.raw")); };
        Action<int> show = delegate (int i) {
            Image old = pic.Image;
            pic.Image = null;
            if (old != null) old.Dispose();
            if (i < 0 || i >= dirs.Count) { info.Text = ""; return; }
            string dir = dirs[i], j = "";
            try { j = File.ReadAllText(Path.Combine(dir, "demo.json")); } catch { }
            string pv = Path.Combine(dir, "preview.jpg");
            if (File.Exists(pv))
                try { using (MemoryStream ms = new MemoryStream(File.ReadAllBytes(pv))) using (Image im = Image.FromStream(ms)) pic.Image = new Bitmap(im); }
                catch { }
            Match sec = Regex.Match(j, "\"seconds\"\\s*:\\s*([0-9.]+)");
            string len = sec.Success ? TimeSpan.FromSeconds(double.Parse(sec.Groups[1].Value, CultureInfo.InvariantCulture)).ToString("m\\:ss") + ", " : "";
            info.Text = Path.GetFileName(dir) + "\n" +
                (clip(dir) ? "Clip: a video of what Uplink showed (no sound). Watch it." : "Demo: the game plays it again (Play in game), or Watch its video.") + "\n" +
                len + Bytes(DirBytes(dir)) +
                (writing(dir) ? (busy ? "\nBeing recorded." : "\nNot saved yet.") : !clip(dir) && !File.Exists(Path.Combine(dir, "tape.gz")) ? "\nNo video yet: play it once to keep one." : "") +
                (pic.Image == null ? "\nNo preview (recorded before Uplink kept one)." : "");
        };
        Action fill = delegate {
            list.Items.Clear(); dirs.Clear();
            long all = 0;
            List<string> found = DemoDirs();
            try { if (Directory.Exists(ClipsDir)) foreach (string c in Directory.GetDirectories(ClipsDir)) if (ClipRead(c) != null) found.Add(c); } catch { }
            found.Sort(delegate (string a, string b) { return Directory.GetCreationTime(b).CompareTo(Directory.GetCreationTime(a)); });
            foreach (string dir in found)
            {
                long n = DirBytes(dir);
                all += n;
                string nm = Path.GetFileName(dir);
                if (nm.Length > 36) nm = nm.Substring(0, 35) + "…";
                list.Items.Add((clip(dir) ? "Clip" : "Demo").PadRight(6) + nm.PadRight(37) + Bytes(n).PadLeft(10));
                dirs.Add(dir);
            }
            total.Text = dirs.Count == 0 ? "No recordings yet. Record a clip with the Record key in a mission (" + KeyName(RecordKey()) + "); record a demo from Settings > More… > Demos and benchmark." :
                dirs.Count + (dirs.Count == 1 ? " recording, " : " recordings, ") + Bytes(all) + " in all. Deleted ones go to the Recycle Bin.";
            if (dirs.Count > 0) list.SelectedIndex = 0; else show(-1);
        };
        list.SelectedIndexChanged += delegate { show(list.SelectedIndex); };
        fill();
        Func<string> pick = delegate { int i = list.SelectedIndex; return i >= 0 && i < dirs.Count ? dirs[i] : null; };
        int bx = 12;
        Func<string, Color, Color, Tile> button = delegate (string text, Color b0, Color b1) {
            Tile t = new Tile(text, null, b0, b1, CText) { Location = new Point(bx, 352), Size = new Size(110, 34), Small = true };
            bx += 116;
            d.Controls.Add(t);
            return t;
        };
        button("Watch", CButton, CButtonLine).Click += delegate {
            string dir = pick();
            if (dir == null) return;
            if (writing(dir)) { MessageBox.Show(d, "This clip is not saved yet.", "Recordings"); return; }
            d.Close(); DemoWatch(dir);
        };
        button("Play in game", CButton, CButtonLine).Click += delegate {
            string dir = pick();
            if (dir == null) return;
            if (clip(dir)) { MessageBox.Show(d, "A clip is a video of what Uplink showed: Watch it. Only a demo is played by the game.", "Recordings"); return; }
            d.Close(); DemoStart("play", dir);
        };
        Color r0 = Color.FromArgb(110, 34, 30), r1 = Color.FromArgb(150, 54, 46);
        button("Delete", r0, r1).Click += delegate {
            string dir = pick();
            if (dir == null) return;
            if (writing(dir) && busy) { MessageBox.Show(d, "This clip is being recorded: stop it first.", "Recordings"); return; }
            if (MessageBox.Show(d, "Delete " + Path.GetFileName(dir) + " (" + Bytes(DirBytes(dir)) + ")?\nIt goes to the Recycle Bin.", "Recordings",
                MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;
            show(-1);                                         // (its picture let go first)
            if (ToRecycleBin(dir, d.Handle)) Status("Recording deleted (in the Recycle Bin): " + Path.GetFileName(dir) + ".", CGreen);
            else MessageBox.Show(d, "It could not be deleted (see the log).", "Recordings");
            fill();
        };
        button("Delete all", r0, r1).Click += delegate {
            List<string> gone = dirs.FindAll(x => !(writing(x) && busy));
            if (gone.Count == 0) return;
            long n = 0;
            foreach (string x in gone) n += DirBytes(x);
            if (MessageBox.Show(d, "Delete all " + gone.Count + " recordings (" + Bytes(n) + ")?\nThey go to the Recycle Bin.", "Recordings",
                MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;
            show(-1);
            int ok = 0;
            foreach (string x in gone) if (ToRecycleBin(x, d.Handle)) ok++;
            Status(ok + " recording" + (ok == 1 ? "" : "s") + " deleted (in the Recycle Bin).", ok == gone.Count ? CGreen : CAmber);
            fill();
        };
        button("Open the folder", CButton, CButtonLine).Click += delegate {
            try { Directory.CreateDirectory(DemosDir); Process.Start("explorer.exe", "\"" + DemosDir + "\""); } catch { }
        };
        bx = 900 - 12 - 110;
        button("Close", CButton, CButtonLine).Click += delegate { d.Close(); };
        Dpi(d);
        d.ShowDialog(form);
        show(-1);
        d.Dispose();
        RefreshUi();
    }

    static List<string> DemoDirs()
    {
        List<string> l = new List<string>();
        try { if (Directory.Exists(DemosDir)) foreach (string d in Directory.GetDirectories(DemosDir)) if (DemoRead(d, "play") != null) l.Add(d); } catch { }
        l.Sort(StringComparer.OrdinalIgnoreCase);
        return l;
    }

    // Settings > More > Demos and benchmark: record the mission chosen in START AT, play a demo, benchmark one
    static void DemoStart(string mode, string dir)
    {
        if (busy) { Status("Close the game first (STOP), then choose it again.", CAmber); return; }
        if (stopper != null && stopper.IsAlive) { Status("Still stopping: click again in a moment.", CAmber); return; }
        AdoptNow();
        SaveOptions();
        if (!EnsureGame()) return;
        DemoRun d;
        if (mode == "rec")
        {
            int pick;
            if (!int.TryParse(Cfg("start_at"), out pick) || pick < 1 || pick > CAMPAIGN.Length)
            { MessageBox.Show(form, "Choose the mission to record in START AT on the Play page first.\r\n\r\nA demo records one mission, from its first second.", TITLE); return; }
            if (!Cheats() && pick > Reached(Game()))
            { Status("START AT: you have not reached that mission yet (Cheats, in Settings, lists them all).", CRed); return; }
            d = new DemoRun { Mode = "rec", Mission = CAMPAIGN[pick - 1], Routes = Cfg("squad_routes") == "0" ? "0" : "1" };
        }
        else
        {
            d = DemoRead(dir, mode);
            if (d == null) { Status("That folder is not a demo (demo.rec, start.res, demo.json).", CRed); return; }
        }
        sessionName = sessionPing = "";
        coopRun = false;
        running = Mode.Play;
        demoRun = d;
        try { if (mode == "bench") { Directory.CreateDirectory(DemosDir); File.Delete(BenchFile); } } catch { }
        // (the overlay of the last run emptied now: if this one stops before the game, DemoFinish must not take its
        // recording, save or film for this one)
        try { DeleteOwnDir(EditorPlayDir); } catch { }
        Background(delegate {
            try { Live(false, d.Mission); }
            finally { try { DemoFinish(d); } catch (Exception e) { Log("demo, the end: " + e); } demoRun = null; }
        });
        RefreshUi();
    }

    // after the game: a recording becomes a demo of Demos\, a benchmark's figures are said
    static void DemoFinish(DemoRun d)
    {
        for (int i = 0; i < 40 && Procs("Name = 'dosbox-staging.exe'").Exists(p => Mine(p)); i++) Thread.Sleep(250);   // (its files closed)
        if (d.Mode == "rec")
        {
            string play = Path.GetFullPath(EditorPlayDir);
            bool any = false;
            try { any = Directory.GetFiles(Path.Combine(play, "TNOVA"), "TNOVA???.REC").Length > 0; } catch { }
            if (!any) { if (!statusRed) Status("No demo: the recording starts with the mission, and no mission was played.", CAmber); return; }
            try
            {
                Directory.CreateDirectory(DemosDir);
                DemoPy("demo.py", "collect --overlay \"" + play + "\" --demos \"" + DemosDir + "\" --mission " + d.Mission + " --uplink " + VERSION +
                    " --routes " + d.Routes, "live\\demo.py", 300000);
                Status("Demo saved: Settings > Recordings (to watch it, play it or delete it).", CGreen);
            }
            catch (Exception e) { Log("demo not kept: " + e); Status("The demo could not be kept: " + e.Message.TrimEnd('.') + ".", CRed); }
        }
        else if (d.Mode == "play")
        {   // played for the first time: its film is kept with it, for "Watch a demo"
            string raw = Path.Combine(EditorPlayDir, "tape.bin"), gz = Path.Combine(d.Dir, "tape.gz");
            try
            {
                if (!File.Exists(gz) && File.Exists(raw) && new FileInfo(raw).Length > 100000)
                {
                    Status("Keeping the demo's video...", CAmber);
                    DemoPy("demo_tape.py", "pack --raw \"" + raw + "\" --out \"" + gz + "\"", "live\\demo_tape.py", 300000);
                    Status("The demo's video is kept: Settings > Recordings > Watch.", CGreen);
                }
            }
            catch (Exception e) { Log("film not kept: " + e); }
        }
        else if (d.Mode == "bench")
        {
            string s = BenchLine();
            if (s != null) Status("Benchmark: " + s + " (Settings > Results).", CGreen);
            else if (!statusRed) Status("Benchmark not finished: the game was closed before the demo ended.", CAmber);
        }
    }

    // Watch a demo: its film in Uplink alone, no game (live\demo_tape.py): pause, the time line, back and forth, the speed
    static void DemoWatch(string dir)
    {
        if (busy) { Status("Close the game first (STOP), then choose it again.", CAmber); return; }
        if (stopper != null && stopper.IsAlive) { Status("Still stopping: click again in a moment.", CAmber); return; }
        DemoRun d = DemoRead(dir, "play") ?? ClipRead(dir);
        string gz = Path.Combine(dir, "tape.gz");
        if (d == null || !File.Exists(gz)) { Status("This demo has no video yet: play it once (Play a demo), its video is kept then.", CAmber); return; }
        AdoptNow();
        SaveOptions();
        sessionName = sessionPing = "";
        coopRun = false;
        running = Mode.Play;
        Background(delegate {
            Dictionary<string, string> env = Env();
            env["PYTHONIOENCODING"] = "utf-8";
            env["PYTHONUNBUFFERED"] = "1";
            Status("Opening the demo's video...", CAmber);
            Process p = Run(PythonExe, "-u \"" + Path.Combine(UplinkDir, "live", "demo_tape.py") + "\" play --tape \"" + gz + "\" --res " + Cfg("window") +
                " --mission MISS" + d.Mission + ".RES", UplinkDir, env, true);
            upLine = "The demo's video is open in Uplink.";
            SetPhase(Phase.GameUp);
            Status("The demo's video is open in Uplink: Space pauses, the bar at the bottom moves in time. No sound: the game is not running.", CGreen);
            while (!stopping && !p.HasExited) Thread.Sleep(300);
            if (!stopping) Status("Closed.", CText);
        });
        RefreshUi();
    }

    // ---- The benchmark on the film: Uplink alone replays the recorded fight (data\benchmark_stress\tape.gz) and times
    // its frames (live\demo_tape.py play --bench, scripts\demo_bench.gd). No game, no DOSBox, no menus: it starts in a
    // few seconds. Its figures are Uplink's alone (a little higher than with the game running): kept in their own file,
    // and said so. The full benchmark, with the game (data\benchmark), is in More…, Demos and benchmark only where its
    // files were laid by hand: the releases come without them.
    static string BenchFilmFile { get { return Path.Combine(DemosDir, "last_benchmark_film.json"); } }
    // the film benchmark's folder: the stress scene (a creation of the mission editor, scene.tnmod, with its film), the
    // one Uplink comes with; else the recorded fight of the full benchmark (data\benchmark: not in the releases)
    static string BenchFilmDir
    {
        get
        {
            string s = Path.Combine(UplinkDir, "data", "benchmark_stress");
            return BenchFilmOk(s) ? s : BenchDemoDir;
        }
    }
    static string BenchTape { get { return Path.Combine(BenchFilmDir, "tape.gz"); } }
    // a film that can be played: its tape there, at least 1 MB, packed as gzip or xz (demo_tape.py read)
    static bool BenchFilmOk(string dir)
    {
        try
        {
            string f = Path.Combine(dir, "tape.gz");
            if (!File.Exists(f) || new FileInfo(f).Length < 1000000) return false;
            byte[] h = new byte[6];
            using (FileStream s = File.OpenRead(f)) if (s.Read(h, 0, 6) != 6) return false;
            return (h[0] == 0x1F && h[1] == 0x8B) || (h[0] == 0xFD && h[1] == 0x37 && h[2] == 0x7A && h[3] == 0x58 && h[4] == 0x5A && h[5] == 0);
        }
        catch { return false; }
    }
    static bool BenchReady() { return BenchFilmOk(BenchFilmDir) || DemoRead(BenchDemoDir, "bench") != null; }
    static string BenchLatest()
    {
        bool a = File.Exists(BenchFile), b = File.Exists(BenchFilmFile);
        if (!a && !b) return null;
        if (a && b) return File.GetLastWriteTimeUtc(BenchFilmFile) >= File.GetLastWriteTimeUtc(BenchFile) ? BenchFilmFile : BenchFile;
        return a ? BenchFile : BenchFilmFile;
    }

    // "Run the benchmark": the film when it is installed, the full run with the game otherwise
    static void BenchRun()
    {
        if (BenchFilmOk(BenchFilmDir)) BenchFilm();
        else if (DemoRead(BenchDemoDir, "bench") != null) DemoStart("bench", BenchDemoDir);
        else Status("The benchmark's film is missing or damaged: Settings > Repair installs it again.", CRed);
    }

    static void BenchFilm()
    {
        if (busy) { Status("Close the game first (STOP), then choose it again.", CAmber); return; }
        if (stopper != null && stopper.IsAlive) { Status("Still stopping: click again in a moment.", CAmber); return; }
        int mission = 12; string title = "Benchmark";
        try
        {
            string dj = File.ReadAllText(Path.Combine(BenchFilmDir, "demo.json"));
            Match m = Regex.Match(dj, "\"mission\"\\s*:\\s*(\\d+)"), n = Regex.Match(dj, "\"name\"\\s*:\\s*\"([^\"]*)\"");
            if (m.Success) mission = int.Parse(m.Groups[1].Value);
            if (n.Success) title = n.Groups[1].Value;
        }
        catch { }
        AdoptNow();
        SaveOptions();
        sessionName = sessionPing = "";
        coopRun = false;
        running = Mode.Play;
        try { Directory.CreateDirectory(DemosDir); File.Delete(BenchFilmFile); } catch { }
        playError = "";
        Background(delegate {
            Dictionary<string, string> env = Env();
            env["PYTHONIOENCODING"] = "utf-8";
            env["PYTHONUNBUFFERED"] = "1";
            env["TN_DEMO"] = "play";
            env["TN_BENCH"] = BenchFilmFile;
            env["TN_BENCH_TITLE"] = title;
            string scene = Path.Combine(BenchFilmDir, "scene.tnmod");
            if (File.Exists(scene)) env["TN_BENCH_SCENE"] = scene; else env.Remove("TN_BENCH_SCENE");
            foreach (string k in new[] { "TN_CLIP_DIR", "TN_LAUNCHER_REQUEST", "TN_BENCH_AVAILABLE", "TN_DEMO_LOOK" }) env.Remove(k);
            Status("Starting the benchmark (Uplink alone, the recorded fight)...", CAmber);
            Process p = Run(PythonExe, "-u \"" + Path.Combine(UplinkDir, "live", "demo_tape.py") + "\" play --bench --tape \"" + BenchTape + "\" --res " + Cfg("window") +
                " --mission MISS" + mission + ".RES", UplinkDir, env, true);
            upLine = "Benchmark running (Uplink alone).";
            SetPhase(Phase.GameUp);
            Status("Benchmark running: hands off until it ends (about 2 minutes). Esc stops it.", CGreen);
            bool said = false;
            while (!stopping && !p.HasExited)
            {
                Thread.Sleep(300);
                if (!said && File.Exists(BenchFilmFile))
                {
                    said = true;
                    string s = BenchLine();
                    if (s != null) Status("Benchmark: " + s + " (Settings > Results).", CGreen);
                    Ui(delegate { RefreshUi(); });
                }
            }
            if (!stopping && !said)
            {
                p.WaitForExit();                                    // (its last lines read: demo_tape.py's ERROR line)
                if (p.ExitCode != 0) Status(playError != "" ? playError : "The benchmark could not start: see the log (Help > Show the log).", CRed);
                else Status("Benchmark not finished: Uplink was closed before the fight ended.", CAmber);
            }
        });
        RefreshUi();
    }

    static string BenchNum(string j, string key)
    {
        Match m = Regex.Match(j, "\"" + key + "\"\\s*:\\s*\"?([^\",}\\r\\n]*)");
        return m.Success ? m.Groups[1].Value.Trim() : "?";
    }

    // "182.4 frames a second on average, 1 % low 121.0", null when there is no result
    // every result kept: Demos\Benchmarks\<its date> film|game.json, a copy of the result file as Uplink wrote it
    static string BenchHistDir { get { return Path.Combine(DemosDir, "Benchmarks"); } }
    static void BenchKeep()
    {
        foreach (string f in new[] { BenchFile, BenchFilmFile })
            try
            {
                if (!File.Exists(f)) continue;
                string j = File.ReadAllText(f), date = BenchNum(j, "date");
                if (date == "" || date == "?") continue;
                Directory.CreateDirectory(BenchHistDir);
                string to = Path.Combine(BenchHistDir, date.Replace(':', '.').Replace('/', '-') + (BenchNum(j, "source") == "film" ? " film" : " game") + ".json");
                if (!File.Exists(to)) File.Copy(f, to);
            }
            catch (Exception e) { Log("benchmark history: " + e.Message); }
    }

    static string BenchLine()
    {
        BenchKeep();
        try
        {
            string f = BenchLatest();
            if (f == null) return null;
            string j = File.ReadAllText(f);
            return BenchNum(j, "fps_avg") + " frames a second on average, 1 % low " + BenchNum(j, "fps_low1") +
                (BenchNum(j, "source") == "film" ? " (Uplink alone)" : " (with the game)");
        }
        catch { return null; }
    }

    // a list of numbers of the result file ("graph_fps": [1, 2.5, ...]); empty when it is not there
    static List<float> BenchList(string j, string key)
    {
        List<float> l = new List<float>();
        Match m = Regex.Match(j, "\"" + key + "\"\\s*:\\s*\\[([^\\]]*)\\]");
        if (!m.Success) return l;
        foreach (string t in m.Groups[1].Value.Split(','))
        {
            float v;
            if (float.TryParse(t.Trim(), NumberStyles.Float, CultureInfo.InvariantCulture, out v)) l.Add(v);
        }
        return l;
    }

    class BenchPanel : Control
    {
        public string J;
        public string Ref;          // a pinned run to compare with (its result), null: none
        static float Num(string j, string key) { float v; return float.TryParse(BenchNum(j, key), NumberStyles.Float, CultureInfo.InvariantCulture, out v) ? v : 0f; }
        public BenchPanel() { SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true); }
        static string Val(string j, string key) { string v = BenchNum(j, key); return v == "" || v == "?" ? "–" : v; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(CBack);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            float k = K, W = Width / k;
            Func<float, float> S = delegate (float v) { return v * k; };
            using (Brush ink = new SolidBrush(CText), dim = new SolidBrush(CDim), soft = new SolidBrush(CSoft), or = new SolidBrush(COrange))
            using (Pen line = new Pen(CLine, 1f))
            using (StringFormat right = new StringFormat(SF) { Alignment = StringAlignment.Far }, mid = new StringFormat(SF) { Alignment = StringAlignment.Center })
            {
                // the head: what was run, and when
                bool film = BenchNum(J, "source") == "film";      // (Uplink alone on the recorded fight; no word: with the game)
                g.DrawString(film ? "BENCHMARK  ·  UPLINK ALONE, THE RECORDED FIGHT" : "BENCHMARK  ·  WITH THE GAME", F95b, or, S(20), S(16), SF);
                string title = BenchNum(J, "title");
                g.DrawString(title == "" || title == "?" ? "Benchmark" : title, F16b, ink, S(20), S(32), SF);
                g.DrawString(Val(J, "date"), F11, dim, new RectangleF(S(W - 220), S(38), S(200), S(16)), right);

                // the average, large, and the four numbers beside it
                using (Font big = Px(44f, 700))
                {
                    string avg = Val(J, "fps_avg");
                    g.DrawString(avg, big, ink, S(18), S(64), SF);
                    float aw = g.MeasureString(avg, big, 9999, SF).Width / k;
                    g.DrawString("frames a second", F12s, soft, S(24 + aw), S(86), SF);
                    g.DrawString("on average", F11, dim, S(24 + aw), S(102), SF);
                    float mine = Num(J, "fps_avg"), his = Ref != null ? Num(Ref, "fps_avg") : 0f;
                    if (mine > 0 && his > 0)
                    {
                        float pc = (mine - his) * 100f / his;
                        using (Brush db = new SolidBrush(pc >= 0 ? CGreen : CRed))
                            g.DrawString((pc >= 0 ? "+" : "−") + Math.Abs(pc).ToString("0.0", CultureInfo.InvariantCulture) + " %  vs. the pinned run (" +
                                his.ToString("0.0", CultureInfo.InvariantCulture) + ")", F12s, db, new RectangleF(S(W - 380), S(86), S(360), S(18)), right);
                        g.DrawString(Val(Ref, "title") + "  ·  " + Val(Ref, "date"), F10, dim, new RectangleF(S(W - 380), S(104), S(360), S(14)), right);
                    }
                }
                string[] names = { "1 % LOW", "0.1 % LOW", "SLOWEST FRAME", "THE GAME ITSELF" };
                string[] vals = { Val(J, "fps_low1"), Val(J, "fps_low01"), Val(J, "ms_worst") + " ms", film ? "–" : Val(J, "game_fps") };
                string[] notes = { "frames a second", "frames a second", "once in the run", film ? "not running in this one" : "fps" };
                if (Ref != null)
                {
                    notes[0] = "pinned: " + Val(Ref, "fps_low1");
                    notes[1] = "pinned: " + Val(Ref, "fps_low01");
                    notes[2] = "pinned: " + Val(Ref, "ms_worst") + " ms";
                }
                float tw = (W - 40 - 3 * 10) / 4f, ty = 134;
                for (int i = 0; i < 4; i++)
                {
                    RectangleF r = new RectangleF(S(20 + i * (tw + 10)), S(ty), S(tw), S(70));
                    using (GraphicsPath p = Round(r, 8 * k))
                    using (Brush b = new SolidBrush(CPanel))
                    { g.FillPath(b, p); g.DrawPath(line, p); }
                    g.DrawString(names[i], F95b, dim, r.X + S(12), r.Y + S(9), SF);
                    g.DrawString(vals[i], F19b, ink, r.X + S(11), r.Y + S(24), SF);
                    g.DrawString(notes[i], F10, dim, r.X + S(12), r.Y + S(51), SF);
                }

                // the run as a curve: frames a second by time (each slice's average; its slowest frame under it)
                RectangleF box = new RectangleF(S(20), S(218), S(W - 40), S(170));
                using (GraphicsPath p = Round(box, 8 * k))
                using (Brush b = new SolidBrush(CPanel))
                { g.FillPath(b, p); g.DrawPath(line, p); }
                g.DrawString("FRAMES A SECOND DURING THE RUN", F95b, dim, box.X + S(12), box.Y + S(9), SF);
                List<float> fps = BenchList(J, "graph_fps"), low = BenchList(J, "graph_fps_low");
                if (fps.Count < 2)
                    foreach (float ms in BenchList(J, "graph_ms")) fps.Add(ms > 0 ? 1000f / ms : 0);   // (a result of an older Uplink)
                RectangleF plot = new RectangleF(box.X + S(44), box.Y + S(32), box.Width - S(58), box.Height - S(56));
                if (fps.Count >= 2)
                {
                    List<float> other = Ref != null ? BenchList(Ref, "graph_fps") : new List<float>();
                    List<float> sorted = new List<float>(fps);
                    sorted.AddRange(other);
                    sorted.Sort();
                    float top = sorted[(int)((sorted.Count - 1) * 0.98f)] * 1.12f;      // (a lone peak does not flatten the curve)
                    float step = top > 400 ? 200 : top > 200 ? 100 : top > 100 ? 50 : top > 40 ? 20 : 10;
                    top = (float)Math.Ceiling(top / step) * step;
                    using (Pen grid = new Pen(CLine, 1f) { DashStyle = DashStyle.Dot })
                        for (float v = 0; v <= top + 0.1f; v += step)
                        {
                            float y = plot.Bottom - plot.Height * v / top;
                            g.DrawLine(v == 0 ? line : grid, plot.X, y, plot.Right, y);
                            g.DrawString(v.ToString("0"), F10, dim, new RectangleF(box.X + S(4), y - S(7), S(34), S(14)), right);
                        }
                    Func<List<float>, PointF[]> pts = delegate (List<float> l) {
                        PointF[] a = new PointF[l.Count];
                        for (int i = 0; i < l.Count; i++)
                            a[i] = new PointF(plot.X + plot.Width * i / (l.Count - 1), plot.Bottom - plot.Height * Math.Min(l[i], top) / top);
                        return a;
                    };
                    if (low.Count == fps.Count)
                        using (Pen pl = new Pen(Mix(COrange, CPanel, 0.35f), 1.2f * k) { LineJoin = LineJoin.Round }) g.DrawLines(pl, pts(low));
                    if (other.Count >= 2)
                        using (Pen po = new Pen(CAmber, 1.3f * k) { LineJoin = LineJoin.Round }) g.DrawLines(po, pts(other));
                    PointF[] a2 = pts(fps);
                    using (GraphicsPath area = new GraphicsPath())
                    {
                        area.AddLines(a2);
                        area.AddLine(plot.Right, plot.Bottom, plot.X, plot.Bottom);
                        area.CloseFigure();
                        using (Brush fill = new LinearGradientBrush(new PointF(0, plot.Y), new PointF(0, plot.Bottom + 1), Color.FromArgb(70, CGreen), Color.FromArgb(0, CGreen)))
                            g.FillPath(fill, area);
                    }
                    using (Pen pf = new Pen(CGreen, 1.6f * k) { LineJoin = LineJoin.Round }) g.DrawLines(pf, a2);
                    float avgv;
                    if (float.TryParse(BenchNum(J, "fps_avg"), NumberStyles.Float, CultureInfo.InvariantCulture, out avgv) && avgv > 0 && avgv < top)
                        using (Pen pa = new Pen(CSoft, 1f) { DashStyle = DashStyle.Dash })
                        {
                            float y = plot.Bottom - plot.Height * avgv / top;
                            g.DrawLine(pa, plot.X, y, plot.Right, y);
                        }
                    string secs = BenchNum(J, "seconds");
                    g.DrawString("0 s", F10, dim, plot.X, plot.Bottom + S(4), SF);
                    g.DrawString(secs + " s", F10, dim, new RectangleF(plot.Right - S(80), plot.Bottom + S(4), S(80), S(14)), right);
                    // the key, on the title's line
                    float kx = box.Right - S(12);
                    Action<string, Color, bool> key = delegate (string t, Color c, bool dash) {
                        float w = g.MeasureString(t, F10, 9999, SF).Width;
                        kx -= w;
                        g.DrawString(t, F10, dim, kx, box.Y + S(9), SF);
                        kx -= S(22);
                        using (Pen pk = new Pen(c, 1.6f * k)) { if (dash) pk.DashStyle = DashStyle.Dash; g.DrawLine(pk, kx, box.Y + S(16), kx + S(16), box.Y + S(16)); }
                        kx -= S(14);
                    };
                    key("the run's average", CSoft, true);
                    if (other.Count >= 2) key("pinned run", CAmber, false);
                    if (low.Count == fps.Count) key("slowest frame", Mix(COrange, CPanel, 0.35f), false);
                    key("average", CGreen, false);
                }
                else g.DrawString("No curve in this result.", F11, dim, plot, mid);

                // what it ran on
                string dl = BenchNum(J, "dlss"), preset = BenchNum(J, "preset");
                g.DrawString(Val(J, "gpu") + "   ·   " + Val(J, "cpu"), F11, soft, new RectangleF(S(20), S(398), S(W - 40), S(16)), SF);
                g.DrawString(Val(J, "size") + "   ·   Uplink " + Val(J, "uplink") + (preset != "" && preset != "?" ? "   ·   " + preset + " preset" : "") +
                    (dl != "" && dl != "?" ? "   ·   DLSS " + dl : "") + (BenchNum(J, "old_school") == "true" ? "   ·   old school look" : "") + "   ·   " + Val(J, "frames") + " frames in " + Val(J, "seconds") + " s",
                    F11, dim, new RectangleF(S(20), S(416), S(W - 40), S(16)), SF);
            }
        }
    }

    static void BenchShow()
    {
        BenchKeep();
        List<string> files = new List<string>();
        try { if (Directory.Exists(BenchHistDir)) files.AddRange(Directory.GetFiles(BenchHistDir, "*.json")); } catch { }
        if (files.Count == 0) { MessageBox.Show(form, "No benchmark has been run yet.\r\n\r\nSettings > Run the benchmark.", TITLE); return; }
        files.Sort(StringComparer.OrdinalIgnoreCase);
        files.Reverse();                                  // (their names start with the date: the newest first)
        const int LW = 250;
        Form d = new Form { Text = "Benchmark results", ClientSize = new Size(LW + 700, 492), FormBorderStyle = FormBorderStyle.FixedDialog,
            MaximizeBox = false, MinimizeBox = false, StartPosition = FormStartPosition.CenterParent, BackColor = CBack, ForeColor = CText,
            Font = form.Font, ShowInTaskbar = false };
        Label head = new Label { Text = "YOUR RUNS", Location = new Point(14, 14), Size = new Size(LW - 20, 16), ForeColor = COrange, BackColor = CBack, Font = F95b };
        d.Controls.Add(head);
        ListBox list = new ListBox { Location = new Point(12, 36), Size = new Size(LW - 12, 400), BackColor = CPanel, ForeColor = CText,
            BorderStyle = BorderStyle.None, IntegralHeight = false, DrawMode = DrawMode.OwnerDrawFixed, ItemHeight = 40 };
        d.Controls.Add(list);
        BenchPanel panel = new BenchPanel { J = "", Location = new Point(LW, 0), Size = new Size(700, 440) };
        d.Controls.Add(panel);
        string pinned = null;
        Dictionary<string, string> text = new Dictionary<string, string>();
        Func<string, string> read = delegate (string f) {
            string t;
            if (!text.TryGetValue(f, out t)) { try { t = File.ReadAllText(f); } catch { t = ""; } text[f] = t; }
            return t;
        };
        list.DrawItem += delegate (object o, DrawItemEventArgs e) {
            if (e.Index < 0 || e.Index >= files.Count) return;
            string f = files[e.Index], t = read(f);
            bool sel = (e.State & DrawItemState.Selected) != 0;
            using (Brush bg = new SolidBrush(sel ? CButton : CPanel)) e.Graphics.FillRectangle(bg, e.Bounds);
            e.Graphics.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            string title = BenchNum(t, "title");
            using (Brush ink = new SolidBrush(CText), dim = new SolidBrush(CDim), am = new SolidBrush(CAmber))
            {
                float x = e.Bounds.X + 8 * K, y = e.Bounds.Y;
                if (f == pinned) { e.Graphics.DrawString("●", F11, am, x, y + 4 * K, SF); x += 14 * K; }
                e.Graphics.DrawString(BenchNum(t, "fps_avg") + " fps   ·   1 % low " + BenchNum(t, "fps_low1"), F11, ink, x, y + 4 * K, SF);
                e.Graphics.DrawString(BenchNum(t, "date") + "   " + (title == "" || title == "?" ? "Benchmark" : title), F10, dim,
                    new RectangleF(x, y + 21 * K, e.Bounds.Right - x - 4 * K, 15 * K), SF);
            }
        };
        foreach (string f in files) list.Items.Add(Path.GetFileNameWithoutExtension(f));
        Tile again = new Tile("Run it again", null, CButton, CButtonLine, CText) { Location = new Point(LW + 20, 446), Size = new Size(124, 34), Small = true };
        Tile pin = new Tile("Pin to compare", null, CButton, CButtonLine, CText) { Location = new Point(LW + 154, 446), Size = new Size(140, 34), Small = true };
        Tile del = new Tile("Delete", null, CButton, CButtonLine, CText) { Location = new Point(LW + 304, 446), Size = new Size(90, 34), Small = true };
        Tile close = new Tile("Close", null, CButton, CButtonLine, CText) { Location = new Point(LW + 700 - 20 - 110, 446), Size = new Size(110, 34), Small = true };
        Label tip = new Label { Text = "", Location = new Point(12, 446), Size = new Size(LW - 12, 36), ForeColor = CDim, BackColor = CBack, Font = F10 };
        d.Controls.Add(tip);
        Action show = delegate {
            int i = list.SelectedIndex;
            if (i < 0 || i >= files.Count) return;
            string f = files[i], t = read(f);
            panel.J = t;
            panel.Ref = pinned != null && pinned != f ? read(pinned) : null;
            panel.Invalidate();
            bool film = BenchNum(t, "source") == "film";
            again.Visible = film ? BenchFilmOk(BenchFilmDir) : DemoRead(BenchDemoDir, "bench") != null;   // (its files gone: no key)
            again.Enabled = !busy;
            pin.Text = f == pinned ? "Unpin" : "Pin to compare";
            pin.Invalidate();
            tip.Text = pinned == null ? "Pin a run, then click another: both curves and the difference are shown." : "● the pinned run. Click another to compare.";
            list.Invalidate();
        };
        list.SelectedIndexChanged += delegate { show(); };
        again.Click += delegate {
            int i = list.SelectedIndex;
            bool film = i >= 0 && BenchNum(read(files[i]), "source") == "film";
            d.Close();
            if (film) BenchFilm(); else DemoStart("bench", BenchDemoDir);
        };
        pin.Click += delegate {
            int i = list.SelectedIndex;
            if (i < 0) return;
            pinned = files[i] == pinned ? null : files[i];
            show();
        };
        del.Click += delegate {
            int i = list.SelectedIndex;
            if (i < 0) return;
            if (MessageBox.Show(d, "Delete this result?\r\n\r\n" + list.Items[i] + "\r\n\r\nIt goes to the Recycle Bin.", TITLE, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            string f = files[i];
            if (!ToRecycleBin(f, d.Handle)) return;
            // (the two "last result" files are its source: gone with it, or it would be kept again)
            foreach (string last in new[] { BenchFile, BenchFilmFile })
                try { if (File.Exists(last) && BenchNum(File.ReadAllText(last), "date") == BenchNum(read(f), "date")) File.Delete(last); } catch { }
            if (f == pinned) pinned = null;
            files.RemoveAt(i);
            list.Items.RemoveAt(i);
            if (files.Count == 0) { d.Close(); return; }
            list.SelectedIndex = Math.Min(i, files.Count - 1);
        };
        close.Click += delegate { d.Close(); };
        d.Controls.Add(again);
        d.Controls.Add(pin);
        d.Controls.Add(del);
        d.Controls.Add(close);
        d.KeyPreview = true;
        d.KeyDown += delegate (object o, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) d.Close(); };
        Dpi(d);
        list.ItemHeight = (int)Math.Round(40 * K);
        list.SelectedIndex = 0;
        d.ShowDialog(form);
        d.Dispose();
        RefreshUi();
    }

    static void DemoMenu(ContextMenuStrip m)
    {
        ToolStripMenuItem dm = new ToolStripMenuItem("Demos and benchmark");
        if (DemoRead(BenchDemoDir, "bench") != null)                // (data\benchmark: not in the releases, only where it was laid)
            dm.DropDownItems.Add("Full benchmark, with the game (slower to start)", null, delegate { DemoStart("bench", BenchDemoDir); });
        dm.DropDownItems.Add("Benchmark results", null, delegate { BenchShow(); });
        dm.DropDownItems.Add(new ToolStripSeparator());
        dm.DropDownItems.Add("Record a demo (the mission chosen in START AT)", null, delegate { DemoStart("rec", null); });
        ToolStripMenuItem pl = new ToolStripMenuItem("Play a demo"), be = new ToolStripMenuItem("Benchmark a demo");
        foreach (string d in DemoDirs())
        {
            string dir = d;
            pl.DropDownItems.Add(Path.GetFileName(dir), null, delegate { DemoStart("play", dir); });
            be.DropDownItems.Add(Path.GetFileName(dir), null, delegate { DemoStart("bench", dir); });
        }
        pl.Enabled = be.Enabled = pl.DropDownItems.Count > 0;
        ToolStripMenuItem wa = new ToolStripMenuItem("Watch a demo (pause, rewind, speed)");
        List<string> films = DemoDirs();
        if (DemoRead(BenchDemoDir, "play") != null) films.Insert(0, BenchDemoDir);
        foreach (string d in films)
        {
            string dir = d;
            if (!File.Exists(Path.Combine(dir, "tape.gz"))) continue;
            wa.DropDownItems.Add(dir == BenchDemoDir ? "The benchmark's fight" : Path.GetFileName(dir), null, delegate { DemoWatch(dir); });
        }
        wa.Enabled = wa.DropDownItems.Count > 0;
        dm.DropDownItems.Add(wa);
        dm.DropDownItems.Add(pl);
        dm.DropDownItems.Add(be);
        dm.DropDownItems.Add("Open the Demos folder", null, delegate { Directory.CreateDirectory(DemosDir); Process.Start("explorer.exe", "\"" + DemosDir + "\""); });
        m.Items.Add(dm);
    }

    // the [sdl] lines of the game's conf in live mode: the game windowed, Uplink's size (the editions start DOSBox
    // fullscreen, and a fullscreen DOSBox comes back over Uplink at each video mode change): on the menus the bridge
    // reads the game's screen from this window
    static string[] LiveSdl()
    {
        // (drawn by software: with Direct3D or OpenGL NVIDIA's overlay hooked this hidden window, and its notification
        // came out in the picture Uplink copies, pixelated. The output is named too: TN+'s own conf says opengl when
        // its scaling is "sharp", and the texture renderer is then ignored)
        // (the sound: the editions let SDL pick its block, and WASAPI gave 480 frames, 10 ms, with 25 ms ahead: a busy PC
        // (Uplink drawing, the game running and firing) missed a block now and then and the sound crackled. A whole
        // 1024-frame block and 60 ms ahead: ~35 ms later, no gaps)
        return new[] { "[sdl]", "fullscreen = false", "output = texturenb", "texture_renderer = software",
            "windowresolution = " + (Cfg("window") == "native" || Cfg("window") == "" ? "1696x960" : Cfg("window")),
            "[mixer]", "negotiate = false", "blocksize = 1024", "prebuffer = 60" };
    }

    static void OpenSandbox()
    {
        string sb = SandboxDir(Game());
        if (sb == null) { Status("No game found: pick it on the Play page (Change).", CRed); return; }
        try
        {
            Directory.CreateDirectory(sb);
            if (!Directory.Exists(SandboxData(sb))) Status("The copy is made when the map viewer opens with the mission editor on.", CText);
            Process.Start("explorer.exe", "\"" + sb + "\"");
        }
        catch (Exception e) { Status("The copy's folder could not be opened: " + e.Message, CRed); }
    }

    static void ResetSandbox()
    {
        string sb = SandboxDir(Game());
        if (sb == null) { Status("No game found: pick it on the Play page (Change).", CRed); return; }
        if (busy) { Status("Close the map viewer and the game first, then reset the copy.", CRed); return; }
        if (!Ask("Reset the mission editor's copy? Every mission you changed or made in the editor is lost.\n\n" +
                 (legacyEdits ? "Your game is not touched: what an earlier beta's editor changed in it stays as it is. The .tnmod files you exported are kept."
                              : "Your game is not touched, and the .tnmod files you exported are kept."))) return;
        bool ok = DeleteOwnDir(EditorPlayDir) & DeleteOwnDir(sb);
        Status(ok ? "Copy reset: the map viewer makes a new one from your game." : "The copy could not be reset (a file in use?): close the game, then try again.", ok ? CGreen : CRed);
    }

    // The game's menus come whole in its picture when this launcher started the game (wide_menus = 1 in its TNPlus.ini,
    // also for a game it started earlier and finds still running): Uplink then keeps their 4:3 itself. A game the
    // player started himself keeps his TN+'s own way (1.2.5 narrows the menus in the picture by default): Uplink shows
    // that picture over its whole window, as it always did.
    static bool wholeMenus = false, ownGame = false;

    static bool WholeMenusIni(string dir)
    {
        try
        {
            string ini = Path.Combine(dir, "TNPlus.ini");
            if (!File.Exists(ini)) return false;
            foreach (string l in File.ReadAllLines(ini))
                if (Regex.IsMatch(l, @"^\s*wide_menus\s*=\s*1\s*$")) return true;
        }
        catch (Exception) { }
        return false;
    }

    static Dictionary<string, string> Env()
    {
        Dictionary<string, string> env = new Dictionary<string, string>();
        env["TN_MENUS43"] = wholeMenus ? "1" : "0";
        env["GODOT"] = GodotExe;
        env["TN_GAME_DIR"] = Game();
        env["TN_MOUSE_SENS"] = Cfg("mouse");
        env["TN_INVERT_Y"] = Cfg("invert_y");
        env["TN_KEY_FREELOOK"] = FreelookScan().ToString("X2");
        env["TN_KEY_OLDSCHOOL"] = OldKey();
        env["TN_KEY_SHARP"] = SharpKey();
        env["TN_KEY_SHOT"] = ShotKey();
        env["TN_KEY_FPS"] = FpsKey();
        env["TN_KEY_RECORD"] = RecordKey();
        env["TN_UPLINK_VERSION"] = VERSION;
        env["TN_KEY_PHOTO"] = PhotoKey();
        env["TN_KEY_MENU"] = MenuKey();
        env["TN_HUD_COLOURS"] = Cfg("hud_colours") == "0" ? "0" : "1";
        env["TN_EDITOR"] = Cfg("mission_editor") == "1" ? "1" : "0";
        // the editor's copy of the game's data (see SandboxDir): its folder made here, Godot fills it
        string sandbox = Cfg("mission_editor") == "1" ? SandboxDir(Game()) : null;
        if (sandbox != null)
            try { Directory.CreateDirectory(sandbox); env["TN_SANDBOX_DIR"] = sandbox; }
            catch (Exception e) { Log("the mission editor's copy: " + e.Message); }
        env["TN_SKIP_INTRO"] = Cfg("skip_intro") == "1" ? "1" : "0";
        env["TN_OWN_LOOK"] = Cfg("instant_look") == "0" ? "0" : "1";
        env["TN_BINDS"] = Binds();
        env["TN_CROSSHAIR"] = Cfg("crosshair");
        env["TN_RUN"] = Cfg("shift_run") == "1" ? "1" : "0";
        env["TN_FPS"] = Cfg("fps_counter") == "1" ? "1" : "0";
        env["TN_FPS_CAP"] = Cfg("fps_cap") == "" ? "0" : Cfg("fps_cap");
        env["TN_OLDSCHOOL"] = Cfg("old_school") == "1" ? "1" : "0";
        env["TN_GFX_PRESET"] = PresetNow();                    // (the Esc menu's Graphics page shows it)
        env["TN_WATER_RIPPLES"] = Ripples() ? "1" : "0";
        env["TN_NO_PAD"] = Cfg("gamepad") == "1" ? "0" : "1";
        env["TN_ORDER_WHEEL"] = Cfg("order_wheel") == "1" ? "1" : "0";
        env["TN_STRICT_ORDERS"] = Cfg("strict_orders") == "0" ? "0" : "1";
        env["TN_ROUTES"] = Cfg("squad_routes") == "0" ? "0" : "1";
        // the game's own window out of sight while Uplink draws the mission (live\game_window.py): by itself, where showing
        // it slows the game down (a small graphics chip); hide_window = 1 in this launcher's ini: always, 0: never. Never
        // the window of a game the player started himself
        env["TN_HIDE_WINDOW"] = attachPid > 0 || Cfg("hide_window") == "0" ? "0" : Cfg("hide_window") == "1" ? "1" : "auto";
        // (this launcher closed during a game, then Uplink's window: the bridge closes the game, as Live does here)
        env["TN_LAUNCHER"] = attachPid > 0 ? "" : MarkName();
        // Cheats: the bridge's noclip (live\noclip.py; a solo mission only), on TN+'s noclip key, flown with the player's
        // own keys for Forward, Back and the two Sidesteps
        env["TN_CHEATS"] = Cheats() ? "1" : "0";
        if (Cheats())
        {
            if (cmds.Count == 0) ControlsLoad();
            Func<string, int, string> key = (id, def) => { Cmd c = FindCmd(id); return (c != null && c.Sc > 0 ? c.Sc : def).ToString("X2"); };
            env["TN_KEY_NOCLIP"] = key("noclip", 0x16);
            env["TN_NOCLIP_KEYS"] = key("fwd", 0x11) + "," + key("back", 0x2D) + "," + key("sidel", 0x2C) + "," + key("sider", 0x2E);
        }
        AccessEnv(env);
        // the music device and whether the AWE32 ROM is there: shown by Uplink's menu (Options), changed there for the
        // game's next start (taken over in AdoptGameSettings, which writes it to the TNPlus.ini files)
        env["TN_MUSIC"] = MUSIC[Music()];
        env["TN_AWE32"] = AweOk(Path.Combine(TnpDir, AWE_FILE)) || AweOk(Path.Combine(TnpCoopDir, AWE_FILE)) ? "1" : "0";
        env["TN_ORDER_KEY"] = OrderKey();
        env["TN_ORDER_PANES"] = string.Join(",", Array.ConvertAll(Panes(), x => x.ToString()));
        env["TN_ORDER_TAP_GROUND"] = Num("tap_ground", 1, -1, ORDERS.Length - 1).ToString();
        env["TN_ORDER_TAP_ENEMY"] = Num("tap_enemy", 0, -1, ORDERS.Length - 1).ToString();
        env["TN_ORDER_TAP_MS"] = Num("tap_ms", TAP_MS0, 100, 350).ToString();
        env["TN_ORDER_DEAD"] = Num("wheel_dead", DEAD0, 24, 104).ToString();
        foreach (string fx in FX) env["TN_FX_" + fx.ToUpperInvariant()] = Cfg("fx_" + fx) == "0" ? "0" : "1";
        // (the thick smoke and the water's mirror: set in Uplink's Esc menu only for now, on unless turned off there)
        foreach (string fx in new[] { "smoke", "mirror" }) env["TN_FX_" + fx.ToUpperInvariant()] = Cfg("fx_" + fx) == "0" ? "0" : "1";
        env["TN_FX_OWN_BODY"] = env["TN_FX_LOOK_DOWN"];        // (his legs and feet come with the deeper look: one switch)
        // co-op changes of 12/12/2026 not yet proven in a real game, each on by default; "= 0" in this launcher's
        // settings (in this launcher's own TerraNovaUplink.ini, next to its exe, written with the launcher closed: SaveCfg
        // rewrites it) turns one off (live/coop_zones.py, coop_guest.py, scripts/coop_feel.gd...)
        foreach (string[] sw in new[] {
            new[] { "coop_zones", "TN_COOP_ZONES" }, new[] { "coop_zones_fine", "TN_COOP_ZONES_FINE" }, new[] { "coop_walk_lead", "TN_COOP_WALK_LEAD" },
            new[] { "coop_beams_missed", "TN_COOP_BEAMS_MISSED" }, new[] { "coop_host_look_down", "TN_COOP_HOST_LOOK_DOWN" },
            new[] { "coop_spec_subv", "TN_COOP_SPEC_SUBV" }, new[] { "coop_spec_marks", "TN_COOP_SPEC_MARKS" },
            // (the second session's list, 12/12/2026 evening: coop_spec_view.py, coop_hud.gd, viewer.gd, coop_zones.py,
            // subtitles.py, coop_guest.py, coop_motion.gd, coop_gun_flash.py)
            new[] { "coop_spec_box", "TN_COOP_SPEC_BOX" }, new[] { "coop_marks_steady", "TN_COOP_MARKS_STEADY" },
            new[] { "coop_pause_rebase", "TN_COOP_PAUSE_REBASE" }, new[] { "coop_brain_square", "TN_COOP_BRAIN_SQUARE" },
            new[] { "coop_mute_own_suit", "TN_COOP_MUTE_OWN_SUIT" }, new[] { "coop_clean_cockpit", "TN_COOP_CLEAN_COCKPIT" },
            new[] { "coop_beam_follow", "TN_COOP_BEAM_FOLLOW" }, new[] { "coop_gun_flash_air", "TN_COOP_GUN_FLASH_AIR" },
            new[] { "coop_host_face", "TN_COOP_HOST_FACE" }, new[] { "coop_gck_thread", "TN_COOP_GCK_THREAD" },
            // (13/12/2026: coop-guards, far-lod, b5-fr, guest-keys, guest-sky, m22-fail, m38-eye)
            new[] { "coop_x_guard", "TN_COOP_X_GUARD" }, new[] { "coop_scan_cache", "TN_COOP_SCAN_CACHE" },
            new[] { "coop_zones_tol", "TN_COOP_ZONES_TOL" }, new[] { "lod_hyst", "TN_LOD_HYST" }, new[] { "steep_hyst", "TN_STEEP_HYST" },
            new[] { "sky_glide", "TN_SKY_GLIDE" }, new[] { "coop_lead_settle", "TN_COOP_LEAD_SETTLE" },
            new[] { "coop_cut_own_voice", "TN_COOP_CUT_OWN_VOICE" }, new[] { "coop_keys_ext", "TN_COOP_KEYS_EXT" },
            new[] { "timer_1ms", "TN_TIMER_1MS" }, new[] { "turn_log", "TN_TURN_LOG" },
            new[] { "coop_pose_place", "TN_COOP_POSE_PLACE" }, new[] { "coop_stuck_hold", "TN_COOP_STUCK_HOLD" }, new[] { "sky_steady", "TN_SKY_STEADY" },
            new[] { "coop_beam_anchor", "TN_COOP_BEAM_ANCHOR" }, new[] { "coop_unit_settle", "TN_COOP_UNIT_SETTLE" },
            new[] { "coop_eye_fresh", "TN_COOP_EYE_FRESH" }, new[] { "fail_box", "TN_FAIL_BOX" },
            // (13/12/2026: guest-laser, live/coop_gun_flash.py, scripts/coop_motion.gd)
            new[] { "coop_gun_flash_hist", "TN_COOP_GUN_FLASH_HIST" }, new[] { "coop_gun_pin", "TN_COOP_GUN_PIN" },
            // (13/12/2026: guest-motion, live/bridge_beat.py, scripts/coop_view.gd)
            new[] { "bridge_beat", "TN_BRIDGE_BEAT" }, new[] { "coop_view_beat", "TN_COOP_VIEW_BEAT" },
            new[] { "coop_view_order", "TN_COOP_VIEW_ORDER" },
            // (13/12/2026: fog-distance, far-render, guest-misc, spectator: tn_haze.gdshaderinc, viewer.gd, coop_net.gd,
            // coop_rate.gd; and the review's fixes: far_pose_keep, far_pose_hz, live/bridge_beat.py, coop_gun_flash.py)
            new[] { "object_haze", "TN_OBJECT_HAZE" }, new[] { "far_pose", "TN_FAR_POSE" }, new[] { "steep_sprites", "TN_STEEP_SPRITES" },
            new[] { "roll_horizon", "TN_ROLL_HORIZON" }, new[] { "coop_avatar_retry", "TN_COOP_AVATAR_RETRY" },
            new[] { "coop_rate_held", "TN_COOP_RATE_HELD" }, new[] { "far_pose_keep", "TN_FAR_POSE_KEEP" },
            new[] { "far_pose_hz", "TN_FAR_POSE_HZ" }, new[] { "bridge_gap_adapt", "TN_BRIDGE_GAP_ADAPT" },
            new[] { "coop_gun_now", "TN_COOP_GUN_NOW" }, new[] { "coop_gun_flash_own", "TN_COOP_GUN_FLASH_OWN" },
            // (13/12/2026: v55-host-pause-view, live/fail_box.py plain_pause: the game's pause keeps Uplink's view)
            new[] { "pause_view", "TN_PAUSE_VIEW" },
            // (13/12/2026: v55-walk-glide, viewer.gd far_near_walk)
            new[] { "far_pose_near", "TN_FAR_POSE_NEAR" },
            // (13/12/2026: v55-view-drift, live/eye_hold.py: the view's eye kept while the suit stands still)
            new[] { "eye_hold", "TN_EYE_HOLD" } })
            if (Cfg(sw[0]) == "0") env[sw[1]] = "0";
        // "far_pose = steps": the far suits the game poses keep its poses, those out of its view walk in full (viewer.gd)
        if (Cfg("far_pose") == "steps") env["TN_FAR_POSE"] = "steps";
        // off unless "key = 1": the guest's suit down only while his Crouch key is held (live/coop_crouch.py, host's bridge)
        if (Cfg("coop_crouch_hold") == "1") env["TN_COOP_CROUCH_HOLD"] = "1";
        // online, views a second to the guest at most: 40 unless coop_view_hz says 41 to 120 (a fast link; off unless
        // set, unproven in a real session: live_bridge.py COOP_VIEW_HZ, scripts/coop_rate.gd)
        int viewHz;
        if (int.TryParse(Cfg("coop_view_hz"), out viewHz) && viewHz > 40 && viewHz <= 120) env["TN_COOP_VIEW_HZ"] = viewHz.ToString();
        return env;
    }

    // ------------------------------------------------------------------ checks before starting
    class Proc { public int Id; public string Name, Cmd, Exe; public DateTime Start; }

    static List<Proc> Procs() { return Procs("Name = 'python.exe' OR Name LIKE 'Godot%' OR Name = 'dosbox-staging.exe' OR Name = 'TNPlus.exe'"); }

    static List<Proc> Procs(string where)
    {
        List<Proc> l = new List<Proc>();
        try
        {
            using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT ProcessId, Name, CommandLine, ExecutablePath, CreationDate FROM Win32_Process WHERE " + where))
                foreach (ManagementObject o in s.Get())
                {
                    Proc q = new Proc { Id = Convert.ToInt32(o["ProcessId"]), Name = (string)o["Name"] ?? "", Cmd = (string)o["CommandLine"] ?? "", Exe = (string)o["ExecutablePath"] ?? "" };
                    try { q.Start = ManagementDateTimeConverter.ToDateTime((string)o["CreationDate"]).ToUniversalTime(); } catch { }
                    l.Add(q);
                }
        }
        catch (Exception e) { Log("process list: " + e.Message); }
        return l;
    }

    // ---- what belongs to THIS install. Only that is counted, asked about or closed: what this launcher started (each
    // one's pid and start time kept in components\logs\started.txt, so that a launcher closed and opened again still
    // knows them; the start time tells a pid Windows gave again to another program), and what runs from its own
    // components folder (Uplink's Godot and bridge, TN+, the game's DOSBox started with our conf). A program of the same
    // name run from anywhere else (another copy of Uplink, a test, the player's own TN+) is never ours: never closed.
    static readonly object startedLock = new object();
    static string StartedFile { get { return Path.Combine(Comp, "logs", "started.txt"); } }

    static void Track(Process p)
    {
        try
        {
            DateTime s = StartUtc(p.Id);
            long t = s != DateTime.MinValue ? s.Ticks : p.StartTime.ToUniversalTime().Ticks;
            lock (startedLock)
            {
                List<string> keep = new List<string>();
                foreach (string l in Started())
                {
                    string[] f = l.Split(' ');
                    int id; long lt;
                    if (f.Length >= 2 && int.TryParse(f[0], out id) && long.TryParse(f[1], out lt) && Alive(id, lt)) keep.Add(l);
                }
                keep.Add(p.Id + " " + t + " " + Path.GetFileName(p.StartInfo.FileName));
                File.WriteAllLines(StartedFile, keep.ToArray());
            }
        }
        catch (Exception e) { Log("started.txt: " + e.Message); }
    }

    static string[] Started()
    {
        try { return File.Exists(StartedFile) ? File.ReadAllLines(StartedFile) : new string[0]; } catch { return new string[0]; }
    }

    static bool SameStart(DateTime a, long ticks) { return Math.Abs((a - new DateTime(ticks, DateTimeKind.Utc)).TotalSeconds) < 1.5; }

    // (a program run as administrator: an access refused is not "exited"; its start time still tells a reused pid)
    static bool Alive(int id, long ticks)
    {
        try
        {
            DateTime start;
            int st = ProcState(id, out start);
            if (st == 0) return false;
            if (start != DateTime.MinValue) return SameStart(start, ticks);
            if (st == -1) return false;     // (not even its wait given: a protected program, never one of ours)
            return true;                    // (running, its start unknown: kept; Tracked still checks it)
        }
        catch { return false; }
    }

    static bool Tracked(Proc p)
    {
        if (p.Start == DateTime.MinValue) return false;
        foreach (string l in Started())
        {
            string[] f = l.Split(' ');
            int id; long t;
            if (f.Length >= 2 && int.TryParse(f[0], out id) && id == p.Id && long.TryParse(f[1], out t) && SameStart(p.Start, t)) return true;
        }
        return false;
    }

    static string CompSlash { get { return Path.GetFullPath(Comp).TrimEnd('\\') + "\\"; } }

    static bool Mine(Proc p)
    {
        string c = CompSlash;
        return Tracked(p) || p.Exe.StartsWith(c, StringComparison.OrdinalIgnoreCase) || p.Cmd.IndexOf(c, StringComparison.OrdinalIgnoreCase) >= 0;
    }

    static bool IsLive(Proc p)
    {
        return (p.Name.StartsWith("Godot", StringComparison.OrdinalIgnoreCase) && p.Cmd.Contains("--live")) ||
               (p.Name == "python.exe" && (p.Cmd.Contains("live_bridge.py") || p.Cmd.Contains("mission_play.py")));
    }

    // a DOSBox of another copy of Uplink (its own components\tnplus): that copy's, never attached to nor closed
    static bool OtherCopysGame(Proc p)
    {
        return !Mine(p) && Regex.IsMatch(p.Cmd + " " + p.Exe, @"\\components\\tnplus(_coop)?\\", RegexOptions.IgnoreCase);
    }

    // the player's own Terra Nova (started with his TN+ or the store's launcher: a DOSBox with the game's conf): PLAY
    // attaches to it, as before. Another DOSBox (another game, a test) is nobody's business here
    static bool PlayersGame(Proc p)
    {
        return p.Name == "dosbox-staging.exe" && !Mine(p) && !OtherCopysGame(p) && p.Cmd.IndexOf("dosbox_terranova", StringComparison.OrdinalIgnoreCase) >= 0;
    }

    static int attachPid = 0;                                  // the player's own game PLAY attached to (0: none)

    // the game this launch reads: ours (started with the conf of dir), else the player's game PLAY attached to
    static Proc TheGame(string dir)
    {
        List<Proc> ps = Procs("Name = 'dosbox-staging.exe'");
        Proc g = ps.Find(p => Mine(p) && p.Cmd.IndexOf(dir + "\\", StringComparison.OrdinalIgnoreCase) >= 0);
        return g ?? ps.Find(p => Mine(p)) ?? (attachPid > 0 ? ps.Find(p => p.Id == attachPid) : null);
    }

    static bool GameOpen() { return Procs("Name = 'dosbox-staging.exe'").Exists(p => Mine(p) || (attachPid > 0 && p.Id == attachPid)); }

    // Uplink's local ports, by what is started: PLAY (viewer.gd 47821 / 47823, the bridge 47824), HOST (those and the
    // co-op's 47834 / 47841), JOIN (the guest window's 47831 / 47832 / 47834 / 47836). A program that is not ours
    // holding one of them would take the packets of this launch: the only case where another copy really conflicts
    static readonly int[] PLAY_PORTS = { 47821, 47823, 47824 }, HOST_PORTS = { 47821, 47823, 47824, 47834, 47841 },
                          JOIN_PORTS = { 47831, 47832, 47834, 47836 };

    [DllImport("iphlpapi.dll")]
    static extern uint GetExtendedUdpTable(IntPtr table, ref int size, bool order, int af, int cls, int reserved);

    static List<int> PortHolders(int[] ports)
    {
        List<int> l = new List<int>();
        int size = 0;
        GetExtendedUdpTable(IntPtr.Zero, ref size, false, 2, 1, 0);           // AF_INET, UDP_TABLE_OWNER_PID
        size += 4096;
        IntPtr t = Marshal.AllocHGlobal(size);
        try
        {
            if (GetExtendedUdpTable(t, ref size, false, 2, 1, 0) != 0) return l;
            int n = Marshal.ReadInt32(t);
            for (int i = 0; i < n; i++)
            {
                int port = Marshal.ReadInt32(t, 4 + i * 12 + 4), pid = Marshal.ReadInt32(t, 4 + i * 12 + 8);
                port = ((port & 0xFF) << 8) | ((port >> 8) & 0xFF);
                if (Array.IndexOf(ports, port) >= 0 && !l.Contains(pid)) l.Add(pid);
            }
        }
        catch (Exception e) { Log("port list: " + e.Message); }
        finally { Marshal.FreeHGlobal(t); }
        return l;
    }

    // the folder another copy runs from, by its name only (never the whole path: it is shown and may be logged)
    static string FolderName(Proc p)
    {
        // an installed copy: the folder that holds its components\. Else the copy's folder as its command line names
        // it (a bridge run by another Python: the folder of live\live_bridge.py; a Godot: its --path), else the exe's
        foreach (string s in new[] { p.Exe, p.Cmd })
        {
            Match m = Regex.Match(s, @"(?:^|[\\/""])([^\\/""]+)[\\/]components[\\/]", RegexOptions.IgnoreCase);
            if (m.Success) return m.Groups[1].Value.Trim();
        }
        Match q = Regex.Match(p.Cmd, @"""([^""]+)[\\/]live[\\/](?:live_bridge|mission_play|coop_guest)\.py""|(\S+)[\\/]live[\\/](?:live_bridge|mission_play|coop_guest)\.py", RegexOptions.IgnoreCase);
        if (!q.Success) q = Regex.Match(p.Cmd, @"--path\s+(?:""([^""]+)""|(\S+))");
        string f = q.Success ? Leaf(q.Groups[1].Success ? q.Groups[1].Value : q.Groups[2].Value) : "";
        if (f != "" && f != "." && f != "..") return f;
        string e = p.Exe != "" ? Path.GetDirectoryName(p.Exe) : "";
        return e != "" ? Leaf(e) : p.Name;
    }

    static string Leaf(string path)
    {
        path = path.TrimEnd('\\', '/');
        int i = path.LastIndexOfAny(new[] { '\\', '/' });
        return i >= 0 ? path.Substring(i + 1) : path;
    }

    // a program of another install that holds Uplink's ports: what to tell the player (null: none)
    static string PortConflict(int[] ports)
    {
        int me = Process.GetCurrentProcess().Id;
        foreach (int pid in PortHolders(ports))
        {
            if (pid == me || pid == 0) continue;
            Proc q = Procs("ProcessId = " + pid).Find(x => true);
            if (q == null || Mine(q)) continue;
            Log("Uplink's ports are held by " + q.Name + " " + pid + " (folder " + FolderName(q) + "): not ours, left alone");
            return IsLive(q) || q.Name.StartsWith("Godot", StringComparison.OrdinalIgnoreCase) || q.Name == "python.exe"
                ? "Another copy of Uplink is running from \"" + FolderName(q) + "\" and uses the same ports: close it there first."
                : "Another program (" + q.Name + ", in \"" + FolderName(q) + "\") uses Uplink's ports (" + string.Join(", ", Array.ConvertAll(ports, x => x.ToString())) + "): close it first.";
        }
        return null;
    }

    // checks (--running): the programs Preflight looks at, whose each one is, and the message of each start
    static string RunningReport()
    {
        StringBuilder sb = new StringBuilder();
        foreach (Proc p in Procs())
            sb.AppendLine(p.Name + " " + p.Id + ": " + (Mine(p) ? "ours" : OtherCopysGame(p) ? "another copy's game" : PlayersGame(p) ? "the player's game" : "not ours") +
                          (IsLive(p) ? ", live" : "") + ", folder " + FolderName(p));
        sb.AppendLine("play: " + (PortConflict(PLAY_PORTS) ?? "free"));
        sb.AppendLine("host: " + (PortConflict(HOST_PORTS) ?? "free"));
        sb.AppendLine("join: " + (PortConflict(JOIN_PORTS) ?? "free"));
        return sb.ToString().TrimEnd();
    }

    // running: the game is already open (ours, or started by the player with TN+): PLAY attaches to it. HOST needs the
    // game started by its co-op build: one of ours started otherwise is closed first (asked)
    static bool Preflight(bool host, out bool running, bool join = false)
    {
        List<Proc> ps = Procs();
        running = false;
        attachPid = 0;
        // an Uplink or bridge of this install already open (another launch, a launcher closed and opened again): same
        // ports, the new one would not get its packets
        List<Proc> old = ps.FindAll(p => IsLive(p) && Mine(p));
        foreach (Proc p in ps.FindAll(q => IsLive(q) && !Mine(q)))
            Log("another copy's " + p.Name + " " + p.Id + " (folder " + FolderName(p) + "): not ours, left alone");
        if (old.Count > 0)
        {
            if (!Ask("Uplink's live mode is already open (" + old.Count + " program(s)). Close it and start again?"))
            { Status("Close the other Uplink first.", CRed); return false; }
            foreach (Proc p in old) Kill(p.Id);
            Thread.Sleep(1000);
        }
        string clash = PortConflict(join ? JOIN_PORTS : host ? HOST_PORTS : PLAY_PORTS);
        if (clash != null) { Status(clash, CRed); return false; }
        List<Proc> games = ps.FindAll(p => p.Name == "dosbox-staging.exe" && Mine(p));
        List<Proc> his = ps.FindAll(PlayersGame);
        ownGame = games.Count > 0;
        if (host)
        {   // a game started without the co-op build has no co-op code: it must be started again from here
            bool ok = games.Exists(p => p.Cmd.IndexOf(TnpCoopDir + "\\", StringComparison.OrdinalIgnoreCase) >= 0);
            if (!ok && his.Count > 0)
            { Status("Terra Nova is already running, started outside Uplink: save, close it, then click HOST A GAME again.", CRed); return false; }
            if (games.Count > 0 && !ok)
            {
                if (!Ask("Terra Nova is already running, started without the co-op build. Close it and restart it for co-op? (Save your game first.)"))
                { Status("Close the game first.", CRed); return false; }
                foreach (Proc p in games) Kill(p.Id);
                foreach (Proc p in ps.FindAll(q => q.Name == "TNPlus.exe" && Mine(q))) Kill(p.Id);
                Thread.Sleep(1500);
            }
            else running = ok;
        }
        else
        {
            running = games.Count > 0 || his.Count > 0;
            if (games.Count == 0 && his.Count > 0) { attachPid = his[0].Id; Log("the player's own game (DOSBox " + attachPid + ")"); }
        }
        return true;
    }

    // Uplink closed: the game this launcher started goes with it (its DOSBox, started by our TN+ with our conf, then
    // TN+ itself, which ends with it). A game the player started himself, or another copy's, is left alone.
    static bool CloseOurGame()
    {
        bool any = false;
        foreach (Proc p in Procs("Name = 'dosbox-staging.exe'"))
            if (Mine(p))
            {
                any = true;
                try
                {
                    Process d = Process.GetProcessById(p.Id);
                    Log("closing the game (DOSBox " + p.Id + ")");
                    d.CloseMainWindow();
                    if (!d.WaitForExit(3000)) { d.Kill(); d.WaitForExit(3000); }
                }
                catch { }
            }
        Thread.Sleep(500);
        if (any) PruneMstat(Game(), true);
        foreach (Proc p in Procs("Name = 'TNPlus.exe'"))
            if (Mine(p)) Kill(p.Id);
        return any;
    }

    // The game makes a scratch file TNOVA\MSTATnnn.RES at each start (the first free name, octal 000 to 777) and only
    // removes it when it is left by its own menu: closed with its window, as from here, the file stays, and with all
    // 512 names taken the game stays on a black screen. No save needs them. Only with no game running (a running game
    // needs its own), and without insisting where Windows refuses (Program Files)
    static void PruneMstat(string game, bool coop)
    {
        // (any DOSBox at all here, ours or not: another copy's game may use the same game folder. This only puts the
        // cleanup off, it never counts nor closes anything)
        if (string.IsNullOrEmpty(game) || Process.GetProcessesByName("dosbox-staging").Length > 0) return;
        int n = 0;
        foreach (string dir in new[] { Path.Combine(game, "TNOVA"), coop ? Path.Combine(TnpCoopDir, "coop_overlay", "TNOVA") : null,
                                       Path.Combine(EditorPlayDir, "TNOVA") })     // (the mission editor's play: see SandboxPlay)
            try
            {
                if (dir == null || !Directory.Exists(dir)) continue;
                foreach (string f in Directory.GetFiles(dir, "MSTAT???.RES"))
                    if (Regex.IsMatch(Path.GetFileName(f), @"^MSTAT[0-7]{3}\.RES$", RegexOptions.IgnoreCase))
                        try { File.Delete(f); n++; } catch { }
            }
            catch { }
        if (n > 0) Log("removed " + n + " leftover MSTAT file(s) of the game");
    }

    static void Kill(int id)
    {
        try { Process p = Process.GetProcessById(id); Log("closing " + p.ProcessName + " " + id); p.Kill(); p.WaitForExit(3000); } catch { }
    }

    // HOST / JOIN: Steam running AND logged in before Uplink starts its Steam (started too early, while Steam was still
    // starting, it stayed OFFLINE). Test switch TN_TEST_STEAM_WAIT=N: Steam "ready" after N s, never started for real
    static bool SteamUp()
    {
        int test = -1;
        int.TryParse(Environment.GetEnvironmentVariable("TN_TEST_STEAM_WAIT") ?? "", out test);
        bool testing = Environment.GetEnvironmentVariable("TN_TEST_STEAM_WAIT") != null;
        DateTime t0 = DateTime.Now;
        Func<bool> ready = () => testing ? (DateTime.Now - t0).TotalSeconds >= test : SteamReady();
        if (ready()) return true;
        if (!testing && Process.GetProcessesByName("steam").Length == 0)
        {
            Log("Steam isn't running: starting it");
            try { Process.Start("steam://open/main"); } catch { }
        }
        const int wait = 180;                              // (an update of Steam, then the login)
        for (int i = 0; i < wait && !stopping; i++)
        {
            if (i % 5 == 0) Status("Waiting for Steam... start it and log in (" + (wait - i) + " s left).", CAmber);
            Thread.Sleep(1000);
            if (ready()) { Log("Steam ready after " + (i + 1) + " s"); Thread.Sleep(3000); return true; }
        }
        if (!stopping) Status("Steam isn't ready: start it, log in, then click again.", CRed);
        return false;
    }

    // Steam's own: HKCU\Software\Valve\Steam\ActiveProcess, pid (running) and ActiveUser (not 0 once logged in). The
    // values are only compared, never logged or shown
    static bool SteamReady()
    {
        try
        {
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam\ActiveProcess"))
            {
                if (k == null) return false;
                object pid = k.GetValue("pid"), user = k.GetValue("ActiveUser");
                if (!(pid is int) || !(user is int) || (int)pid == 0 || (int)user == 0) return false;
                // Steam started as administrator: HasExited needs rights the launcher has not (access denied, which
                // read as "not running": the friend's launcher waited for Steam until its timeout). The name needs no
                // rights, and also tells a pid of the registry reused by another program
                // ... and its session this launcher's (another Windows user's Steam, fast user switching, is not his)
                using (Process p = Process.GetProcessById((int)pid))
                using (Process me = Process.GetCurrentProcess())
                    return string.Equals(p.ProcessName, "steam", StringComparison.OrdinalIgnoreCase) && p.SessionId == me.SessionId;
            }
        }
        catch { return false; }
    }

    static Process Run(string exe, string args, string dir, Dictionary<string, string> env, bool capture)
    {
        ProcessStartInfo psi = new ProcessStartInfo(exe, args);
        psi.WorkingDirectory = dir;
        psi.UseShellExecute = false;
        if (env != null) foreach (KeyValuePair<string, string> kv in env) psi.EnvironmentVariables[kv.Key] = kv.Value ?? "";
        if (capture)
        {
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = psi.StandardErrorEncoding = Encoding.UTF8;
        }
        Log("> " + Path.GetFileName(exe) + " " + args);
        // The first start of a new exe (Godot just unzipped, TN+ just built) can take seconds: Windows or the antivirus
        // checks it. STOP waits meanwhile (BusyClickIgnored). Access denied: the antivirus said no while it checked,
        // so once more, 2 s later
        Process p;
        starting = true;
        try
        {
            try { p = Process.Start(psi); }
            catch (System.ComponentModel.Win32Exception e)
            {
                if (e.NativeErrorCode != 5 || stopping) throw;
                Log("Windows refused to start " + Path.GetFileName(exe) + ": trying again");
                Thread.Sleep(2000);
                if (stopping) throw;
                p = Process.Start(psi);
            }
        }
        finally { starting = false; }
        if (capture)
        {
            string tag = Path.GetFileNameWithoutExtension(exe).Split('_')[0];
            p.OutputDataReceived += (s, e) => { if (e.Data != null) Line(tag, e.Data); };
            p.ErrorDataReceived += (s, e) => { if (e.Data != null && e.Data.Trim() != "") { lastLineAt = Environment.TickCount; Log(tag + "! " + e.Data); CrashScan(tag, e.Data); } };
            p.BeginOutputReadLine();
            p.BeginErrorReadLine();
        }
        lock (mine) mine.Add(p);
        Track(p);
        return p;
    }

    // Uplink's coop lines (coop_net.gd; on the host they come through the bridge, which started Uplink): the session line
    static readonly Regex COOP = new Regex(@"coop: \[[0-9:]+\] (.*)$");
    static readonly Regex PING = new Regex(@"ping (\d+) ms");

    static void Line(string tag, string l)
    {
        lastLineAt = Environment.TickCount;
        if (l.StartsWith("x ") || l.Trim() == "" || l.StartsWith("Godot Engine") || l.StartsWith("Vulkan")) return;
        Log(tag + ": " + l);
        CrashScan(tag, l);                                                 // (the game or Uplink closed by itself: see CrashScan)
        if (l.StartsWith("ERROR: ")) playError = l.Substring(7);          // (live\mission_play.py: why the mission did not start)
        if (!coopRun) return;                                              // PLAY, MAP VIEWER: no session to show
        Match m = COOP.Match(l);
        string t = m.Success ? m.Groups[1].Value : l;
        Match pm = PING.Match(t);
        if (pm.Success) sessionPing = pm.Groups[1].Value + " ms";
        if (t.Contains("OFFLINE"))
            Session("Steam not available: " + t.Substring(t.IndexOf("OFFLINE") + 7).Trim(), CRed);
        else if (t.Contains("ANOTHER COOP VERSION") || t.Contains("ANOTHER VERSION") || t.Contains("another coop version"))
            Session(UpdCoopText(t), CRed);
        else if (t.Contains("GUEST CONNECTED") || t.Contains("CONNECTED TO HOST"))
        {
            string rest = t.Substring(t.IndexOf("CONNECTED") + 9).Replace("TO HOST", "").Trim();
            int cut = rest.IndexOf("  ");
            sessionName = cut > 0 ? rest.Substring(0, cut) : rest;
            Session((t.Contains("GUEST") ? "Connected: " : "Connected to ") + sessionName, CGreen);
        }
        else if (t.StartsWith("status:") && sessionName != "")
            Session("Connected: " + sessionName, CGreen);
        else if (t.Contains("GUEST JOINING"))
            Session("Your friend is joining...", CAmber);
        else if (t.Contains("CONNECTABLE"))
            Session("Lobby open: invite your friend from the list in Uplink (top right).", CAmber);
        else if (t.Contains("the host left"))
            Session("The host left.", CAmber);
        else if (t.Contains("waiting for an invite") || t.Contains("waiting for a game"))
            Session("Waiting: click JOIN next to your friend in Uplink.", CAmber);
        else if (t.StartsWith("invited "))
            Session("Invite sent to " + t.Substring(8) + ".", CAmber);
        else if (t.StartsWith("guest: entity"))
            Session("Your friend is in the mission" + (sessionName != "" ? " (" + sessionName + ")" : "") + ".", CGreen);
    }

    // ------------------------------------------------------------------ start at a mission
    // A campaign mission is picked by a save: the most advanced one of the game (its squad, pilots and equipment) is
    // copied into a free slot as "UPLINK Mission NN" (PLAY) or "COOP Mission NN" (HOST), its header (resource 1776,
    // read by the game into 0x359708 = the mission's MISSn.RES and 0x35D0EC = the campaign position + 3) set on the
    // picked mission. The player loads it.
    // The list: every mission of the campaign with Cheats on; without, those the player has reached (Reached)
    static void FillMissions()
    {
        int keep = missionBox.Selected;
        List<string> l = new List<string> { "From the game's menus" };
        string g = Game();
        string[] names = g != null ? MissionNames(g) : null;
        int count = Cheats() ? CAMPAIGN.Length : Reached(g);
        for (int i = 0; i < count; i++)
        {
            int n = CAMPAIGN[i];
            string nm = names != null && n - 1 < names.Length && names[n - 1].Trim() != "" ? names[n - 1].Trim() : "MISS" + n;
            l.Add((i + 1).ToString("00") + "   " + nm);
        }
        bool was = loading;
        loading = true;
        missionBox.Items = l;
        missionBox.Selected = keep < l.Count && (keep == 0 || OwnSave(g)) ? keep : 0;   // (no save of his: from the menus, see MakeSave)
        loading = was;
    }

    // a save of the player's own in the game's folder (not one START AT made): what START AT needs (MakeSave)
    static bool OwnSave(string game)
    {
        if (game == null) return false;
        for (int slot = 1; slot <= 9; slot++)
        {
            string f = Path.Combine(game, "TNOVA", "SAVE" + slot.ToString("00") + ".RES");
            if (!File.Exists(f)) continue;
            try
            {
                Res r = Res.Load(f);
                if (Ours(r)) continue;
                if (BitConverter.ToInt32(r.Data(1776), 0) == 0x06EF0018) return true;
            }
            catch { }
        }
        return false;
    }

    // Cheats (off unless asked for, the Play page's switch): START AT lists every mission of the campaign instead of
    // those reached, and Uplink's bridge flies the suit through everything in a solo mission (TN_CHEATS, see Env)
    static bool Cheats() { return Cfg("cheats") == "1"; }

    // How far the player's own saves go in the campaign: the number of the last mission reached (1: the first one, also
    // without any save). The saves START AT makes are not his. A save's header: see MakeSave (the campaign position
    // + 3, counted from 0)
    static int Reached(string game)
    {
        int best = 1;
        if (game == null) return best;
        for (int slot = 1; slot <= 9; slot++)
        {
            string f = Path.Combine(game, "TNOVA", "SAVE" + slot.ToString("00") + ".RES");
            if (!File.Exists(f)) continue;
            try
            {
                Res r = Res.Load(f);
                if (Ours(r)) continue;
                byte[] h = r.Data(1776);
                if (BitConverter.ToInt32(h, 0) == 0x06EF0018) best = Math.Max(best, BitConverter.ToInt32(h, 8) - 2);
            }
            catch { }
        }
        return Math.Min(best, CAMPAIGN.Length);
    }

    static string[] MissionNames(string game)
    {
        try
        {
            Res r = Res.Load(Path.Combine(game, "TNOVA", "DATA", "RESMISS.RES"));
            List<string> l = new List<string>();
            foreach (byte[] f in Res.Frames(r.Data(1706)))
            {
                int z = Array.IndexOf(f, (byte)0);
                l.Add(Encoding.GetEncoding(850).GetString(f, 0, z < 0 ? f.Length : z));
            }
            return l.ToArray();
        }
        catch { return null; }
    }

    // A save as START AT makes them (PLAY's, HOST's, 1.x's lab's): the name that it gives to a save at that mission. The
    // game proposes a save's own name again: one with such a name, but at another mission, is the player's (he played on)
    static bool Ours(Res r)
    {
        string name = Encoding.ASCII.GetString(r.Data(1775)).TrimEnd('\0'), p = Array.Find(OUR_SAVES, s => name.StartsWith(s));
        byte[] h = r.Data(1776);
        int miss = BitConverter.ToInt32(h, 4);                // (not in the campaign: "new 18", "MISS46", from the mission editor of 2.8's betas)
        return p != null && (name == p + (BitConverter.ToInt32(h, 8) - 2).ToString("00") || name == p + "new " + miss || name == p + "MISS" + miss);
    }

    // The slot START AT writes again: its own save, while it is byte for byte what START AT wrote. At the same mission
    // too, one with its name can be the player's: saved there once he had picked his squad and its equipment. Known by
    // the sums of what was written (components\start_at.txt). 2.8.0 kept none: made again here from one of his saves
    // beside it, it has to come out the same (there is nothing in it then that he does not have)
    static string MadeFile { get { return Path.Combine(Comp, "start_at.txt"); } }
    static bool AsMade(string f, List<string> his)
    {
        try
        {
            string sum = Sha256File(f);
            if (URead(MadeFile).Contains(sum)) return true;
            Res r = Res.Load(f);
            string name = Encoding.ASCII.GetString(r.Data(1775)).TrimEnd('\0');
            int index = BitConverter.ToInt32(r.Data(1776), 8) - 3;
            return his.Exists(o => ShaOf(Made(o, index, name)) == sum);
        }
        catch (Exception e) { Log(Path.GetFileName(f) + ": " + e.Message); return false; }   // (not known: left alone)
    }

    // what START AT makes of one of his saves: the same, at that mission, under that name
    static byte[] Made(string save, int index, string label)
    {
        Res r = Res.Load(save);
        byte[] head = (byte[])r.Data(1776).Clone();
        Array.Copy(BitConverter.GetBytes(CAMPAIGN[index]), 0, head, 4, 4);
        Array.Copy(BitConverter.GetBytes(index + 3), 0, head, 8, 4);
        r.Set(1775, Encoding.ASCII.GetBytes(label + "\0"));
        r.Set(1776, head);
        return r.Bytes();
    }

    static string MakeSave(string game, int index, string prefix)
    {
        string dir = Path.Combine(game, "TNOVA"), best = null;
        List<string> his = new List<string>(), ours = new List<string>();
        int bestPos = -1, free = -1;
        for (int slot = 1; slot <= 9; slot++)
        {
            string f = Path.Combine(dir, "SAVE" + slot.ToString("00") + ".RES");
            if (!File.Exists(f)) { if (free < 0) free = slot; continue; }
            try
            {
                Res r = Res.Load(f);
                string name = Encoding.ASCII.GetString(r.Data(1775)).TrimEnd('\0');
                if (Ours(r))
                {
                    if (name.StartsWith(prefix) || (prefix == PLAY_SAVE && name.StartsWith("LAB Mission "))) ours.Add(f);   // (1.x: the lab's)
                    continue;
                }
                byte[] h = r.Data(1776);
                int pos = BitConverter.ToInt32(h, 8);
                if (BitConverter.ToInt32(h, 0) != 0x06EF0018) continue;
                his.Add(f);
                if (pos > bestPos) { bestPos = pos; best = f; }
            }
            catch (Exception e) { Log("SAVE" + slot.ToString("00") + ": " + e.Message); }
        }
        if (best == null)
        {
            Status("To start at a mission, the game needs at least one save of yours (play the first mission and save).", CRed);
            return null;
        }
        string path = ours.Find(f => AsMade(f, his)), was = null;   // our own slot again, else a free one: never a save of yours
        if (path == null && free > 0) path = Path.Combine(dir, "SAVE" + free.ToString("00") + ".RES");
        if (path == null)
        {
            if (SlotFreed()) return MakeSave(game, index, prefix);
            Status("Not started: the 9 save slots are all used. Free one with Saves, next to START AT on the Play page.", CRed);
            return null;
        }
        string label = prefix + (index + 1).ToString("00");
        byte[] made = Made(best, index, label);
        try
        {   // (beside it first: a full disk, a folder that can't be written leave the slot as it was)
            File.WriteAllBytes(path + ".new", made);
            for (int i = 0; ; i++)
                try
                {
                    if (File.Exists(path) && AsMade(path, his)) { was = Sha256File(path); UDelFile(path); }   // (asked again: the game may be saving there)
                    File.Move(path + ".new", path);           // (refused when there is a file)
                    break;
                }
                catch { if (i == 20) throw; Thread.Sleep(50); }   // (an antivirus looking at it)
        }
        catch (Exception e)
        {
            Log("START AT, " + path + ": " + e.Message);
            try { File.Delete(path + ".new"); } catch { }
            Status("Not started: START AT can't write its save in the game's folder" + (DiskFull(e) ? " (the drive is full)" : "") + ". Your saves are as they were.", CRed);
            return null;
        }
        try
        {   // the newest first, without the one just written over: many starts of PLAY do not drive HOST's out
            List<string> sums = new List<string>(URead(MadeFile).Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries));
            sums.Remove(was);
            sums.Insert(0, ShaOf(made));
            if (sums.Count > 18) sums.RemoveRange(18, sums.Count - 18);
            File.WriteAllLines(MadeFile, sums.ToArray());
        }
        catch (Exception e) { Log("start_at.txt: " + e.Message); }   // (the next start takes another slot)
        Log("mission " + (index + 1) + " (MISS" + CAMPAIGN[index] + ".RES) -> " + Path.GetFileName(path) + ", from the save at campaign position " + bestPos);
        return label;
    }

    // PLAY or HOST at a mission with the 9 slots used: the saves are shown there and then, and the start goes on once
    // one is free. (From the start's own thread; no window in the checks: false)
    static bool SlotFreed()
    {
        if (form == null || form.IsDisposed) return false;
        bool freed = false;
        Action a = delegate { freed = Saves("All 9 save slots are used, and START AT needs one.\nPick one and click Delete: a copy is kept, and the game starts."); };
        if (form.InvokeRequired) form.Invoke(a); else a();
        return freed;
    }

    // The game's 9 save slots: one can be deleted to free it (the file goes to components\save backups, not lost).
    // why: what it is opened for (null: by its own button), said over the list; it then closes as a slot is free (true)
    static bool Saves(string why)
    {
        if (!EnsureGame()) return false;
        bool freed = false;
        int top = why != null ? 46 : 0;
        string g = Game();
        string dir = Path.Combine(g, "TNOVA");
        Form d = new Form { Text = "Saves", ClientSize = new Size(460, 300 + top), FormBorderStyle = FormBorderStyle.FixedDialog,
            MaximizeBox = false, MinimizeBox = false, StartPosition = FormStartPosition.CenterParent, BackColor = CBack, ForeColor = CText,
            Font = form.Font, ShowInTaskbar = false };
        if (why != null) d.Controls.Add(new Label { Text = why, Location = new Point(12, 12), Size = new Size(436, 40), ForeColor = CText });
        ListBox list = new ListBox { Location = new Point(12, 12 + top), Size = new Size(436, 220), BackColor = CPanel, ForeColor = CText,
            BorderStyle = BorderStyle.None, Font = Pt(new[] { "Consolas" }, 10f, FontStyle.Regular) };
        d.Controls.Add(list);
        Action fill = delegate {
            list.Items.Clear();
            for (int slot = 1; slot <= 9; slot++)
            {
                string f = Path.Combine(dir, "SAVE" + slot.ToString("00") + ".RES");
                string what = "(empty)";
                if (File.Exists(f))
                    try
                    {
                        Res r = Res.Load(f);
                        what = Encoding.ASCII.GetString(r.Data(1775)).TrimEnd('\0');
                        byte[] h = r.Data(1776);
                        if (BitConverter.ToInt32(h, 0) == 0x06EF0018 && !Ours(r))
                            what += "  (mission " + (BitConverter.ToInt32(h, 8) - 2).ToString("00") + ")";
                    }
                    catch { what = "(unreadable)"; }
                list.Items.Add(slot + "  " + what);
            }
        };
        fill();
        Tile del = new Tile("Delete", null, Color.FromArgb(110, 34, 30), Color.FromArgb(150, 54, 46), CText) { Location = new Point(12, 250 + top), Size = new Size(120, 34), Small = true, Enabled = false };
        list.SelectedIndexChanged += delegate { del.Enabled = list.SelectedIndex >= 0 && File.Exists(Path.Combine(dir, "SAVE" + (list.SelectedIndex + 1).ToString("00") + ".RES")); };
        del.Click += delegate {
            int slot = list.SelectedIndex + 1;
            string f = Path.Combine(dir, "SAVE" + slot.ToString("00") + ".RES");
            if (slot < 1 || !File.Exists(f)) return;
            if (MessageBox.Show(d, "Delete save " + list.SelectedItem + "?\nA copy is kept in components\\save backups.", "Saves",
                MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;
            try
            {
                string bk = Path.Combine(Comp, "save backups");
                Directory.CreateDirectory(bk);
                string to = Path.Combine(bk, "SAVE" + slot.ToString("00") + " " + DateTime.Now.ToString("yyyy-MM-dd HH-mm-ss") + ".RES");
                MoveSave(f, to);
                Log("save " + slot + " deleted (copy: " + to + ")");
                Status("Save " + slot + " deleted: the slot is free.", CGreen);
                freed = true;
                if (why != null) { d.Close(); return; }
            }
            catch (Exception e) { Log("save " + slot + ": " + e.Message); MessageBox.Show(d, e.Message, "Saves"); }
            fill();
            del.Enabled = false;                              // (the list filled again has no save selected)
        };
        d.Controls.Add(del);
        if (why == null)
        {
            Tile copies = new Tile("Copies...", null, CButton, CButtonLine, CText) { Location = new Point(170, 250), Size = new Size(120, 34), Small = true };
            copies.Click += delegate { Copies(d, g); fill(); del.Enabled = false; };
            d.Controls.Add(copies);
        }
        Tile close = new Tile(why != null ? "Cancel" : "Close", null, CButton, CButtonLine, CText) { Location = new Point(328, 250 + top), Size = new Size(120, 34), Small = true };
        close.Click += delegate { d.Close(); };
        d.Controls.Add(close);
        Dpi(d);
        d.ShowDialog(form);
        d.Dispose();
        return freed;
    }

    // ------------------------------------------------------------------ copies of the player's saves
    // A save is hours of play, and nothing brings back one that was written over. SAVE01 to SAVE09.RES of the game's
    // folder, of the co-op games (HOST's game keeps them in its overlay) and of the mission editor's plays (their overlay
    // is emptied by the next one) are copied into components\save backups, in a folder for each: "Steam", "GOG" or "Game",
    // "Co-op", "Mission editor". Only what is new. When: as an update tries the new launcher (CopiesAtUpdate), at the
    // first start of a version, at PLAY and HOST A GAME, after the game, before going back to an older version. The saves
    // are only read here, no copy is ever deleted, and one that can't be made stops nothing: it is said, and tried again
    static string CopiesDir { get { return Path.Combine(Comp, "save backups"); } }
    static string CoopSaves { get { return Path.Combine(TnpCoopDir, "coop_overlay", "TNOVA"); } }
    const string COPY_COOP = "Co-op", COPY_EDITOR = "Mission editor", COPY_TIME = "yyyy-MM-dd HH-mm-ss";
    static Thread copier;
    static volatile string copiesLog = "", copiesSay;         // (what the last round did; what the window still has to say of them: CopiesTick)
    static volatile bool copiesBad;
    static int copiesCalm;                                    // (quarters of a second)

    // One round, waited for ms at most: a drive that doesn't answer holds up neither PLAY nor an update, the round goes on
    // behind and no second one is sent after it. True: every save has its copy
    static bool KeepCopies(string game, int ms, string when)
    {
        if (copier != null && copier.IsAlive) { Log("copies of the saves (" + when + "): the round before is not over"); return false; }
        string why = null;
        copier = new Thread(delegate() {
            int saves = 0, made = 0;
            try { why = CopySaves(game, ref saves, ref made); }
            catch (Exception e) { why = CopyWhy(e); Log("copies of the saves: " + e.Message); }
            copiesLog = "copies of the saves (" + when + "): " + saves + (saves == 1 ? " save, " : " saves, ") + made + " new" + (why != null ? ", not all (" + why + ")" : "");
            Log(copiesLog);
            if (why != null) { copiesBad = true; copiesSay = CopiesMissed(why); }
            else if (!string.IsNullOrEmpty(game))
            {
                copiesBad = false;
                copiesSay = saves == 0 || Cfg("copies_said") == "1" ? null : (saves == 1 ? "Your save is" : "Your " + saves + " saves are") +
                    " now copied to components\\save backups. Saves > Copies puts one back.";
            }
        }) { IsBackground = true };
        copier.Start();
        if (copier.Join(ms)) return why == null;
        Log("copies of the saves (" + when + "): no answer after " + ms / 1000 + " s, not waited for");
        copiesBad = true;
        copiesSay = CopiesMissed("the drive doesn't answer");
        return false;
    }

    static string CopiesMissed(string why) { return "Some saves could not be copied (" + why + "). Uplink tries again at the next PLAY."; }

    static string CopyWhy(Exception e)
    {
        int h = e.HResult & 0xFFFF;
        return DiskFull(e) ? "the drive is full" : h == 0x20 || h == 0x21 ? "another program holds one" : e is UnauthorizedAccessException ? "Windows refuses access" : "see the log";
    }

    // (from UxTick) said once nothing runs and nothing else is said for 2 seconds (a new version has lines of its own, and
    // the rest of its update to install): the first time, how many and where; or what went wrong
    static void CopiesTick()
    {
        string s = copiesSay;
        if (s == null || busy || toast == null || toast.Now != "" || form.WindowState == FormWindowState.Minimized || Cfg("upd_resume") != "") copiesCalm = 0;
        else copiesCalm++;
        if (copiesCalm < 8) return;
        copiesSay = null;
        if (!copiesBad) { Set("copies_said", "1"); SaveCfg(); }
        Status(s, copiesBad ? CAmber : CText);
    }

    // A launcher that an update has just built and tries (--selftest, in components\updates\launcher of an installation).
    // 2.7.1 and later do that before they ask to restart: the saves are copied by then, also for who answers No and goes
    // on with a version whose START AT writes over some of them (up to 2.8.0). Nothing else is written here
    static void CopiesAtUpdate()
    {
        try
        {
            string up = Path.GetDirectoryName(AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\')), comp = Path.GetDirectoryName(up);
            if (!string.Equals(Path.GetFileName(up), "updates", StringComparison.OrdinalIgnoreCase) ||
                !string.Equals(Path.GetFileName(comp), "components", StringComparison.OrdinalIgnoreCase)) return;
            Comp = comp;
            Root = Path.GetDirectoryName(comp);
            Dictionary<string, string> ini = UReadIni(Path.Combine(Root, "TerraNovaUplink.ini"));
            string game;
            if (ini == null) return;
            ini.TryGetValue("game_dir", out game);
            KeepCopies(game, 8000, "update to " + VERSION);
            Console.WriteLine(copiesLog != "" ? copiesLog : "copies of the saves: no answer in time");
        }
        catch { }
    }

    // every save of the three places. What went wrong first, in a few words (null: each has its copy)
    static string CopySaves(string game, ref int saves, ref int made)
    {
        // (the sums of what START AT and Play this mission wrote themselves: nothing of the player's is in it)
        string why = null, start = URead(MadeFile) + " " + SumOf(Path.Combine(EditorPlayDir, "UPLINK_START.RES"));
        int wait = 20;                                        // (tenths of a second in all, for saves held or being written)
        foreach (string[] p in new[] { new[] { game, null }, new[] { Path.GetDirectoryName(CoopSaves), COPY_COOP }, new[] { EditorPlayDir, COPY_EDITOR } })
        {
            string from = null, to = null;
            try { from = Path.GetFullPath(Path.Combine(p[0], "TNOVA")); } catch { }
            if (string.IsNullOrEmpty(p[0]) || from == null || !Directory.Exists(from)) continue;
            for (int slot = 1; slot <= 9; slot++)
                try
                {
                    string f = Path.Combine(from, "SAVE0" + slot + ".RES");
                    if (!File.Exists(f)) continue;
                    DateTime date;
                    byte[] save = ReadSave(f, ref wait, out date);
                    if (save.Length == 0 || start.Contains(ShaOf(save))) continue;
                    if (to == null) to = CopyDir(from, p[1]);
                    if (CopySave(save, date, to, slot)) made++;
                    saves++;
                }
                catch (Exception e) { Log("SAVE0" + slot + ".RES of " + from + " not copied: " + e.Message); why = why ?? CopyWhy(e); }
        }
        return why;
    }

    // A save's bytes, read without being in the way of the game or of another program. One that the game is writing right
    // now lacks its end, where the list of what is in it is: read again for a moment, then taken as it is
    static byte[] ReadSave(string f, ref int wait, out DateTime date)
    {
        while (true)
        {
            byte[] b = null;
            date = File.GetLastWriteTimeUtc(f);
            try
            {
                using (FileStream s = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (MemoryStream m = new MemoryStream()) { s.CopyTo(m); b = m.ToArray(); }
            }
            catch (IOException) { if (wait <= 0) throw; }
            if (b != null && (wait <= 0 || Whole(b) || (DateTime.UtcNow - date).TotalSeconds > 10)) return b;
            wait--;
            Thread.Sleep(100);
        }
    }

    static bool Whole(byte[] save)
    {
        try { Res r = Res.Load(save); return r.Data(1775).Length > 0 && r.Data(1776).Length >= 12; }
        catch { return false; }
    }

    static string SumOf(string f) { try { return File.Exists(f) ? ShaOf(File.ReadAllBytes(f)) : ""; } catch { return ""; } }

    // The folder for the copies of the saves of from (kind: its name, null for a game's). Its README.txt says on its first
    // line where they come from: a player with two copies of the game has a folder for each ("GOG", "GOG 2"), and never
    // takes a save of one for the other's
    static string CopyDir(string from, string kind)
    {
        string ed = kind != null ? null : Edition(Path.GetDirectoryName(from)), name = kind ?? (ed == "STEAM" ? "Steam" : ed == "GOG" ? "GOG" : "Game");
        for (int n = 1; ; n++)
        {
            string dir = Path.Combine(CopiesDir, n == 1 ? name : name + " " + n), readme = Path.Combine(dir, "README.txt"), of = CopiesOf(dir);
            if (of != null && kind == null && !string.Equals(of, from, StringComparison.OrdinalIgnoreCase)) continue;
            Directory.CreateDirectory(dir);
            try { if (!File.Exists(readme)) WriteSave(Encoding.UTF8.GetBytes("\uFEFF" + from + COPIES_README), DateTime.UtcNow, Beside(dir), readme); }
            catch { if (!File.Exists(readme)) throw; }        // (another launcher has just written it)
            return dir;
        }
    }
    const string COPIES_README = "\r\n\r\n" +
        "Copies of the saves in the folder above, made by Terra Nova Uplink. \"SAVE03 2026-12-24 03-10-22.RES\" is slot 3\r\n" +
        "as it was at that moment. Uplink never deletes one.\r\n\r\n" +
        "To put one back: Saves > Copies in Uplink's launcher (Saves is next to START AT). By hand: copy it into that\r\n" +
        "folder, under the name of a slot that is not used (SAVE01.RES to SAVE09.RES).\r\n";

    static string CopiesOf(string dir)
    {
        try { string l = File.ReadAllLines(Path.Combine(dir, "README.txt"))[0].Trim(); return l != "" ? l : null; }
        catch { return null; }                                // (none)
    }

    // the slot and the moment that a copy's name says: "SAVE03 2026-12-24 03-10-22.RES" (slot 0: another name)
    static int CopySlot(string name, out DateTime at)
    {
        at = DateTime.MinValue;
        Match m = Regex.Match(name, @"^SAVE0([1-9]) (.{19})\.RES$", RegexOptions.IgnoreCase);
        return m.Success && DateTime.TryParseExact(m.Groups[2].Value, COPY_TIME, CultureInfo.InvariantCulture, DateTimeStyles.None, out at) ? int.Parse(m.Groups[1].Value) : 0;
    }

    // the newest copy of a slot (null: none), and the name of the next one: always a later moment, also with the clock
    // set back, so that their names stay in order
    static string NewestCopy(string dir, int slot, out string next)
    {
        string newest = null;
        DateTime last = DateTime.MinValue, at, now = DateTime.Now;
        foreach (string f in Directory.GetFiles(dir, "SAVE0" + slot + " *.RES"))
            if (CopySlot(Path.GetFileName(f), out at) == slot && at > last) { last = at; newest = f; }
        if (newest != null && last.AddSeconds(1) > now) now = last.AddSeconds(1);
        next = Path.Combine(dir, "SAVE0" + slot + " " + now.ToString(COPY_TIME, CultureInfo.InvariantCulture) + ".RES");
        return newest;
    }

    // False: the newest copy of that slot is the same already
    static bool CopySave(byte[] save, DateTime date, string dir, int slot)
    {
        while (true)
        {
            string to, newest = NewestCopy(dir, slot, out to);
            if (newest != null && SumOf(newest) == ShaOf(save)) return false;
            try { WriteSave(save, date, Beside(dir), to); return true; }
            catch { if (!File.Exists(to)) throw; }            // (another launcher has just taken that name)
        }
    }

    static string Beside(string dir) { return Path.Combine(dir, "copying " + Guid.NewGuid().ToString("N").Substring(0, 8) + ".tmp"); }

    // A file written beside its place and on the disk before it takes its name: a power cut or a full drive never leaves
    // half of one. It never takes the place of a file that is there: clear puts that one away, right before
    static void WriteSave(byte[] save, DateTime date, string part, string to, Action clear = null)
    {
        bool ours = false;
        try
        {
            using (FileStream s = new FileStream(part, FileMode.Create, FileAccess.Write, FileShare.None))
            { ours = true; s.Write(save, 0, save.Length); s.Flush(true); }
            try { File.SetLastWriteTimeUtc(part, date); } catch { }   // (the day it was saved, not today)
            for (int i = 0; ; i++)
                try { if (clear != null) clear(); File.Move(part, to); return; }
                catch { if (i == 20 || (clear == null && File.Exists(to))) throw; Thread.Sleep(50); }   // (an antivirus looking at it)
        }
        catch { if (ours) try { File.Delete(part); } catch { } throw; }
    }

    // A save out of its slot into the copies, or back. They can be on another drive than the game: Windows then copies the
    // file and deletes it, and a power cut in the next seconds could leave neither of them whole. 8 (write through): the
    // copy is on the disk before the other one goes. (2: to another drive too, as File.Move)
    static void MoveSave(string from, string to)
    {
        if (MoveFileEx(from, to, 2 | 8)) return;
        int e = Marshal.GetLastWin32Error();
        string why = new System.ComponentModel.Win32Exception(e).Message;
        if (e == 5) throw new UnauthorizedAccessException(why);
        throw new IOException(why, unchecked((int)0x80070000) | e);
    }
    [DllImport("kernel32.dll", EntryPoint = "MoveFileExW", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool MoveFileEx(string from, string to, int how);

    class SaveCopy
    {
        public string At, Place, Other;                       // (its file; what its line ends with; the folder of its game, when that is not the one in use)
        public int Slot;                                      // (0: a file with a name of the player's own)
        public DateTime Date;
        public bool Coop;
        public string Name, Mission = "";
        bool ok;
        public bool Read()                                    // (its file, once its line shows: a list of hundreds opens at once)
        {
            if (Name == null)
                try
                {
                    Res r = Res.Load(At);
                    byte[] n = r.Data(1775), h = r.Data(1776);
                    int z = Array.IndexOf(n, (byte)0);
                    string name = Regex.Replace(Encoding.GetEncoding(850).GetString(n, 0, z < 0 ? n.Length : z), @"\p{C}", " ").Trim();
                    if (BitConverter.ToInt32(h, 0) == 0x06EF0018) Mission = "mission " + (BitConverter.ToInt32(h, 8) - 2).ToString("00");
                    Name = name != "" ? name : "(no name)";
                    ok = true;
                }
                catch { Name = "(unreadable)"; }
            return ok;
        }
        public override string ToString() { return Path.GetFileName(At); }
    }

    // every copy there is, the last saved first. game: the one in use
    static List<SaveCopy> AllCopies(string game)
    {
        List<SaveCopy> l = new List<SaveCopy>();
        string now = Path.GetFullPath(Path.Combine(game, "TNOVA"));
        List<string> dirs = new List<string>();
        if (Directory.Exists(CopiesDir)) { dirs.Add(CopiesDir); dirs.AddRange(Directory.GetDirectories(CopiesDir)); }
        foreach (string dir in dirs)
            try
            {
                string n = Path.GetFileName(dir), of = CopiesOf(dir);
                bool coop = string.Equals(n, COPY_COOP, StringComparison.OrdinalIgnoreCase), edit = string.Equals(n, COPY_EDITOR, StringComparison.OrdinalIgnoreCase);
                bool here = string.Equals(of, now, StringComparison.OrdinalIgnoreCase);
                foreach (FileInfo f in new DirectoryInfo(dir).GetFiles("*.RES"))
                {
                    DateTime at;
                    l.Add(new SaveCopy { At = f.FullName, Slot = CopySlot(f.Name, out at), Date = f.LastWriteTime, Coop = coop, Other = coop || edit || here ? null : of,
                        Place = dir == CopiesDir ? "deleted" : here ? "" : coop || edit ? n.ToLowerInvariant() : n });   // (deleted: with Delete, in Saves)
                }
            }
            catch (Exception e) { Log(dir + ": " + e.Message); }
        l.Sort((a, b) => b.Date != a.Date ? b.Date.CompareTo(a.Date) : string.CompareOrdinal(b.At, a.At));
        return l;
    }

    // Saves > Copies
    static void Copies(Form over, string game)
    {
        Form d = new Form { Text = "Copies of your saves", ClientSize = new Size(640, 430), FormBorderStyle = FormBorderStyle.FixedDialog,
            MaximizeBox = false, MinimizeBox = false, StartPosition = FormStartPosition.CenterParent, BackColor = CBack, ForeColor = CText,
            Font = form.Font, ShowInTaskbar = false, KeyPreview = true };
        d.Controls.Add(new Label { Text = "Uplink copies your saves before an update is installed, each time you press PLAY or HOST A GAME, and when the game closes. " +
            "Pick one and click Put back: it goes into an empty slot.", Location = new Point(12, 12), Size = new Size(616, 54), ForeColor = CText });
        ListBox list = new ListBox { Location = new Point(12, 72), Size = new Size(616, 246), BackColor = CPanel, ForeColor = CText, BorderStyle = BorderStyle.None,
            Font = Pt(new[] { "Consolas" }, 10f, FontStyle.Regular), DrawMode = DrawMode.OwnerDrawFixed, IntegralHeight = false };
        d.Controls.Add(list);
        try { SetWindowTheme(list.Handle, "DarkMode_Explorer", null); } catch { }   // (its scrollbar: dark, not Windows' white one)
        int[] col = { 6, 24, 252, 340, 476, 598 };             // (slot, name, mission, when it was saved, which place)
        list.DrawItem += delegate(object o, DrawItemEventArgs e) {
            e.DrawBackground();
            if (e.Index < 0) return;
            SaveCopy c = (SaveCopy)list.Items[e.Index];
            Color ink = !c.Read() ? CDim : (e.State & DrawItemState.Selected) != 0 ? SystemColors.HighlightText : CText;
            string[] says = { c.Slot > 0 ? c.Slot.ToString() : "-", c.Name, c.Mission, c.Date.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture), c.Place };
            for (int i = 0; i < says.Length; i++)
                TextRenderer.DrawText(e.Graphics, says[i], list.Font, new Rectangle(e.Bounds.X + S(col[i]), e.Bounds.Y, S(col[i + 1] - col[i] - 6), e.Bounds.Height), ink,
                    TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding | TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
            e.DrawFocusRectangle();
        };
        Label said = new Label { Location = new Point(12, 326), Size = new Size(616, 50), ForeColor = CDim, UseMnemonic = false };
        d.Controls.Add(said);
        Tile back = new Tile("Put back", null, CTeal, CLine, CText) { Location = new Point(12, 384), Size = new Size(120, 34), Small = true, Enabled = false };
        d.Controls.Add(back);
        Tile show = new Tile("Open the folder", null, CButton, CButtonLine, CText) { Location = new Point(144, 384), Size = new Size(140, 34), Small = true };
        d.Controls.Add(show);
        Tile close = new Tile("Close", null, CButton, CButtonLine, CText) { Location = new Point(508, 384), Size = new Size(120, 34), Small = true };
        d.Controls.Add(close);
        Action<string> fill = delegate(string pick) {
            list.BeginUpdate();
            list.Items.Clear();
            try
            {
                list.Items.AddRange(AllCopies(game).ToArray());
                if (list.Items.Count == 0) said.Text = "No copies yet.";
            }
            catch (Exception e) { Log("copies of the saves: " + e.Message); said.Text = "The copies can't be read (" + CopyWhy(e) + ")."; }
            for (int i = 0; pick != null && i < list.Items.Count; i++) if (((SaveCopy)list.Items[i]).At == pick) list.SelectedIndex = i;
            list.EndUpdate();
            show.Enabled = Directory.Exists(CopiesDir);
        };
        list.SelectedIndexChanged += delegate { back.Enabled = list.SelectedIndex >= 0 && ((SaveCopy)list.SelectedItem).Read(); };
        back.Click += delegate {
            SaveCopy c = list.SelectedItem as SaveCopy;
            Color how = CRed;
            string s = c != null ? PutBack(d, c, game, ref how) : null;
            if (s == null) return;                            // (asked first, and not wanted)
            said.Text = s;
            said.ForeColor = how;
            Status(s, how);
            fill(c.At);
        };
        show.Click += delegate {
            SaveCopy c = list.SelectedItem as SaveCopy;
            try { Process.Start("explorer.exe", c != null ? "/select,\"" + c.At + "\"" : "\"" + CopiesDir + "\""); } catch (Exception e) { Log(e.Message); }
        };
        close.Click += delegate { d.Close(); };
        d.KeyDown += delegate(object o, KeyEventArgs e) { if (e.KeyCode == Keys.Escape) d.Close(); };
        fill(null);
        Dpi(d);
        list.ItemHeight = TextRenderer.MeasureText("Hg", list.Font).Height + S(2);
        list.Height -= list.Height % list.ItemHeight;         // (its last line whole)
        d.ShowDialog(over);
        d.Dispose();
    }

    // A copy back into the game, a co-op one into the co-op games' folder (laid over the game's in HOST's game: a slot is
    // empty when it is in both). In the first empty slot; with the nine used, in the one it comes from, asked first, and
    // what is there goes to the copies. Written as START AT writes its save (MakeSave). What to say of it (null: No)
    static string PutBack(Form d, SaveCopy c, string game, ref Color how)
    {
        string real = Path.Combine(game, "TNOVA"), dir = c.Coop ? CoopSaves : real, coop = c.Coop ? " of your co-op games" : "", away = null;
        int slot = 0;
        Func<int, string> at = n => Path.Combine(dir, "SAVE0" + n + ".RES");
        Func<string, DialogResult> ask = q => MessageBox.Show(d, q, "Copies of your saves", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
        try
        {
            int wait = 10;
            DateTime date;
            byte[] save = ReadSave(c.At, ref wait, out date);
            if (!Whole(save)) return "This copy can't be read. Nothing was changed.";
            for (int n = 1; n <= 9; n++)
                if (SumOf(at(n)) == ShaOf(save)) { how = CText; return "That save is there already, in slot " + n + coop + "."; }
            if (c.Other != null && ask("This save comes from another copy of the game:\n" + c.Other + "\n\nPut it into the one that Uplink plays now?\n" + real) != DialogResult.Yes) return null;
            if (c.Coop) Directory.CreateDirectory(dir);
            for (int n = 1; n <= 9 && slot == 0; n++)
                if (!File.Exists(at(n)) && !File.Exists(Path.Combine(real, Path.GetFileName(at(n)))))
                    try { WriteSave(save, date, at(n) + ".new", at(n)); slot = n; }
                    catch { if (!File.Exists(at(n))) throw; }     // (the game has just saved there: the next one)
            if (slot == 0)
            {
                if (c.Slot == 0) return "All 9 save slots are used: free one first (Delete, in Saves).";
                if (ask("All 9 save slots are used.\n\nPut this save into slot " + c.Slot + "? The one that is there now goes to the copies.") != DialogResult.Yes) return null;
                slot = c.Slot;
                WriteSave(save, date, at(slot) + ".new", at(slot), delegate {
                    if (!File.Exists(at(slot))) return;
                    string to;
                    NewestCopy(CopyDir(Path.GetFullPath(dir), c.Coop ? COPY_COOP : null), slot, out to);
                    MoveSave(at(slot), to);
                    away = to;
                });
            }
            // (DOSBox's mark of a save deleted in a co-op game would hide this one)
            string mark = Path.Combine(dir, "DBOVERLAY_DEL_" + Path.GetFileName(at(slot)));
            if (c.Coop && File.Exists(mark)) try { File.Delete(mark); } catch (Exception e) { Log(e.Message); }
            Log("copy " + c.At + " put back: " + at(slot));
            how = CGreen;
            return "Put back in slot " + slot + coop + ": " + c.Name + "." + (GameOpen() ? " The game is open: start it again to see it there." : "");
        }
        catch (Exception e)
        {
            Log("copy " + c.At + " not put back: " + e.Message);
            if (away != null && !File.Exists(at(slot)))       // (the one that was there: back where it was)
                try { MoveSave(away, at(slot)); }
                catch { return "Not put back (" + CopyWhy(e) + "). The save that was in slot " + slot + " is in the copies now."; }
            return "Not put back (" + CopyWhy(e) + "). Your saves are as they were.";
        }
    }

    class Res
    {
        byte[] head;
        List<int> ids = new List<int>();
        Dictionary<int, uint[]> ab = new Dictionary<int, uint[]>();
        Dictionary<int, byte[]> data = new Dictionary<int, byte[]>();

        public static Res Load(string path) { return Load(File.ReadAllBytes(path)); }

        public static Res Load(byte[] d)
        {
            if (Encoding.ASCII.GetString(d, 0, 14) != "LG Res File v2") throw new Exception("not an LG Res file");
            Res r = new Res();
            int diro = BitConverter.ToInt32(d, 0x7C);
            int n = BitConverter.ToUInt16(d, diro), off = BitConverter.ToInt32(d, diro + 2), p = diro + 6;
            r.head = new byte[off];
            Array.Copy(d, r.head, off);
            for (int i = 0; i < n; i++, p += 10)
            {
                int id = BitConverter.ToUInt16(d, p);
                uint a = BitConverter.ToUInt32(d, p + 2), b = BitConverter.ToUInt32(d, p + 6);
                int len = (int)(((a >> 24) & 1) != 0 ? b & 0xFFFFFF : a & 0xFFFFFF);
                byte[] blk = new byte[len];
                Array.Copy(d, off, blk, 0, len);
                off += (len + 3) & ~3;
                r.ids.Add(id);
                r.ab[id] = new uint[] { a, b };
                r.data[id] = blk;
            }
            return r;
        }

        public byte[] Data(int id) { return data[id]; }

        public void Set(int id, byte[] d)
        {   // a plain block (not packed, not compound)
            uint[] x = ab[id];
            ab[id] = new uint[] { (uint)d.Length | (x[0] & 0xFE000000), (uint)d.Length | (x[1] & 0xFF000000) };
            data[id] = d;
        }

        public void Save(string path) { File.WriteAllBytes(path, Bytes()); }

        public byte[] Bytes()
        {
            using (MemoryStream m = new MemoryStream())
            {
                m.Write(head, 0, head.Length);
                foreach (int id in ids)
                {
                    m.Write(data[id], 0, data[id].Length);
                    while (m.Length % 4 != 0) m.WriteByte(0);
                }
                int diro = (int)m.Length;
                m.Write(BitConverter.GetBytes((ushort)ids.Count), 0, 2);
                m.Write(BitConverter.GetBytes(head.Length), 0, 4);
                foreach (int id in ids)
                {
                    m.Write(BitConverter.GetBytes((ushort)id), 0, 2);
                    m.Write(BitConverter.GetBytes(ab[id][0]), 0, 4);
                    m.Write(BitConverter.GetBytes(ab[id][1]), 0, 4);
                }
                byte[] o = m.ToArray();
                Array.Copy(BitConverter.GetBytes(diro), 0, o, 0x7C, 4);
                return o;
            }
        }

        public static List<byte[]> Frames(byte[] d)
        {
            List<byte[]> l = new List<byte[]>();
            int n = d.Length >= 2 ? BitConverter.ToUInt16(d, 0) : 0;
            for (int k = 0; k < n; k++)
            {
                int a = BitConverter.ToInt32(d, 2 + 4 * k), b = BitConverter.ToInt32(d, 6 + 4 * k);
                byte[] f = new byte[b - a];
                Array.Copy(d, a, f, 0, b - a);
                l.Add(f);
            }
            return l;
        }
    }

    // STOP's work on a thread of its own, a foreground one: the window closed meanwhile goes at once, the process stays
    // (with no window) until everything it started is closed. Closing the window also cuts the waits short (quitting)
    static Thread stopper;
    static volatile bool quitting;
    static volatile Process viewerNow;                        // the map viewer MAP VIEWER started (Maps), while it runs
    static volatile bool viewerAsks;                          // STOP waits for its answer (ViewerAnswer)
    static DateTime viewerAsked;

    static void StopNow()
    {
        if (stopper != null && stopper.IsAlive)
        {   // STOP again while the map viewer asks (after a Cancel there): it is asked again, and waited for afresh
            Process v = viewerNow;
            if (viewerAsks && v != null)
                try { v.CloseMainWindow(); Front(v); viewerAsked = DateTime.Now; Status("Uplink asks about your unsaved changes: answer it there.", CAmber); } catch { }
            return;
        }
        if (BusyClickIgnored()) { Status("Starting, one moment...", CAmber); return; }
        stopper = new Thread(delegate () { StopAll(true); }) { IsBackground = false };
        stopper.Start();
    }

    // STOP (PLAY, HOST, JOIN or MAP VIEWER clicked again) while Windows is still starting one of our programs: not now.
    // STOP then closed it half started and Windows refused the start ("Stopped: Access denied", a JOIN clicked twice
    // on 02/12/2026), or did not see it yet and it opened after "Stopped."
    static bool BusyClickIgnored() { return starting; }

    // patient (STOP): the map viewer first, given the time to ask about unsaved changes (ViewerAnswer); Repair and
    // Uninstall give everything 1.5 s. The list is copied first: Log takes the same lock
    static void StopAll(bool patient = false)
    {
        Process keep = null;
        if (patient && !ViewerAnswer(out keep)) return;
        int was = playing;                                    // (a mission played on the copy: the map viewer is told it stopped)
        stopping = true;
        Log("stopping what this launcher started");
        List<Process> list;
        lock (mine) { list = new List<Process>(mine); mine.Clear(); }
        foreach (Process p in list)
            try
            {
                if (p == keep || p.HasExited) continue;
                p.CloseMainWindow();
                for (int t = 0; t < 1500 && !quitting && !p.WaitForExit(100); t += 100) { }
                if (!p.HasExited) { p.Kill(); p.WaitForExit(2000); }
            }
            catch { }
        // and what those had started in turn: this launcher's Uplink (opened by the bridge) and its game (opened by
        // Terra Nova Plus). Without them STOP left both open, with nothing driving them any more
        // (and after a launcher closed and opened again, the bridge it had started: known by started.txt / its folder)
        int kept = keep != null ? keep.Id : 0;
        foreach (Proc p in Procs())
            if ((p.Name.StartsWith("Godot") || p.Name == "python.exe") && p.Id != kept && Mine(p)) Kill(p.Id);
        CloseOurGame();
        Status("Stopped.", CText);
        if (was > 0) PlayStatus(was, "Stopped.", CText);
        Session("No session.", CDim);
    }

    // STOP with the map viewer open: it is asked to close first. With unsaved changes in the mission editor it asks the
    // player (Save, Don't save, Cancel), often behind this window: brought up and waited for, 2 minutes at most, and
    // ended only if it no longer answers Windows. False: still open after that (Cancel there, or no answer): nothing
    // is stopped, and said. keep: left open with its question, the launcher's window being closed meanwhile
    static bool ViewerAnswer(out Process keep)
    {
        keep = null;
        Process v = viewerNow;
        try
        {
            if (v == null || v.HasExited) return true;
            v.CloseMainWindow();
            if (v.WaitForExit(1500)) return true;
            Log("the map viewer asks before it closes (unsaved changes): waiting for the answer");
            Status("Uplink asks about your unsaved changes: answer it there.", CAmber);
            viewerAsked = DateTime.Now;
            viewerAsks = true;
            Front(v);
            using (Process w = Process.GetProcessById(v.Id))           // (its own object: Maps watches v meanwhile)
            {
                DateTime alive = DateTime.Now;
                while (!w.WaitForExit(250))
                {
                    if (quitting) { keep = v; Log("the launcher was closed: the map viewer is left open with its question"); return true; }
                    w.Refresh();
                    if (w.Responding) alive = DateTime.Now;
                    else if ((DateTime.Now - alive).TotalSeconds > 15)
                    {
                        Log("the map viewer no longer answers Windows: ended");
                        w.Kill(); w.WaitForExit(3000);
                        return true;
                    }
                    if ((DateTime.Now - viewerAsked).TotalMinutes >= 2)
                    {
                        Log("the map viewer is still open after 2 minutes: nothing stopped");
                        Status("Uplink is still open: save your changes there, then click STOP again.", CAmber);
                        return false;
                    }
                }
            }
            Log("the map viewer closed");
            return true;
        }
        catch (Exception e) { Log("the map viewer: " + e.Message); return true; }
        finally { viewerAsks = false; }
    }

    // a window of ours brought to the front (the player's own click made this launcher the foreground one)
    static void Front(Process p)
    {
        try
        {
            IntPtr h = p.MainWindowHandle;
            if (h == IntPtr.Zero) return;
            if (IsIconic(h)) ShowWindow(h, 9);                     // (SW_RESTORE)
            SetForegroundWindow(h);
        }
        catch { }
    }

    // ------------------------------------------------------------------ bug report: one zip on the desktop
    // Nothing personal goes into it. Every file is text, and each is cleaned as the zip is made (so lines written
    // long ago are covered too): the folders of this PC (the user's own become %USERPROFILE%, %APPDATA%...; the
    // game's becomes its edition; any other absolute path keeps its last name only), the Windows user name, the PC's
    // name, Steam names (the player's: "me"; the others': "friend1", "friend2"..., found on the lines of the co-op log
    // that name them), long numbers (Steam and lobby ids), e-mail addresses. What stays: the logs, the settings of
    // Uplink and Terra Nova Plus, the versions, Windows' version and, in Godot's log, the graphics card's name.
    const string REPORT_NOTE =
        "WHAT IS IN THIS REPORT\r\n\r\n" +
        "- the launcher's log, Uplink's own logs (co-op, Godot) and the bridge's\r\n" +
        "- after a game memory fault: DOSBox's lines around it (faults/)\r\n" +
        "- the settings of Uplink and of Terra Nova Plus (options, keys)\r\n" +
        "- the versions installed, Windows' version\r\n" +
        "- the graphics card and its driver, the screens and their scale (system.txt)\r\n" +
        "- what you wrote under What happened? (if anything)\r\n\r\n" +
        "Taken out before the zip was made: the Windows user name and the folders of the PC (written as\r\n" +
        "%USERPROFILE%, <game STEAM>, <folder>...), the PC's name, Steam names (written as me, friend1...),\r\n" +
        "Steam and lobby numbers, e-mail addresses. No save and no file of the game is in it.\r\n";

    static void Report() { Report(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory)); }

    static void Report(string folder) { Report(folder, null); }

    static void Report(string folder, string note)
    {
        string zip = Path.Combine(folder, "TerraNovaUplink_report_" + DateTime.Now.ToString("yyyy-MM-dd_HH-mm") + ".zip");
        try
        {
            List<string[]> files = new List<string[]>();              // [its name in the zip, its text]
            files.Add(new[] { "info.txt", ReportInfo() });
            files.Add(new[] { "WHAT IS IN THIS REPORT.txt", REPORT_NOTE });
            files.Add(new[] { "system.txt", SystemInfo() });
            if (!string.IsNullOrEmpty(note)) files.Add(new[] { "what_happened.txt", note + "\r\n" });
            Add(files, LogPath, "launcher.log");
            Add(files, Path.Combine(TnpDir, "TNPlus.ini"), "TNPlus.ini");
            Add(files, Path.Combine(TnpCoopDir, "TNPlus.ini"), "TNPlus_coop.ini");
            Newest(files, Path.Combine(UplinkDir, "live", "logs"), "coop_host_*.log", 3, "bridge/");
            Newest(files, Path.Combine(GodotData, "coop_logs"), "*.log", 4, "uplink_coop/");
            Newest(files, Path.Combine(GodotData, "logs"), "*.log", 2, "uplink_godot/");
            // the game's memory faults (live/illegal_watch.py, into components\logs): DOSBox's lines around each burst and
            // the lines said at the first one (the .txt beside the memory file; the .ram itself never goes in)
            Newest(files, Path.Combine(Comp, "logs"), "dosbox_fault_*.txt", 3, "faults/");
            Newest(files, Path.Combine(Comp, "logs"), "game_fault_*.txt", 3, "faults/");
            List<string[]> names = SteamNames(files);
            using (ZipArchive a = ZipFile.Open(zip, ZipArchiveMode.Create))
                foreach (string[] f in files)
                    using (StreamWriter w = new StreamWriter(a.CreateEntry(f[0]).Open(), new UTF8Encoding(false))) w.Write(Scrub(f[1], names));
            Status("Report saved on your desktop (logs and settings, no name, no folder of yours): send it on Discord with a few words on what happened.", CGreen);
            if (form != null) Process.Start("explorer.exe", "/select,\"" + zip + "\"");
            else Console.WriteLine(zip);
        }
        catch (Exception e) { Status("Report failed: " + e.Message, CRed); }
    }

    // Help > Report a bug..., the failure card's Report a bug, Settings > COMMUNITY: first a box for what happened
    // (optional, into the zip as what_happened.txt, cleaned as the rest). The command line's --report asks nothing
    static void ReportAsk()
    {
        using (ReportForm f = new ReportForm())
            if (f.ShowDialog(form) == DialogResult.OK) Report(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), f.Note);
    }

    class ReportForm : Form
    {
        TextBox box;
        public string Note { get { return box.Text.Trim(); } }
        public ReportForm()
        {
            Text = "Report a bug"; ClientSize = new Size(460, 300); FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterParent; BackColor = CBack; ForeColor = CText; Font = form.Font; ShowInTaskbar = false;
            try { Icon = form.Icon; } catch { }
            Controls.Add(new Label { Text = "REPORT A BUG", Font = Px(24f, 600), ForeColor = CAmber, AutoSize = true, Location = new Point(22, 16) });
            Controls.Add(new Panel { BackColor = CAmber, Location = new Point(24, 54), Size = new Size(90, 2) });
            Controls.Add(new Label { Text = "A zip of the logs and settings goes on your desktop. Your name and folders are taken out.",
                Font = Px(13f, 400), ForeColor = CText, Location = new Point(22, 68), Size = new Size(416, 40) });
            Controls.Add(new Label { Text = "What happened? (optional)", Font = Px(13f, 400), ForeColor = CDim, Location = new Point(22, 114), Size = new Size(416, 20) });
            box = new TextBox { Multiline = true, AcceptsReturn = true, ScrollBars = ScrollBars.Vertical, MaxLength = 2000, BackColor = CButton, ForeColor = CText,
                BorderStyle = BorderStyle.FixedSingle, Font = FBody, Location = new Point(22, 138), Size = new Size(416, 88) };
            Controls.Add(box);
            Tile ok = new Tile("Make the zip", null, COrange, COrange, Color.FromArgb(30, 14, 0)) { Location = new Point(460 - 22 - 100 - 8 - 140, 246), Size = new Size(140, 32), Small = true, Keyed = true };
            ok.Click += delegate { DialogResult = DialogResult.OK; };
            Controls.Add(ok);
            Tile no = new Tile("Cancel", null, CButton, CButtonLine, CText) { Location = new Point(460 - 22 - 100, 246), Size = new Size(100, 32), Small = true, Keyed = true };
            no.Click += delegate { DialogResult = DialogResult.Cancel; };
            Controls.Add(no);
            Shown += delegate { box.Focus(); };
        }
        protected override void OnLoad(EventArgs e)
        {
            Dpi(this);
            try { SetWindowTheme(box.Handle, "DarkMode_Explorer", null); } catch { }   // (its scrollbar: dark)
            base.OnLoad(e);
        }
        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {   // (Enter is a new line in the box; Ctrl+Enter makes the zip)
            if (keyData == Keys.Escape) { DialogResult = DialogResult.Cancel; return true; }
            if (keyData == (Keys.Control | Keys.Enter)) { DialogResult = DialogResult.OK; return true; }
            return base.ProcessCmdKey(ref msg, keyData);
        }
    }

    // Help > Copy system info: what a bug report needs about this PC, to paste on Discord or GitHub, and system.txt in
    // the report's zip. No name, no folder (where a folder is matters, its kind only: Program Files, OneDrive...), no
    // frame rate; the whole text goes through Scrub as the zip's files do. The settings: Uplink's TN_ values (what it is
    // started with), those that are a folder left out. There is no table of defaults: all of them
    static string SystemInfo()
    {
        StringBuilder s = new StringBuilder();
        Version v = Environment.OSVersion.Version;
        s.AppendLine("Launcher: " + TITLE + " " + VERSION);
        s.AppendLine("Windows " + (v.Major == 10 ? (v.Build >= 22000 ? "11" : "10") : v.Major + "." + v.Minor) + " (build " + v.Build + ")" +
            (Environment.Is64BitOperatingSystem ? ", 64-bit" : ""));
        try
        {
            using (ManagementObjectSearcher q = new ManagementObjectSearcher("SELECT Name, DriverVersion FROM Win32_VideoController"))
                foreach (ManagementObject o in q.Get())
                    s.AppendLine("GPU: " + (o["Name"] ?? "?") + ", driver " + (o["DriverVersion"] ?? "?"));
        }
        catch (Exception e) { s.AppendLine("GPU: unreadable (" + e.GetType().Name + ")"); }
        try
        {
            List<string> sc = new List<string>();
            foreach (Screen m in Screen.AllScreens) sc.Add(m.Bounds.Width + " x " + m.Bounds.Height + (m.Primary ? " (main)" : ""));
            s.AppendLine("Screens: " + string.Join(", ", sc.ToArray()));
        }
        catch (Exception e) { s.AppendLine("Screens: unreadable (" + e.GetType().Name + ")"); }
        int dpi = 0;
        try { IntPtr dc = GetDC(IntPtr.Zero); if (dc != IntPtr.Zero) { dpi = GetDeviceCaps(dc, 88); ReleaseDC(IntPtr.Zero, dc); } } catch { }
        s.AppendLine("Windows scale: " + (dpi > 0 ? Math.Round(dpi * 100 / 96f) + " % (" + dpi + " dpi)" : "unreadable") +
            (form != null ? ", launcher drawn at " + K.ToString("0.##", CultureInfo.InvariantCulture) : ""));
        string g = null;
        try { g = Game(); } catch { }
        s.AppendLine("Game: " + (g == null ? "none found" : Edition(g) + ", " + (IsEnglish(g) ? "English" : "not English") + ", " + FolderKind(g)));
        s.AppendLine("Launcher folder: " + FolderKind(Root) + (NoUpdate ? ", updates off (no_update.txt)" : ""));
        s.AppendLine("Uplink " + VerFull(Installed) + ", files " + UplinkFilesVersion());
        s.AppendLine("Terra Nova Plus: " + TnpExeInfo(TnpExe));
        s.AppendLine("Terra Nova Plus co-op build: " + TnpExeInfo(TnpCoopExe));
        Match py = Regex.Match(PY_URL, @"python-([0-9.]+)-embed");
        s.AppendLine("Godot " + GODOT_VER + ", Python " + (py.Success ? py.Groups[1].Value : "-"));
        s.AppendLine("Beta updates: " + (Cfg("beta_updates") == "1" ? "on" : "off") + (Cfg("upd_channel") != "" ? " (channel " + Cfg("upd_channel") + ")" : ""));
        s.AppendLine("Graphics preset: " + PresetNow());
        try
        {
            List<string> o = new List<string>();
            foreach (KeyValuePair<string, string> kv in new SortedDictionary<string, string>(Env(), StringComparer.Ordinal))
            {
                if (!kv.Key.StartsWith("TN_") || kv.Value == null) continue;
                if (kv.Value.IndexOf('\\') >= 0 || kv.Value.IndexOf('/') >= 0 || Regex.IsMatch(kv.Value, "^[A-Za-z]:")) continue;   // (a folder)
                o.Add(kv.Key.Substring(3).ToLowerInvariant() + "=" + kv.Value);
            }
            s.AppendLine("Settings: " + string.Join(", ", o.ToArray()));
        }
        catch (Exception e) { s.AppendLine("Settings: unreadable (" + e.GetType().Name + ")"); }
        return Scrub(s.ToString(), new List<string[]>());
    }

    // where a folder is, in a few words (never its path)
    static string FolderKind(string d)
    {
        try
        {
            d = Path.GetFullPath(d).TrimEnd('\\') + "\\";
            Func<string, bool> under = e => { string r = Environment.GetEnvironmentVariable(e); return !string.IsNullOrEmpty(r) && d.StartsWith(r.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase); };
            if (d.IndexOf("\\steamapps\\common\\", StringComparison.OrdinalIgnoreCase) >= 0) return "in a Steam library" + (under("ProgramFiles(x86)") || under("ProgramFiles") ? " (Program Files)" : "");
            if (under("ProgramFiles(x86)") || under("ProgramFiles")) return "in Program Files";
            if (under("OneDrive")) return "in OneDrive";
            if (under("USERPROFILE")) return "in %USERPROFILE%";
            string root = Path.GetPathRoot(d) ?? "";
            if (root.StartsWith("\\\\")) return "on a network share";      // (never \\server\share: names of the PC and its people)
            return root.Length >= 2 && root[1] == ':' ? "on drive " + root.Substring(0, 2) : "unknown";
        }
        catch { return "unknown"; }
    }

    static void CopySystemInfo()
    {
        new Thread(delegate () {
            string t = null;
            try { t = SystemInfo(); } catch (Exception e) { Log("system info: " + e.Message); }
            Ui(delegate {
                bool ok = false;
                if (t != null) try { Clipboard.SetDataObject(t, true, 5, 100); ok = true; } catch (Exception e) { Log("clipboard: " + e.Message); }
                if (ok) Status("System info copied: paste it with your bug report.", CGreen);
                else Status("Couldn't copy to the clipboard: try again.", CAmber);
            });
        }) { IsBackground = true }.Start();
    }

    // The report's info.txt. The versions are read from the files themselves too (Uplink's project, each TNPlus.exe):
    // the settings only say what this launcher last installed, and a folder with updates off (no_update.txt: a test
    // folder passed around) or a TNPlus.exe put there by hand leaves them empty or old. On 02/12/2026 a host ran an
    // older co-op build and his report said nothing of it (every version empty), and the guest's listed four Pythons
    // of his PC that were not Uplink's as "running:". Only this folder's programs are listed now, the others counted
    static string ReportInfo()
    {
        StringBuilder info = new StringBuilder();
        string g = Game();
        Version v = Environment.OSVersion.Version;
        info.AppendLine(TITLE + " " + VERSION + ", Windows " + (v.Major == 10 ? (v.Build >= 22000 ? "11" : "10") : v.Major + "." + v.Minor) +
            " (build " + v.Build + ")" + (Environment.Is64BitOperatingSystem ? ", 64-bit" : ""));
        info.AppendLine("game: " + (g == null ? "none" : Edition(g) + (IsEnglish(g) ? " (English)" : IsFrench(g) ? " (French" + (CanHost(g) ? ", can host)" : ", cannot host)") : " (not English)")));
        info.AppendLine("uplink " + (Cfg("uplink_sha") != "" ? Cfg("uplink_sha") : "-") + ", files " + UplinkFilesVersion() +
            (Cfg("upd_version") != "" ? ", release " + Cfg("upd_version") + " (" + (Cfg("upd_channel") != "" ? Cfg("upd_channel") : "no channel") + ")" : ", no release recorded") +
            (NoUpdate ? ", updates off (no_update.txt)" : ""));
        info.AppendLine("tnplus " + BuiltRef(Cfg("tnplus_sha"), Cfg("upd_tnplus_ref")) + ", tnplus coop " + BuiltRef(Cfg("tnplus_coop_sha"), Cfg("upd_tnplus_coop_ref")));
        info.AppendLine("tnplus exe: " + TnpExeInfo(TnpExe));
        string tcb; int tcw;                                 // (b3-warn: the co-op build this Uplink expects, or why not)
        string tco = File.Exists(TnpCoopExe) ? TnpCoopOff(out tcb, out tcw) : null;
        info.AppendLine("tnplus coop exe: " + TnpExeInfo(TnpCoopExe) + (tco != null ? " (not what this Uplink expects)" : ""));
        info.AppendLine("options: mode " + Cfg("mode") + ", window " + Cfg("window") + ", mouse " + Cfg("mouse") +
                        ", invert " + Cfg("invert_y") + ", gamepad " + Cfg("gamepad") + ", start at " + Cfg("start_at"));
        info.AppendLine("music: " + MUSIC[Music()] + ", AWE32 ROM found: " + (AweHave() ? "yes" : "no"));
        string session = sessionLabel != null ? sessionLabel.Text : "-";
        info.AppendLine("session: " + (sessionName != "" ? session.Replace(sessionName, "friend") : session));
        SortedDictionary<string, int> others = new SortedDictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        int n = 0;
        foreach (Proc p in Procs())
        {
            if (Mine(p)) { info.AppendLine("running: " + p.Name + " " + p.Id + RunWhat(p)); continue; }
            if (attachPid > 0 && p.Id == attachPid) { info.AppendLine("running: " + p.Name + " " + p.Id + " (the player's own game, attached)"); continue; }
            int c;
            others[p.Name] = others.TryGetValue(p.Name, out c) ? c + 1 : 1;
            n++;
        }
        List<string> o = new List<string>();
        foreach (KeyValuePair<string, int> kv in others) o.Add(kv.Key + " x" + kv.Value);
        info.AppendLine("running, not this folder's: " + n + (n > 0 ? " (" + string.Join(", ", o.ToArray()) + ")" : ""));
        return info.ToString();
    }

    // a TN+ build's commit as this launcher recorded it, and the release's when that says another ("-": none recorded)
    static string BuiltRef(string built, string release)
    {
        if (built == "") return release == "" ? "-" : "- (release " + release + ")";
        return release == "" || release == built ? built : built + " (release " + release + ")";
    }

    // the version Uplink's files say (components\uplink\project.godot's config/version; "none": not installed)
    static string UplinkFilesVersion()
    {
        try
        {
            string f = Path.Combine(UplinkDir, "project.godot");
            if (!File.Exists(f)) return "none";
            Match m = Regex.Match(File.ReadAllText(f), "(?m)^\\s*config/version\\s*=\\s*\"([^\"]*)\"");
            return m.Success && m.Groups[1].Value != "" ? m.Groups[1].Value : "-";
        }
        catch (Exception e) { return "unreadable (" + e.GetType().Name + ")"; }
    }

    // a TNPlus.exe in a few words: the version it names, its size, the start of its SHA-256 ("none": not there)
    static string TnpExeInfo(string exe)
    {
        if (!File.Exists(exe)) return "none";
        try
        {
            byte[] b;
            using (FileStream f = new FileStream(exe, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (MemoryStream m = new MemoryStream()) { f.CopyTo(m); b = m.ToArray(); }
            string h;
            using (System.Security.Cryptography.SHA256 s = System.Security.Cryptography.SHA256.Create()) h = Hex(s.ComputeHash(b));
            return TnpVersion(b) + ", " + b.Length + " bytes, sha256 " + h.Substring(0, 12);
        }
        catch (Exception e) { return "unreadable (" + e.GetType().Name + ")"; }
    }

    // TN+ keeps its version in the exe as UTF-16 text: in the name of its web requests ("TerraNovaPlus/1.2.3-coop6") and
    // its window's title ("Terra Nova Plus 1.2.8"); a build without either: the first 1.2.x it holds. "-": none
    static readonly Regex[] TNP_VERSION = {
        new Regex(@"TerraNovaPlus/(\d+\.\d+[0-9A-Za-z.\-]*)"), new Regex(@"Terra Nova Plus (\d+\.\d+[0-9A-Za-z.\-]*)"),
        new Regex(@"(1\.2\.\d+(?:-coop\d+(?:\.\d+)?)?)") };

    static string TnpVersion(byte[] b)
    {
        string[] t = { Encoding.Unicode.GetString(b, 0, b.Length & ~1), b.Length > 1 ? Encoding.Unicode.GetString(b, 1, (b.Length - 1) & ~1) : "" };
        foreach (Regex r in TNP_VERSION)
            foreach (string s in t)                           // (a string can start on an odd byte)
            {
                Match m = r.Match(s);
                if (m.Success) return m.Groups[1].Value.TrimEnd('.', '-');
            }
        return "-";
    }

    // what a program of this folder is, for the report: a Python's script, Godot's mode, which TN+ (its folder)
    static string RunWhat(Proc p)
    {
        if (p.Name.Equals("python.exe", StringComparison.OrdinalIgnoreCase))
        {
            Match m = Regex.Match(p.Cmd, @"([^\\/""\s]+\.py)(?=[""\s]|$)", RegexOptions.IgnoreCase);
            return m.Success ? " " + m.Groups[1].Value : "";
        }
        if (p.Name.StartsWith("Godot", StringComparison.OrdinalIgnoreCase))
            return p.Cmd.Contains("--coop-guest") ? " co-op guest" : p.Cmd.Contains("--live") ? " live" : " map viewer";
        Match c = Regex.Match(p.Exe + " " + p.Cmd, @"\\components\\(tnplus(?:_coop)?)\\", RegexOptions.IgnoreCase);
        return c.Success ? " " + c.Groups[1].Value : "";
    }

    static void Add(List<string[]> files, string file, string name)
    {
        try
        {   // the logs are still open in the programs writing them: read them shared
            using (FileStream f = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (StreamReader r = new StreamReader(f, Encoding.UTF8)) files.Add(new[] { name, r.ReadToEnd() });
        }
        catch { }
    }

    static void Newest(List<string[]> files, string dir, string pattern, int n, string into)
    {
        if (!Directory.Exists(dir)) return;
        List<FileInfo> fs = new List<FileInfo>(new DirectoryInfo(dir).GetFiles(pattern));
        fs.Sort((x, y) => y.LastWriteTime.CompareTo(x.LastWriteTime));
        for (int i = 0; i < Math.Min(n, fs.Count); i++) Add(files, fs[i].FullName, into + fs[i].Name);
    }

    // The Steam names the logs hold, each with what is written in its place. Uplink's co-op lines name the player
    // himself ("ONLINE  <name> - waiting...") and his friends ("CONNECTED TO HOST  <name>", "invited <name>"...)
    static readonly Regex NAME_ME = new Regex(@"ONLINE  (.+?) - (?:opening a friends-only lobby|waiting for an invite)");
    static readonly Regex[] NAME_FRIEND = {
        new Regex(@"ONLINE  joining (.+?)\.\.\.\s*$"), new Regex(@"GUEST CONNECTED  (.+?)   "), new Regex(@"CONNECTED TO HOST  (.+?)   "),
        new Regex(@"GUEST HAS ANOTHER VERSION  (.+?): both need"), new Regex(@"GUEST JOINING  (.+?)\s*$"), new Regex(@"\] status: (.+?), "),
        new Regex(@"\] guest (.+?) said HELLO"), new Regex(@"\] invited (.+?)\s*$") };

    static List<string[]> SteamNames(List<string[]> files)
    {
        List<string[]> names = new List<string[]>();
        Action<string, bool> add = delegate(string n, bool me) {
            n = n.Trim();
            if (n.Length == 0 || names.Exists(x => x[0] == n)) return;
            names.Add(new[] { n, me ? "me" : "friend" + (names.FindAll(x => x[1] != "me").Count + 1) });
        };
        foreach (string[] f in files)
            foreach (string l in f[1].Split('\n'))
            {
                Match m = NAME_ME.Match(l);
                if (m.Success) add(m.Groups[1].Value, true);
            }
        foreach (string[] f in files)
            foreach (string raw in f[1].Split('\n'))
            {
                string l = raw.TrimEnd('\r');
                foreach (Regex r in NAME_FRIEND) { Match m = r.Match(l); if (m.Success) add(m.Groups[1].Value, false); }
            }
        names.Sort((x, y) => y[0].Length.CompareTo(x[0].Length));    // (the longest first: one name may hold another)
        return names;
    }

    // a folder of this PC, written with \ or / (or \\, as in a quoted string), whatever the case
    static string Unfold(string t, string folder, string with)
    {
        if (string.IsNullOrEmpty(folder) || folder.TrimEnd('\\').Length < 4) return t;
        return Regex.Replace(t, Regex.Escape(folder.TrimEnd('\\')).Replace(@"\\", @"[\\/]+"), with.Replace("$", "$$"), RegexOptions.IgnoreCase);
    }

    static string Scrub(string t, List<string[]> names)
    {
        List<string[]> known = new List<string[]>();
        string g = null;
        try { g = Game(); } catch { }
        if (g != null) known.Add(new[] { g, "<game " + Edition(g) + ">" });
        known.Add(new[] { GodotData, "<Uplink's settings>" });
        known.Add(new[] { Root, "<launcher>" });
        foreach (string e in new[] { "APPDATA", "LOCALAPPDATA", "TEMP", "TMP", "USERPROFILE", "OneDrive" })
            known.Add(new[] { Environment.GetEnvironmentVariable(e), "%" + e + "%" });
        known.RemoveAll(x => string.IsNullOrEmpty(x[0]));
        known.Sort((x, y) => y[0].Length.CompareTo(x[0].Length));
        foreach (string[] k in known) t = Unfold(t, k[0], k[1]);
        // any other absolute path: its last name only; and whatever still follows a "Users" folder
        t = Regex.Replace(t, @"(?i)(?<![a-z])[a-z]:[\\/]+(?:[^\\/""<>|:*?\r\n]+[\\/]+)*([^\\/""<>|:*?\s]*)", "<folder>\\$1");
        t = Regex.Replace(t, @"(?i)([\\/]Users[\\/]+)[^\\/""\s]+", "$1<user>");
        foreach (string[] n in names) t = t.Replace(n[0], n[1]);
        foreach (string[] w in new[] { new[] { Environment.UserName, "<user>" }, new[] { Environment.MachineName, "<pc>" } })
            if (!string.IsNullOrEmpty(w[0]) && w[0].Length >= 3)
                t = Regex.Replace(t, @"(?<![A-Za-z0-9])" + Regex.Escape(w[0]) + @"(?![A-Za-z0-9])", w[1], RegexOptions.IgnoreCase);
        t = Regex.Replace(t, @"(?<![0-9a-fA-F.])\d{15,20}(?![0-9])", "<id>");                 // Steam ids, lobby ids
        t = Regex.Replace(t, @"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z0-9.-]+", "<e-mail>");
        return t;
    }

    // ------------------------------------------------------------------ TN+ settings: HD 848x480 (the live mode's)
    static void WriteTnpIni(string dir, string game)
    {
        Directory.CreateDirectory(dir);
        string ini = Path.Combine(dir, "TNPlus.ini"), other = Path.Combine(dir == TnpDir ? TnpCoopDir : TnpDir, "TNPlus.ini");
        if (!File.Exists(ini) && File.Exists(other)) CopyKeys(other, ini);    // a first TN+ of the two: the keys of the other
        // HD 848x480 (the bridge reads the cockpit from it). Terrain detail: TN+'s SHARPER, not the game's: the game
        // moves the player on the ground it draws, and with its own detail that ground is not kept up to date while he
        // looks up (jets into a slope pushed him down and back; SHARPER alone fixes it, tested 21/10/2026). Objects: TN+'s
        // MAX (the game locks only what it draws: at its own distance far targets could not be locked; the far suits it
        // then draws enlarged are left out by the bridge, Uplink walks them at their own size). Menus: TN+ 1.2.5 narrows
        // the 640 x 480 screens in the game's picture to keep their proportions in true 16:9 (columns of pixels dropped);
        // Uplink shows that picture itself and keeps their proportions on its own, from the whole picture: wide_menus = 1
        Dictionary<string, string> want = new Dictionary<string, string> {
            { "display", "HD" }, { "widescreen", "2" }, { "update_check", "0" }, { "game_dir", game },
            { "terrain_detail", "SHARPER" }, { "object_distance", "MAX" }, { "view_distance", "NORMAL" },
            { "small_views", "0" }, { "edge_objects", "0" }, { "field_of_view", "GAME" }, { "wide_menus", "1" },
            // no beeps of TN+'s behind Uplink (its "game found" beep was heard at every start; its own keys, whose
            // beeps they are, are Uplink's here). "Skip the intro videos": TN+ takes the game straight to its main
            // menu (a TN+ that does not know the key yet leaves them to the bridge, which skips them once it sees them)
            { "sound", "0" }, { "skip_intro", Cfg("skip_intro") == "1" ? "1" : "0" },
            // DOSBox's CPU: 1200000 cycles, not TN+'s 1800000. Behind Uplink the game draws 848x480 and keeps the same
            // frame rate (69-89 fps, mission 37, 11/12/2026), but at 1800000 DOSBox ran at the edge of its core and lost
            // emulated time while he ran and fired (22-198 ms in 98 s, against 6-10 at 1200000): DOSBox 0.82's sound
            // follows emulated time and never makes up for it, so its buffer emptied (crackles) and the AWE32 music's
            // notes came late (a tempo that wobbled)
            { "cpu_cycles", "1200000" } };
        List<string> lines = File.Exists(ini) ? new List<string>(File.ReadAllLines(ini)) : new List<string> { "; Terra Nova Plus settings (written by Terra Nova Uplink)" };
        foreach (KeyValuePair<string, string> kv in want)
        {
            int at = lines.FindIndex(l => Regex.IsMatch(l, "^\\s*" + kv.Key + "\\s*="));
            string line = kv.Key + " = " + kv.Value;
            if (at >= 0) lines[at] = line; else lines.Add(line);
        }
        // TN+ settings with no key in them yet: the freelook key said here, so that the game and Uplink agree whatever
        // the TN+ build. A new installation: F, and the keys' version 4 (TN+ then leaves the game's Centre view, on F,
        // without a key); an installation made before: Y, as it always was
        // the music device picked on the Settings page, for a TN+ whose settings do not say yet (a TN+ just installed:
        // what the launcher's other TN+ plays, or what was picked before there was any)
        string music = IniGet(other, "music") ?? Cfg("music");
        if (music != "" && !lines.Exists(l => Regex.IsMatch(l, @"^\s*music\s*=", RegexOptions.IgnoreCase))) lines.Add("music = " + music);
        AweHave();                                            // (and the player's ROM dump next to this TN+ too)
        if (!lines.Exists(l => Regex.IsMatch(l, @"^\s*keys?_")))
        {
            lines.Add("key_freelook = " + (Cfg("keys_gen") == "2" ? "21" : "15"));
            if (Cfg("keys_gen") == "2") lines.Add("keys_version = 4");
        }
        File.WriteAllLines(ini, lines);
    }

    // ------------------------------------------------------------------ Controls: every key in one place
    // The list is Uplink's data\controls.txt, which the in-game menu's Controls page reads too (scripts\controls.gd),
    // with the same rules. The game's commands are Terra Nova Plus's (its TNPlus.ini: key_game_<id>, mouse_<id>, its
    // keys' version 4: freelook on F, Centre view without a key; settings with keys from before keep F and Y as they
    // were), written to both TN+ (SyncKeys); Uplink's own keys are this launcher's (key_<id>). A key: a PC scancode
    // (E0xx: the grey block's), modifiers 1 Shift, 2 Ctrl, 4 Alt; -1 / -2 / -3 the middle / side mouse buttons.
    class Cmd { public string Group, Id, Name, Kind, PadDef = "", Pad = ""; public int DefSc, DefMods, Sc, Mods, Mouse; }
    static List<Cmd> cmds = new List<Cmd>();
    static readonly string[] MOUSE_INI = { "", "MID", "M4", "M5", "WHEELUP", "WHEELDOWN", "PGUP", "PGDN", "HOME", "END", "INS", "DEL" };
    static readonly string[] MOUSE_SHORT = { "", "Middle", "Mouse 4", "Mouse 5", "Wheel up", "Wheel down", "PgUp", "PgDn", "Home", "End", "Ins", "Del" };
    static readonly int[] SPARE = { 0x25, 0x26, 0x27, 0x08, 0x09, 0x0A, 0x0B };
    static readonly string[] CONTROL_GROUPS = { "Move", "Fight", "View", "Squad", "Map", "Drone", "System", "Tools", "Gamepad", "Uplink" };

    static int[] KeyParse(string spec)
    {
        string s = (spec ?? "").Trim().ToUpperInvariant();
        if (s == "" || s == "-") return new[] { 0, 0 };
        if (s == "MID") return new[] { -1, 0 };
        if (s == "M4" || s == "M5") return new[] { s == "M4" ? -2 : -3, 0 };
        string[] p = s.Split('+');
        int mods = 0;
        for (int i = 0; i < p.Length - 1; i++) mods |= p[i] == "SHIFT" ? 1 : p[i] == "CTRL" ? 2 : p[i] == "ALT" ? 4 : 0;
        int sc;
        return int.TryParse(p[p.Length - 1], NumberStyles.HexNumber, CultureInfo.InvariantCulture, out sc) ? new[] { sc, mods } : new[] { 0, 0 };
    }

    static string KeySpec(int sc, int mods)
    {
        if (sc == 0) return "";
        if (sc < 0) return new[] { "", "MID", "M4", "M5" }[-sc];
        return ((mods & 1) != 0 ? "SHIFT+" : "") + ((mods & 2) != 0 ? "CTRL+" : "") + ((mods & 4) != 0 ? "ALT+" : "") + sc.ToString(sc > 0xFF ? "X4" : "X2");
    }

    static string KeyLabel(int sc, int mods) { return sc == 0 ? "-" : KeyShort(KeySpec(sc, mods), true); }

    static Cmd FindCmd(string id) { return cmds.Find(c => c.Id == id); }

    // the list, then the player's keys: TN+'s settings read as TN+ reads them, Uplink's from this launcher's settings
    static void ControlsLoad()
    {
        cmds = new List<Cmd>();
        string list = Path.Combine(UplinkDir, "data", "controls.txt");
        keysLayout = -1;
        if (!File.Exists(list)) { ControlsUi(); return; }
        foreach (string raw in File.ReadAllLines(list))
        {
            string l = raw.Trim();
            if (l == "" || l.StartsWith("#")) continue;
            string[] p = l.Split('|');
            if (p.Length < 5) continue;
            int[] d = KeyParse(p[3]);
            if (p[4] != "uplink" && d[0] >= 0x80 && d[0] < 0x100) d[0] = 0xE000 | (d[0] & 0x7F);   // (TN+'s 0x80 + code)
            string pd = p.Length > 5 ? p[5].Trim().ToUpperInvariant() : "";
            cmds.Add(new Cmd { Group = p[0], Id = p[1], Name = p[2], Kind = p[4], DefSc = d[0], DefMods = d[1], Sc = d[0], Mods = d[1], PadDef = pd, Pad = pd });
        }
        PadLoad();
        Dictionary<string, string> vals = new Dictionary<string, string>();
        string ini = KeysIni();
        int kv = 0;
        bool sawKeys = false;
        if (File.Exists(ini))
            foreach (string raw in File.ReadAllLines(ini))
            {
                string l = raw.Trim();
                int e = l.IndexOf('=');
                if (l.StartsWith(";") || e <= 0) continue;
                string k = l.Substring(0, e).Trim().ToLowerInvariant(), v = l.Substring(e + 1).Trim();
                if (k.StartsWith("key_") || k.StartsWith("keys_")) sawKeys = true;
                if (k == "keys_version") int.TryParse(v, out kv);
                if (k == "keys_layout") keysLayout = Array.IndexOf(LAYOUT_NAMES, v.ToUpperInvariant());
                vals[k] = v;
            }
        bool old = sawKeys && kv < 4;
        string got;
        foreach (Cmd c in cmds)
        {
            if (c.Kind == "game" || c.Kind == "fixed")
            {
                if (c.Id == "centre" && !old) c.DefSc = 0;
                c.Sc = c.DefSc; c.Mods = c.DefMods;
                if (c.Kind == "game" && vals.TryGetValue("key_game_" + c.Id, out got))
                {
                    int[] k = KeyParse(got);
                    if (k[0] > 0 && k[0] < 0x100 && !(c.Id == "bound" && k[1] != 0))
                    { c.Sc = k[0] >= 0x80 ? 0xE000 | (k[0] & 0x7F) : k[0]; c.Mods = (k[1] & 4) != 0 ? 4 : (k[1] & 2) != 0 ? 2 : k[1] & 1; }
                }
            }
            else if (c.Kind == "tnplus")
            {
                if (c.Id == "freelook" && old) c.DefSc = 0x15;
                c.Sc = vals.TryGetValue("key_" + c.Id, out got) ? KeyParse(got)[0] : c.DefSc;
            }
            else if (c.Kind == "uplink")
            {
                if (c.Id == "oldschool" && Cfg("keys_gen") == "1") { c.DefSc = 0x58; c.DefMods = 0; }   // (see OldKey)
                int[] k = KeyParse(c.Id == "menu" ? MenuKey() : c.Id == "order" ? OrderKey() : c.Id == "photo" ? PhotoKey() :
                    c.Id == "oldschool" ? OldKey() : c.Id == "sharp" ? SharpKey() : c.Id == "shot" ? ShotKey() : c.Id == "fps" ? FpsKey() : c.Id == "record" ? RecordKey() : "");
                c.Sc = k[0]; c.Mods = k[1];
                if (c.Id == "sharp" || c.Id == "shot" || c.Id == "fps")   // (they follow the old school look's key unless set)
                {
                    Cmd o = FindCmd("oldschool");
                    bool plain = o.Mods == 0;
                    int add = c.Id == "sharp" ? 1 : c.Id == "shot" ? 2 : 3;
                    bool has = c.Id == "sharp" ? (o.Mods & 1) == 0 : plain;
                    c.DefSc = has ? o.Sc : 0; c.DefMods = has ? o.Mods | add : 0;
                }
            }
            if (c.Kind == "game" || c.Kind == "tnplus")
                c.Mouse = Math.Max(0, Array.IndexOf(MOUSE_INI, vals.TryGetValue("mouse_" + c.Id, out got) ? got.ToUpperInvariant() : ""));
        }
        // TN+'s ResolveToolClashes: a plain game key on one of its own goes to the first spare key free
        HashSet<int> tools = new HashSet<int>();
        foreach (Cmd c in cmds) if (c.Kind == "tnplus") tools.Add(c.Sc);
        foreach (Cmd c in cmds)
            if (c.Kind == "game" && c.Mods == 0 && c.Sc > 0 && c.Sc < 0x80 && tools.Contains(c.Sc))
                foreach (int f in SPARE)
                    if (!tools.Contains(f) && !cmds.Exists(o => (o.Kind == "game" || o.Kind == "fixed") && o.Sc == f && o.Mods == 0)) { c.Sc = f; break; }
        ViewerKeysLoad();
        ControlsUi();
    }

    // The Uplink menu's key (key_menu): F5 unless another is chosen (F10 is the game's Sensor range)
    static string MenuKey() { string k = Cfg("key_menu").ToUpperInvariant(); return KeyOk(k) && k != "" ? k : "3F"; }

    // commands sharing a key (not the game's fixed keys), keys as they come included: none of those share one (the old
    // school look left F12, the game's Mission info, for \; Centre view has no key, F being the freelook's)
    static Dictionary<string, string> Conflicts()
    {
        Dictionary<string, string> o = new Dictionary<string, string>();
        foreach (Cmd a in cmds)
        {
            if (a.Kind == "fixed" || a.Sc == 0) continue;
            foreach (Cmd b in cmds)
                if (b != a && b.Kind != "fixed" && b.Sc == a.Sc && b.Mods == a.Mods)
                    o[a.Id] = b.Name;
        }
        return o;
    }

    // TN+'s settings: the game's keys not as they come (version 4), its own keys, the second binds; then the co-op build's
    static void ControlsSave()
    {
        string ini = Path.Combine(TnpDir, "TNPlus.ini");
        if (!File.Exists(ini) && File.Exists(KeysIni())) ini = KeysIni();
        List<string> lines = File.Exists(ini) ? new List<string>(File.ReadAllLines(ini)) : new List<string> { "; Terra Nova Plus settings (written by Terra Nova Uplink)" };
        lines.RemoveAll(l => { string t = l.Trim().ToLowerInvariant(); return t.StartsWith("key_game_") || t.StartsWith("mouse_") || t.StartsWith("keys_version") ||
            t.StartsWith("key_freelook") || t.StartsWith("key_noclip") || t.StartsWith("key_distance") || t.StartsWith("key_stereo"); });
        if (keysLayout >= 0) lines.RemoveAll(l => l.Trim().ToLowerInvariant().StartsWith("keys_layout"));
        foreach (Cmd c in cmds) if (c.Kind == "tnplus") lines.Add("key_" + c.Id + " = " + c.Sc.ToString("X2"));
        lines.Add("keys_version = 4");
        if (keysLayout >= 0) lines.Add("keys_layout = " + LAYOUT_NAMES[keysLayout]);
        foreach (Cmd c in cmds)
        {
            if (c.Kind != "game") continue;
            int ds = c.Id == "centre" ? 0 : c.DefSc, dm = c.Id == "centre" ? 0 : c.DefMods;
            if (c.Sc == ds && c.Mods == dm) continue;
            int code = c.Sc >= 0xE000 ? 0x80 | (c.Sc & 0x7F) : c.Sc;
            lines.Add("key_game_" + c.Id + " = " + ((c.Mods & 4) != 0 ? "ALT+" : (c.Mods & 2) != 0 ? "CTRL+" : (c.Mods & 1) != 0 ? "SHIFT+" : "") + code.ToString("X2"));
        }
        foreach (Cmd c in cmds) if (c.Mouse > 0) lines.Add("mouse_" + c.Id + " = " + MOUSE_INI[c.Mouse]);
        try { Directory.CreateDirectory(Path.GetDirectoryName(ini)); File.WriteAllLines(ini, lines); } catch (Exception e) { Status("The keys could not be saved: " + e.Message, CRed); return; }
        if (ini.StartsWith(TnpDir, StringComparison.OrdinalIgnoreCase)) SyncKeys();
        foreach (Cmd c in cmds)
            if (c.Kind == "uplink")
                Set("key_" + c.Id, c.Sc == c.DefSc && c.Mods == c.DefMods ? "" : KeySpec(c.Sc, c.Mods));
        SaveCfg();
        KeyLabels();
        ViewerKeysSave(false);
        ControlsUi();
    }

    // ---- key layouts, as Uplink's Esc menu has them (scripts\controls.gd preset_keys / apply_preset, uplink_menu.gd
    // KEY_PRESETS): TN+'s six (the game's keys, or moves on W A S D / Z Q S D with the letter shortcuts where the
    // keyboard prints them), then a Counter-Strike one on each modern layout, for a co-op guest: the wheel up / down on
    // weapons 1 / 2 and Crouch also on left Ctrl alone, which only the guest's own Uplink turns (viewer.cfg [keys]
    // mod_crouch). Written as that menu writes them: TNPlus.ini keys_layout and key lines, viewer.cfg [keys]
    // uplink_preset ("cs" is the AZERTY one) and mod_<id>.
    static readonly string[] LAYOUT_NAMES = { "GAME", "QWERTY", "AZERTY", "QWERTZ", "DVORAK", "COLEMAK" };
    static readonly string[][] LAYOUT_ROWS = { new[] { "QWERTYUIOP", "ASDFGHJKL;", "ZXCVBNM" }, new[] { "AZERTYUIOP", "QSDFGHJKLM", "WXCVBN" },
        new[] { "QWERTZUIOP", "ASDFGHJKLÖ", "YXCVBNM" }, new[] { "',.PYFGCRL", "AOEUIDHTNS", ";QJKXBMWVZ" }, new[] { "QWFPGJLUY;", "ARSTDHNEIO", "ZXCVBKM" } };
    static readonly string[] LETTER_KEYS = { "full:G", "ir:I", "recentre:N", "v360:B", "maphud:M", "pause:P", "tnext:T", "tprev:Y", "o_attack:A",
        "o_cover:C", "o_caution:D", "o_form:F", "o_hold:H", "o_follow:M", "o_nav:N", "o_pickup:P", "o_retreat:R", "o_status:S", "o_target:T", "exit:X" };
    static readonly string[] TNP_ORDER = { "fwd", "back", "turnl", "turnr", "stop", "sidel", "sider", "jump", "crouch", "bound", "lookup",
        "lookdn", "lookl", "lookr", "centre", "v360", "full", "ir", "zoomin", "zoomout", "mfd", "w1", "w2", "w3", "w4",
        "asf", "tnext", "tprev", "sq1", "sq2", "sq3", "sqall", "drop", "o_attack", "o_cover", "o_caution", "o_form",
        "o_hold", "o_follow", "o_nav", "o_pickup", "o_retreat", "o_status", "o_target", "recentre", "maphud", "mapout",
        "mapin", "squadinfo", "sensor", "wrange", "minfo", "d_up", "d_down", "d_recall", "pause", "objectives", "help",
        "exit", "options", "abort" };
    static readonly string[] KEY_PRESETS = { "Original game keys", "Modern: W A S D (QWERTY)", "Modern: Z Q S D (AZERTY)",
        "Modern: W A S D (QWERTZ)", "Modern (Dvorak)", "Modern (Colemak)" };
    static readonly string[] CS_PRESETS = { "Counter-Strike (QWERTY)", "Counter-Strike (AZERTY)", "Counter-Strike (QWERTZ)",
        "Counter-Strike (Dvorak)", "Counter-Strike (Colemak)" };
    static readonly string[] CS_IDS = { "", "cs_qwerty", "cs", "cs_qwertz", "cs_dvorak", "cs_colemak" };
    static readonly int[] MOD_SCS = { 0x1D, 0xE01D, 0x2A, 0x36, 0x38, 0xE038 };
    const int PRESET_CS = 6, PRESET_CUSTOM = 99;               // Counter-Strike: PRESET_CS + layout - 1
    static int keysLayout = -1;                                // TNPlus.ini keys_layout: the preset picked last, -1: none
    static string uplinkPreset = "";                           // viewer.cfg [keys] uplink_preset
    static Dictionary<string, int> modBinds = new Dictionary<string, int>();   // viewer.cfg [keys] mod_<id>: the guest's Ctrl / Shift / Alt alone

    static int CsLayoutOf(string id) { int l = Array.IndexOf(CS_IDS, (id ?? "").Trim().ToLowerInvariant()); return l > 0 ? l : -1; }

    // the keyboard's layout, from where its letters are (TN+'s DetectLayout): 1 QWERTY ... 5 COLEMAK
    static int DetectLayout()
    {
        Func<char, uint> sc = ch => MapVirtualKey(ch, 0);
        if (sc('A') == 0x10) return 2;
        if (sc('Z') == 0x15) return 3;
        if (sc('F') == 0x12) return 5;
        if (sc('P') == 0x13) return 4;
        return 1;
    }

    // the layouts to try, in order: the given ones, the keyboard's, then the rest
    static List<int> LayoutOrder(params int[] first)
    {
        List<int> o = new List<int>();
        List<int> all = new List<int>(first); all.Add(DetectLayout()); for (int l = 0; l < LAYOUT_NAMES.Length; l++) all.Add(l);
        foreach (int l in all) if (l >= 0 && l < LAYOUT_NAMES.Length && !o.Contains(l)) o.Add(l);
        return o;
    }

    // the keys a preset gives each of TN+'s commands, in TN+'s order (a Counter-Strike preset: its layout's)
    static Dictionary<string, int[]> PresetKeys(int l, List<string> order)
    {
        if (l >= PRESET_CS) l -= PRESET_CS - 1;
        Dictionary<string, int[]> ch = new Dictionary<string, int[]>();
        HashSet<string> fix = new HashSet<string>();
        HashSet<int> tools = new HashSet<int>();
        foreach (Cmd c in cmds) if (c.Kind == "tnplus" && c.Sc > 0) tools.Add(c.Sc);
        foreach (string id in TNP_ORDER)
        {
            Cmd c = FindCmd(id);
            if (c == null) continue;
            order.Add(id);
            ch[id] = id == "centre" ? new[] { 0, 0 } : new[] { c.DefSc, c.DefMods };
            if (c.Kind == "fixed") fix.Add(id);
        }
        if (l > 0)
        {
            foreach (string m in new[] { "back:1F", "stop:2D", "sidel:1E", "sider:20", "turnl:2C", "turnr:2E" })
            {
                string id = m.Split(':')[0];
                if (!ch.ContainsKey(id)) order.Add(id);
                ch[id] = new[] { Convert.ToInt32(m.Split(':')[1], 16), 0 };
            }
            for (bool moved = true; moved; )
            {
                moved = false;
                foreach (string lk in LETTER_KEYS)
                {
                    string id = lk.Split(':')[0];
                    int sc = 0;
                    for (int r = 0; r < 3 && sc == 0; r++) { int i = LAYOUT_ROWS[l - 1][r].IndexOf(lk[lk.Length - 1]); if (i >= 0) sc = new[] { 0x10, 0x1E, 0x2C }[r] + i; }
                    if (!ch.ContainsKey(id) || sc == 0 || sc == ch[id][0]) continue;
                    bool free = !(ch[id][1] == 0 && tools.Contains(sc));
                    foreach (string j in order) if (j != id && ch[j][0] == sc && ch[j][1] == ch[id][1]) { free = false; break; }
                    if (free) { ch[id] = new[] { sc, ch[id][1] }; moved = true; }
                }
            }
        }
        foreach (string id in TNP_ORDER)                          // (off TN+'s own keys, as its ResolveToolClashes)
        {
            if (!ch.ContainsKey(id) || fix.Contains(id) || ch[id][1] != 0 || !tools.Contains(ch[id][0])) continue;
            foreach (int f in SPARE)
                if (!tools.Contains(f) && !order.Exists(j => ch[j][0] == f && ch[j][1] == 0)) { ch[id] = new[] { f, 0 }; break; }
        }
        return ch;
    }

    static bool KeysAs(int l)
    {
        List<string> order = new List<string>();
        Dictionary<string, int[]> ch = PresetKeys(l, order);
        foreach (string id in order) { Cmd c = FindCmd(id); if (c == null || c.Sc != ch[id][0] || c.Mods != ch[id][1]) return false; }
        return true;
    }

    static bool CsWheel() { Cmd a = FindCmd("w1"), b = FindCmd("w2"); return a != null && b != null && a.Mouse == 4 && b.Mouse == 5; }

    static void SetMouse(string id, int m)
    {
        Cmd c = FindCmd(id);
        if (c == null) return;
        foreach (Cmd o in cmds) if (m != 0 && o.Mouse == m) o.Mouse = 0;
        c.Mouse = m;
    }

    // the Counter-Strike layout the keys are still as (its keys, its wheel, left Ctrl alone on Crouch), -1: none
    static int CsLayout()
    {
        int v;
        if (!CsWheel() || modBinds.Count != 1 || !modBinds.TryGetValue("crouch", out v) || v != 0x1D) return -1;
        foreach (int l in LayoutOrder(keysLayout, CsLayoutOf(uplinkPreset))) if (l > 0 && KeysAs(l)) return l;
        return -1;
    }

    // the preset the keys are as (the one picked last first, then the keyboard's), PRESET_CUSTOM: none
    static int CurrentPreset()
    {
        int cl = CsLayout();
        if (cl > 0) return PRESET_CS + cl - 1;
        if (modBinds.Count > 0) return PRESET_CUSTOM;
        foreach (int l in LayoutOrder(keysLayout)) if (KeysAs(l)) return l;
        return PRESET_CUSTOM;
    }

    static void ApplyPreset(int p)
    {
        List<string> order = new List<string>();
        Dictionary<string, int[]> ch = PresetKeys(p, order);
        foreach (string id in order) { Cmd c = FindCmd(id); if (c != null && c.Kind == "game") { c.Sc = ch[id][0]; c.Mods = ch[id][1]; } }
        if (p >= PRESET_CS)
        {
            SetMouse("w1", 4); SetMouse("w2", 5);
            modBinds = new Dictionary<string, int> { { "crouch", 0x1D } };
            keysLayout = p - PRESET_CS + 1;
            uplinkPreset = CS_IDS[keysLayout];
        }
        else
        {
            if (CsLayoutOf(uplinkPreset) > 0 && CsWheel()) { SetMouse("w1", 0); SetMouse("w2", 0); }   // (leaving one: its wheel too)
            modBinds = new Dictionary<string, int>();
            keysLayout = p;
            uplinkPreset = "";
        }
        ControlsSave();
        ViewerKeysSave(true);
    }

    // viewer.cfg [keys]: uplink_preset, mod_<id> (as Godot's ConfigFile writes them)
    static void ViewerKeysLoad()
    {
        uplinkPreset = "";
        modBinds = new Dictionary<string, int>();
        try
        {
            if (!File.Exists(ViewerCfg)) return;
            bool sec = false;
            foreach (string raw in File.ReadAllLines(ViewerCfg))
            {
                string l = raw.Trim();
                if (l.StartsWith("[")) { sec = l == "[keys]"; continue; }
                int e = l.IndexOf('=');
                if (!sec || e <= 0) continue;
                string k = l.Substring(0, e).Trim(), v = l.Substring(e + 1).Trim().Trim('"');
                if (k == "uplink_preset") uplinkPreset = v;
                if (!k.StartsWith("mod_")) continue;
                Cmd c = FindCmd(k.Substring(4));
                int[] m = KeyParse(v);
                if (c != null && c.Kind == "game" && c.DefMods == 0 && (c.DefSc > 0 || c.Id == "centre") && m[1] == 0 && Array.IndexOf(MOD_SCS, m[0]) >= 0
                    && m[0] != (c.Id == "centre" ? 0 : c.DefSc) && !modBinds.ContainsValue(m[0]))
                    modBinds[c.Id] = m[0];
            }
        }
        catch { }
        if (CsLayoutOf(uplinkPreset) > 0 && modBinds.Count == 0) modBinds["crouch"] = 0x1D;   // (as an older Uplink kept it)
    }

    // written when they change, or always after a preset (as Uplink's menu does)
    static void ViewerKeysSave(bool always)
    {
        try
        {
            if (cmds.Count == 0) return;
            uplinkPreset = CS_IDS[Math.Max(CsLayout(), 0)];
            List<string> mine = new List<string> { "uplink_preset=\"" + uplinkPreset + "\"" };
            foreach (KeyValuePair<string, int> b in modBinds) mine.Add("mod_" + b.Key + "=\"" + KeySpec(b.Value, 0) + "\"");
            List<string> ls = File.Exists(ViewerCfg) ? new List<string>(File.ReadAllLines(ViewerCfg)) : new List<string>();
            int at = ls.FindIndex(l => l.Trim() == "[keys]"), end = ls.Count;
            if (at < 0 && !always && uplinkPreset == "" && modBinds.Count == 0) return;
            List<string> had = new List<string>();
            if (at >= 0)
            {
                for (int i = at + 1; i < ls.Count; i++) if (ls[i].TrimStart().StartsWith("[")) { end = i; break; }
                for (int i = end - 1; i > at; i--)
                {
                    string t = ls[i].Trim();
                    if (t.StartsWith("uplink_preset") || t.StartsWith("mod_")) { had.Insert(0, t); ls.RemoveAt(i); end--; }
                }
                if (!always && string.Join("\n", had.ToArray()) == string.Join("\n", mine.ToArray())) return;
                while (end - 1 > at && ls[end - 1].Trim() == "") end--;
                ls.InsertRange(end, mine);
            }
            else
            {
                while (ls.Count > 0 && ls[ls.Count - 1].Trim() == "") ls.RemoveAt(ls.Count - 1);
                if (ls.Count > 0) ls.Add("");
                ls.Add("[keys]"); ls.Add("");
                ls.AddRange(mine);
            }
            Directory.CreateDirectory(GodotData);
            File.WriteAllText(ViewerCfg, string.Join("\n", ls.ToArray()) + "\n");
        }
        catch (Exception e) { Status("The keys could not be saved in Uplink's settings: " + e.Message, CRed); }
    }

    static Surface controlsPage;
    static Drop keyPreset;
    static Txt keySearchLabel, csNote;
    static List<int> presetIds = new List<int>();
    static bool presetQuiet;

    // the page as the list is: no list (Uplink not there yet), its one line alone; else the preset the keys are as
    static void ControlsUi()
    {
        if (form == null || keyPreset == null) return;
        if (form.InvokeRequired) { form.BeginInvoke((Action)ControlsUi); return; }
        bool any = cmds.Count > 0;
        keySearch.Visible = keySearchLabel.Visible = keyPreset.Visible = csNote.Visible = any;
        controlsPage.Invalidate();
        if (!any) return;
        presetQuiet = true;
        keyPreset.Selected = Math.Max(0, presetIds.IndexOf(CurrentPreset()));
        presetQuiet = false;
        keyPreset.Invalidate();
    }

    static KeyList keyList;
    static TextBox keySearch;

    static void BuildControls(Surface pg)
    {
        pg.Look = delegate(Graphics g) {
            g.Clear(CBack);
            Spaced(g, "KEYS", F14s, COrange, 18, 155, 1.2f);
            if (cmds.Count > 0) { Str(g, "KEY", F10b, CDim, 18 + 262, 184); Str(g, "MOUSE", F10b, CDim, 18 + 370, 184); Str(g, "GAMEPAD", F10b, CDim, 18 + 466, 184); }
        };
        controlsPage = pg;
        const int X = 13, RH = 29, HW = (MW - 36 - 2 * X - 20) / 2;
        EventHandler save = delegate { SaveOptions(); };
        Surface mc = Card(pg, "MOUSE AND MOVEMENT", COrange, null, 18, 16, MW - 36, 127);
        sensLabel = new Txt { Text = "Mouse speed", Location = new Point(X, 32), Size = new Size(122, RH) };
        mc.Controls.Add(sensLabel);
        sensBar = new Slide { Text = "Mouse speed", Minimum = 2, Maximum = 30, Value = 10, Location = new Point(X + 122, 32 + 4), Size = new Size(HW - 122, 21) };
        sensBar.Changed += delegate { SensLabel(); SaveOptions(); };
        mc.Controls.Add(sensBar);
        invertBox = Row(mc, "Invert mouse", X + HW + 20, 32, HW, COrange, save);
        // his own look drawn at once, at the window's rate, not at the game's 65 to 72 pictures a second (own_look.gd,
        // TN_OWN_LOOK; solo and host; on unless turned off)
        lookTick = Row(mc, "Instant mouse look", X, 32 + RH, HW, COrange, save);
        // Shift with a move key: the game's Bound (a leap every four strides, its only fast pace), or a run without the
        // leap at the same pace (Uplink's bridge: TN_RUN)
        runTick = Row(mc, "Run instead of Bound", X + HW + 20, 32 + RH, HW, COrange, save);
        // the photo mode's key (TN_KEY_PHOTO): the game paused, a free camera, pictures; the screenshot's (to Pictures)
        mc.Controls.Add(new Txt { Text = "Photo mode", Location = new Point(X, 32 + 2 * RH), Size = new Size(120, RH) });
        photoKeyBtn = Key(mc, X + HW - 110, 32 + 2 * RH, 110); photoKeyBtn.Click += delegate { AskPhotoKey(); };
        mc.Controls.Add(new Txt { Text = "Screenshot", Em = "to Pictures", Location = new Point(X + HW + 20, 32 + 2 * RH), Size = new Size(150, RH) });
        shotKeyBtn = Key(mc, X + HW + 20 + HW - 110, 32 + 2 * RH, 110); shotKeyBtn.Click += delegate { AskShotKey(); };

        // the gamepad (TN_NO_PAD: Uplink reads none; solo, host and guest): off unless asked for, a trigger that does not
        // come back to zero keeps firing
        padBox = new Switch { Text = "Gamepad", F = F12, Location = new Point(150, 148), Size = new Size(130, 28) };
        padBox.CheckedChanged += save;
        pg.Controls.Add(padBox);
        keySearch = new TextBox { Location = new Point(MW - 18 - 220, 149), Size = new Size(220, 24), BackColor = CButton, ForeColor = CText,
            BorderStyle = BorderStyle.FixedSingle, Font = F12 };
        keySearch.TextChanged += delegate { keyList.Filter = keySearch.Text; keyList.Top0 = 0; keyList.Invalidate(); };
        pg.Controls.Add(keySearch);
        keySearchLabel = new Txt { Text = "Search", F = F11, Ink = CDim, Location = new Point(MW - 18 - 220 - 50, 151), Size = new Size(48, 20) };
        pg.Controls.Add(keySearchLabel);
        keyList = new KeyList { Text = "Keys", Location = new Point(18, 198), Size = new Size(MW - 36, 200) };
        pg.Controls.Add(keyList);
        csNote = new Txt { Text = "The Counter-Strike layouts are for a co-op guest: Ctrl alone crouches only for the guest.",
            F = F11, Ink = CDim, Location = new Point(18, 402), Size = new Size(MW - 36, 16) };
        pg.Controls.Add(csNote);
        pg.Controls.Add(new Txt { Text = "Keys are bound by position (labels follow your keyboard layout). The game's keys apply the next time",
            F = F11, Ink = CDim, Location = new Point(18, 422), Size = new Size(MW - 36, 16) });
        pg.Controls.Add(new Txt { Text = "the game starts, Uplink's the next time Uplink starts (or at once via Esc > Controls in game).",
            F = F11, Ink = CDim, Location = new Point(18, 438), Size = new Size(MW - 36, 16) });
        // the key layouts of Uplink's Esc menu (ApplyPreset), the keyboard's marked; Custom once a key is changed
        int det = DetectLayout();
        List<string> names = new List<string>();
        presetIds = new List<int>();
        for (int l = 0; l < KEY_PRESETS.Length; l++)
        {
            names.Add(KEY_PRESETS[l] + (l == det ? "  (your keyboard)" : "")); presetIds.Add(l);
            if (l > 0) { names.Add(CS_PRESETS[l - 1] + ", co-op guest"); presetIds.Add(PRESET_CS + l - 1); }
        }
        names.Add("Custom"); presetIds.Add(PRESET_CUSTOM);
        keyPreset = new Drop { Text = "Key layout", Items = names, Location = new Point(MW - 18 - 276, 460), Size = new Size(276, 24) };
        keyPreset.Changed += delegate {
            int p = presetIds[keyPreset.Selected];
            if (presetQuiet || cmds.Count == 0) return;
            if (p == PRESET_CUSTOM) { ControlsUi(); return; }
            ApplyPreset(p);
            keyList.Invalidate();
            Status("Keys: " + names[keyPreset.Selected].Replace("  (your keyboard)", "") + ".", CGreen);
        };
        pg.Controls.Add(keyPreset);
        Btn reset = Key(pg, 18, 460, 140, 24, "Reset to defaults");     // (the row: 24 high, it ends above the toast's strip)
        reset.Click += delegate {
            if (!Ask("Reset every key to its default (freelook on F, the old school look on \\, Centre view without a key)?")) return;
            modBinds = new Dictionary<string, int>();
            foreach (Cmd c in cmds)
            {
                bool now = c.Id == "centre" || c.Id == "freelook" || c.Id == "oldschool";    // (as a new installation has them)
                c.Sc = c.Id == "centre" ? 0 : c.Id == "freelook" ? 0x21 : c.Id == "oldschool" ? 0x2B : c.DefSc; c.Mods = now ? 0 : c.DefMods; c.Mouse = 0; c.Pad = c.PadDef;
            }
            padSticks = new Dictionary<string, string>();
            ControlsSave(); PadSave(); ControlsLoad(); keyList.Invalidate(); Status("All keys reset to defaults.", CGreen);   // (read again: the old school look's three companions follow its key)
        };
        Btn sticks = Key(pg, 18 + 148, 460, 140, 24, "Gamepad sticks…");
        sticks.Click += delegate { using (PadSticks d = new PadSticks()) d.ShowDialog(form); };
    }

    // a key asked for, for a command
    static void AskControl(Cmd c)
    {
        using (KeyAsk d = c.Id == "order" ? new KeyAsk(c.Name.ToLowerInvariant(), KeyLabel(c.Sc, c.Mods), true) : c.Kind == "tnplus" ? new KeyAsk(c.Name.ToLowerInvariant(), KeyLabel(c.Sc, c.Mods)).NoMods(KeyLabel(c.Sc, c.Mods))
                                          : new KeyAsk(c.Name.ToLowerInvariant(), KeyLabel(c.Sc, c.Mods)))
        {
            if (d.ShowDialog(form) != DialogResult.OK) return;
            int[] k = d.Spec == "" ? new[] { c.DefSc, c.DefMods } : KeyParse(d.Spec);
            if (c.Kind == "game" && (k[1] & 4) != 0) k[1] = 4;                      // (the game takes one modifier)
            else if (c.Kind == "game" && (k[1] & 2) != 0) k[1] = 2;
            if (c.Kind == "tnplus") k[1] = 0;
            if (c.Kind != "uplink" && k[0] >= 0xE000 && Array.IndexOf(new[] { 0x47, 0x49, 0x4F, 0x51, 0x52, 0x53 }, k[0] & 0xFF) >= 0 && c.Kind == "tnplus")
            { Status("PgUp / PgDn, Home / End, Ins / Del go in the MOUSE column, as a second bind.", CAmber); return; }
            c.Sc = k[0]; c.Mods = k[1];
            if (c.Kind == "game") modBinds.Remove(c.Id);             // (as Uplink's menu: a key set takes the Ctrl alone away)
            ControlsSave();
            string clash;
            Status(c.Name + ": " + KeyLabel(c.Sc, c.Mods) + (Conflicts().TryGetValue(c.Id, out clash) ? ". Also the key of " + clash + "." : "."),
                Conflicts().ContainsKey(c.Id) ? CAmber : CGreen);
        }
        keyList.Invalidate();
    }

    static void AskMouse(Cmd c, Control at, Point p)
    {
        ContextMenuStrip m = Menu();
        for (int i = 0; i < MOUSE_SHORT.Length; i++)
        {
            int k = i;
            ToolStripItem it = m.Items.Add(i == 0 ? "None" : MOUSE_SHORT[i], null, delegate {
                foreach (Cmd o in cmds) if (k != 0 && o.Mouse == k) o.Mouse = 0;
                c.Mouse = k; ControlsSave(); keyList.Invalidate();
            });
            if (i == c.Mouse) it.Font = new Font(it.Font, FontStyle.Bold);
        }
        m.Show(at, p);
    }

    // ------------------------------------------------------------------ the gamepad
    // Uplink reads it (scripts\pad_map.gd), solo, host and co-op guest alike: a button presses the command's key as the
    // player has it, the sticks move and look (the guest's go to the host as his gamepad). The list's sixth column is the
    // binding as it comes; the player's are in Uplink's viewer.cfg, [gamepad] (bind_<id> = "B3" / "A5+" / "": none, and
    // the sticks' settings), which Uplink reads as it starts and its in-game Controls page writes: one place for both.
    // Godot's numbers: B0 A, B1 B, B2 X, B3 Y, B4 Back, B6 Start, B7 / B8 the sticks pressed, B9 LB, B10 RB, B11-B14 the
    // D-pad; A0 / A1 left stick, A2 / A3 right stick, A4 LT, A5 RT.
    static Dictionary<string, string> padSticks = new Dictionary<string, string>();     // sens_x, sens_y, invert_y, dead, swap, trigger
    static readonly string[] PAD_STICK_KEYS = { "sens_x", "sens_y", "invert_y", "dead", "swap", "trigger" };
    static readonly string[] PAD_STICK_DEF = { "1.0", "1.0", "false", "0.2", "false", "0.25" };

    static bool PadOk(Cmd c) { return c.Kind == "game" || c.Kind == "pad" || c.Kind == "uplink" || c.Kind == "tnplus"; }

    static string PadName(string s)
    {
        s = (s ?? "").Trim().ToUpperInvariant();
        if (s == "") return "-";
        if (s == "A4+") return "LT";
        if (s == "A5+") return "RT";
        string[] ax = { "A0-", "Left stick left", "A0+", "Left stick right", "A1-", "Left stick up", "A1+", "Left stick down",
            "A2-", "Right stick left", "A2+", "Right stick right", "A3-", "Right stick up", "A3+", "Right stick down" };
        for (int i = 0; i < ax.Length; i += 2) if (ax[i] == s) return ax[i + 1];
        string[] bn = { "A", "B", "X", "Y", "Back", "Guide", "Start", "Left stick press", "Right stick press", "LB", "RB",
            "D-pad up", "D-pad down", "D-pad left", "D-pad right" };
        int b;
        if (s.StartsWith("B") && int.TryParse(s.Substring(1), out b)) return b >= 0 && b < bn.Length ? bn[b] : "Button " + b;
        return s;
    }

    static Dictionary<string, string> PadConflicts()
    {
        Dictionary<string, string> o = new Dictionary<string, string>();
        foreach (Cmd a in cmds)
            if (PadOk(a) && a.Pad != "")
                foreach (Cmd b in cmds) if (b != a && PadOk(b) && b.Pad == a.Pad) o[a.Id] = b.Name;
        return o;
    }

    static void PadLoad()
    {
        padSticks = new Dictionary<string, string>();
        try
        {
            if (!File.Exists(ViewerCfg)) return;
            bool sec = false;
            foreach (string raw in File.ReadAllLines(ViewerCfg))
            {
                string l = raw.Trim();
                if (l.StartsWith("[")) { sec = l == "[gamepad]"; continue; }
                int e = l.IndexOf('=');
                if (!sec || e <= 0) continue;
                string k = l.Substring(0, e).Trim(), v = l.Substring(e + 1).Trim().Trim('"');
                if (k.StartsWith("bind_")) { Cmd c = FindCmd(k.Substring(5)); if (c != null && PadOk(c)) c.Pad = v.ToUpperInvariant(); }
                else if (Array.IndexOf(PAD_STICK_KEYS, k) >= 0) padSticks[k] = v;
            }
        }
        catch { }
    }

    static string PadStick(string k) { string v; return padSticks.TryGetValue(k, out v) ? v : PAD_STICK_DEF[Array.IndexOf(PAD_STICK_KEYS, k)]; }

    // the [gamepad] section written again (the rest of viewer.cfg kept)
    static void PadSave()
    {
        try
        {
            List<string> keep = new List<string>();
            if (File.Exists(ViewerCfg))
            {
                bool sec = false;
                foreach (string raw in File.ReadAllLines(ViewerCfg))
                {
                    string l = raw.Trim();
                    if (l.StartsWith("[")) sec = l == "[gamepad]";
                    if (!sec) keep.Add(raw);
                }
            }
            while (keep.Count > 0 && keep[keep.Count - 1].Trim() == "") keep.RemoveAt(keep.Count - 1);
            List<string> mine = new List<string>();
            foreach (Cmd c in cmds) if (PadOk(c) && c.Pad != c.PadDef) mine.Add("bind_" + c.Id + "=\"" + c.Pad + "\"");
            for (int i = 0; i < PAD_STICK_KEYS.Length; i++)
            {
                string v = PadStick(PAD_STICK_KEYS[i]);
                if (v != PAD_STICK_DEF[i]) mine.Add(PAD_STICK_KEYS[i] + "=" + v);
            }
            if (mine.Count > 0) { if (keep.Count > 0) keep.Add(""); keep.Add("[gamepad]"); keep.Add(""); keep.AddRange(mine); }
            Directory.CreateDirectory(GodotData);
            File.WriteAllText(ViewerCfg, string.Join("\n", keep.ToArray()) + "\n");
        }
        catch (Exception e) { Status("The gamepad settings could not be saved: " + e.Message, CRed); }
    }

    static void AskPad(Cmd c)
    {
        using (PadAsk d = new PadAsk(c.Name.ToLowerInvariant(), PadName(c.Pad)))
        {
            if (d.ShowDialog(form) != DialogResult.OK) return;
            c.Pad = d.Spec;
            PadSave();
            string clash;
            bool bad = PadConflicts().TryGetValue(c.Id, out clash);
            Status(c.Name + " (gamepad): " + PadName(c.Pad) + (bad ? ". Also on " + clash + ": change one of them." : "."), bad ? CAmber : CGreen);
        }
        keyList.Invalidate();
    }

    [StructLayout(LayoutKind.Sequential)]
    struct XState { public uint Packet; public ushort Buttons; public byte LT, RT; public short LX, LY, RX, RY; }
    [DllImport("xinput1_4.dll", EntryPoint = "XInputGetState")] static extern int XInputGetState(int user, out XState s);

    // what is pressed on the first XInput pad, as Godot names it (B<n>, A<n>+/-); checks: TN_TEST_PAD_INPUT after 1 s
    static HashSet<string> PadNow(DateTime since)
    {
        HashSet<string> o = new HashSet<string>();
        string test = Environment.GetEnvironmentVariable("TN_TEST_PAD_INPUT");
        if (test != null) { if ((DateTime.Now - since).TotalSeconds > 1.0 && test != "") o.Add(test.ToUpperInvariant()); return o; }
        XState s;
        try { if (XInputGetState(0, out s) != 0) return o; } catch { return o; }
        int[,] map = { { 0x1000, 0 }, { 0x2000, 1 }, { 0x4000, 2 }, { 0x8000, 3 }, { 0x20, 4 }, { 0x10, 6 }, { 0x40, 7 }, { 0x80, 8 },
            { 0x100, 9 }, { 0x200, 10 }, { 0x1, 11 }, { 0x2, 12 }, { 0x4, 13 }, { 0x8, 14 } };
        for (int i = 0; i < map.GetLength(0); i++) if ((s.Buttons & map[i, 0]) != 0) o.Add("B" + map[i, 1]);
        if (s.LT > 153) o.Add("A4+");
        if (s.RT > 153) o.Add("A5+");
        const int th = 19660;                                  // (0.6 of the way)
        if (s.LX > th) o.Add("A0+"); if (s.LX < -th) o.Add("A0-");
        if (s.LY > th) o.Add("A1-"); if (s.LY < -th) o.Add("A1+");    // (XInput: up positive; Godot: up negative)
        if (s.RX > th) o.Add("A2+"); if (s.RX < -th) o.Add("A2-");
        if (s.RY > th) o.Add("A3-"); if (s.RY < -th) o.Add("A3+");
        return o;
    }

    // a gamepad input asked for: the first one pressed that was not already held when the window opened
    class PadAsk : Form
    {
        public string Spec;
        System.Windows.Forms.Timer poll;
        HashSet<string> held;
        DateTime t0 = DateTime.Now;
        public PadAsk(string what, string now)
        {
            Text = "Gamepad"; ClientSize = new Size(440, 150); FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false; StartPosition = FormStartPosition.CenterParent; BackColor = CBack; ForeColor = CText;
            Font = form.Font; ShowInTaskbar = false; KeyPreview = true;
            Controls.Add(new Label { Text = "Press a button on the gamepad for " + what + ".", Location = new Point(16, 18), Size = new Size(408, 22),
                Font = Px(14f, 600), ForeColor = CAmber });
            Controls.Add(new Label { Text = "Now: " + now + ".  A button, a trigger, or a stick pushed far.", Location = new Point(16, 48), Size = new Size(408, 20) });
            Controls.Add(new Label { Text = "Esc: change nothing.    Del: none.", Location = new Point(16, 72), Size = new Size(408, 20), ForeColor = CDim });
            held = PadNow(t0);
            poll = new System.Windows.Forms.Timer { Interval = 25 };
            poll.Tick += delegate {
                HashSet<string> n = PadNow(t0);
                foreach (string s in n) if (!held.Contains(s)) { poll.Stop(); Spec = s; DialogResult = DialogResult.OK; return; }
                held.IntersectWith(n);                           // (let go: it may be pressed again)
            };
            poll.Start();
        }
        protected override void OnLoad(EventArgs e) { Dpi(this); base.OnLoad(e); }
        protected override void OnFormClosed(FormClosedEventArgs e) { poll.Stop(); poll.Dispose(); base.OnFormClosed(e); }
        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (keyData == Keys.Escape) { DialogResult = DialogResult.Cancel; return true; }
            if (keyData == Keys.Delete || keyData == Keys.Back) { Spec = ""; DialogResult = DialogResult.OK; return true; }
            return base.ProcessCmdKey(ref msg, keyData);
        }
    }

    // the sticks: how fast the look stick turns, up / down inverted, the dead zone, which stick moves, the triggers
    class PadSticks : Form
    {
        public PadSticks()
        {
            Text = "Gamepad sticks"; ClientSize = new Size(440, 330); FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false; StartPosition = FormStartPosition.CenterParent; BackColor = CBack; ForeColor = CText;
            Font = form.Font; ShowInTaskbar = false;
            Controls.Add(new Label { Text = "Gamepad sticks", Location = new Point(16, 14), Size = new Size(408, 22), Font = Px(14f, 600), ForeColor = CAmber });
            int y = 46;
            Slide("Look speed, left / right", "sens_x", 25, 200, 100f, ref y);
            Slide("Look speed, up / down", "sens_y", 25, 200, 100f, ref y);
            Slide("Stick dead zone", "dead", 0, 60, 100f, ref y);
            Slide("Trigger threshold", "trigger", 5, 95, 100f, ref y);
            Check("Look up / down inverted", "invert_y", ref y);
            Check("Swap the sticks (right stick moves, left looks)", "swap", ref y);
            Button ok = new Button { Text = "Close", Location = new Point(440 - 16 - 100, y + 6), Size = new Size(100, 28), FlatStyle = FlatStyle.Flat, BackColor = CButton };
            ok.Click += delegate { Close(); };
            Controls.Add(ok);
            CancelButton = ok;
        }
        void Slide(string text, string key, int lo, int hi, float scale, ref int y)
        {
            Controls.Add(new Label { Text = text, Location = new Point(16, y + 6), Size = new Size(170, 20) });
            float v;
            float.TryParse(PadStick(key), NumberStyles.Float, CultureInfo.InvariantCulture, out v);
            TrackBar tb = new TrackBar { Minimum = lo, Maximum = hi, Value = Math.Max(lo, Math.Min(hi, (int)Math.Round(v * scale))), TickStyle = TickStyle.None,
                Location = new Point(190, y), Size = new Size(180, 30), Name = "pad_" + key };
            Label n = new Label { Text = (tb.Value / scale).ToString("0.00", CultureInfo.InvariantCulture), Location = new Point(376, y + 6), Size = new Size(50, 20), ForeColor = CDim };
            tb.ValueChanged += delegate {
                padSticks[key] = (tb.Value / scale).ToString("0.0#", CultureInfo.InvariantCulture);
                n.Text = (tb.Value / scale).ToString("0.00", CultureInfo.InvariantCulture);
                PadSave();
            };
            Controls.Add(tb); Controls.Add(n);
            y += 36;
        }
        void Check(string text, string key, ref int y)
        {
            CheckBox c = new CheckBox { Text = text, Checked = PadStick(key) == "true", Location = new Point(16, y + 2), Size = new Size(408, 24), Name = "pad_" + key };
            c.CheckedChanged += delegate { padSticks[key] = c.Checked ? "true" : "false"; PadSave(); };
            Controls.Add(c);
            y += 30;
        }
        protected override void OnLoad(EventArgs e) { Dpi(this); base.OnLoad(e); }
    }


    // the list: group names, then per command its name, its key, its second bind; the mouse wheel scrolls it
    class KeyList : Drawn
    {
        public string Filter = "";
        public int Top0;
        int hotRow = -1, hotCol = -1;
        const int RH = 25;
        public KeyList() : base(true) { }
        List<object> Rows()
        {
            List<object> l = new List<object>();
            string q = (Filter ?? "").Trim().ToLowerInvariant();
            foreach (string g in CONTROL_GROUPS)
            {
                bool any = false;
                foreach (Cmd c in cmds)
                {
                    if (c.Group != g || (q != "" && c.Name.ToLowerInvariant().IndexOf(q) < 0 && g.ToLowerInvariant().IndexOf(q) < 0)) continue;
                    if (!any) { l.Add(g); any = true; }
                    l.Add(c);
                }
            }
            return l;
        }
        int Fits { get { return (int)(H / RH); } }
        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            Top0 = Math.Max(0, Math.Min(Rows().Count - Fits, Top0 - Math.Sign(e.Delta) * 3));
            Invalidate();
        }
        protected override bool IsInputKey(Keys k) { return k == Keys.Up || k == Keys.Down || k == Keys.PageUp || k == Keys.PageDown || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e)
        {
            int n = e.KeyCode == Keys.Down ? 1 : e.KeyCode == Keys.Up ? -1 : e.KeyCode == Keys.PageDown ? Fits : e.KeyCode == Keys.PageUp ? -Fits : 0;
            if (n != 0) { Top0 = Math.Max(0, Math.Min(Rows().Count - Fits, Top0 + n)); Invalidate(); }
        }
        void Hit(MouseEventArgs e, out int row, out int col)
        {
            float x = e.X / K, y = e.Y / K;
            row = Top0 + (int)(y / RH);
            col = x >= 254 && x < 356 ? 1 : x >= 362 && x < 450 ? 2 : x >= 456 && x < 562 ? 3 : 0;
        }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            int r, c; Hit(e, out r, out c);
            if (r != hotRow || c != hotCol) { hotRow = r; hotCol = c; Invalidate(); }
        }
        protected override void OnMouseLeave(EventArgs e) { hotRow = hotCol = -1; base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            int r, col; Hit(e, out r, out col);
            List<object> rows = Rows();
            Cmd c = r >= 0 && r < rows.Count ? rows[r] as Cmd : null;
            if (c == null || c.Kind == "fixed" || e.Button != MouseButtons.Left) return;
            if (col == 1 && c.Kind != "pad") AskControl(c);
            else if (col == 2 && (c.Kind == "game" || c.Kind == "tnplus")) AskMouse(c, this, e.Location);
            else if (col == 3 && PadOk(c)) AskPad(c);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            List<object> rows = Rows();
            Dictionary<string, string> clash = Conflicts(), pclash = PadConflicts();
            if (cmds.Count == 0) { Str(g, "The list comes with Uplink: start once (PLAY or MAP VIEWER) so that it is installed.", F12, CDim, 0, 6); return; }
            for (int i = 0; i < Fits && Top0 + i < rows.Count; i++)
            {
                float y = i * RH;
                string grp = rows[Top0 + i] as string;
                if (grp != null) { Spaced(g, grp.ToUpperInvariant(), F10b, grp == "Uplink" ? CBlue : COrange, 2, y + 8, 1.2f); continue; }
                Cmd c = (Cmd)rows[Top0 + i];
                string cl, pcl;
                bool bad = clash.TryGetValue(c.Id, out cl), pbad = pclash.TryGetValue(c.Id, out pcl);
                StrIn(g, c.Name + (bad ? "   (also " + cl + ")" : pbad ? "   (pad: also " + pcl + ")" : ""), F12, bad || pbad ? CRed : c.Kind == "fixed" ? CDim : CText,
                    new RectangleF(10, y, 240, RH), TFLeft);
                bool hot = Top0 + i == hotRow;
                if (c.Kind != "pad")
                    DrawBox(g, new RectangleF(254, y + 2, 102, RH - 4), KeyLabel(c.Sc, c.Mods), c.Kind == "fixed" ? CDim : c.Sc != c.DefSc || c.Mods != c.DefMods ? COrange : CText,
                        hot && hotCol == 1 && c.Kind != "fixed", c.Kind == "fixed");
                if (c.Kind == "game" || c.Kind == "tnplus")
                    DrawBox(g, new RectangleF(362, y + 2, 88, RH - 4), c.Mouse > 0 ? MOUSE_SHORT[c.Mouse] : "+", c.Mouse > 0 ? CText : CDim, hot && hotCol == 2, false);
                if (PadOk(c))
                    DrawBox(g, new RectangleF(456, y + 2, 106, RH - 4), c.Pad != "" ? PadName(c.Pad) : "+", pbad ? CRed : c.Pad != c.PadDef ? COrange : c.Pad != "" ? CText : CDim,
                        hot && hotCol == 3, false);
            }
            if (rows.Count > Fits)                       // where in the list
            {
                float h = H * Fits / rows.Count, y = (H - h) * Top0 / Math.Max(1, rows.Count - Fits);
                using (Brush b = new SolidBrush(CButtonLine)) g.FillRectangle(b, W - 4, y, 3, h);
            }
        }
        static void DrawBox(Graphics g, RectangleF r, string t, Color ink, bool hot, bool off)
        {
            using (GraphicsPath p = Round(r, 4))
            {
                using (Brush b = new SolidBrush(off ? CBack : hot ? Mix(CButton, Color.White, 0.08f) : CButton)) g.FillPath(b, p);
                using (Pen l = new Pen(hot ? Mix(CButtonLine, Color.White, 0.3f) : CButtonLine)) g.DrawPath(l, p);
            }
            StrIn(g, t, F11, ink, r, TFMid);
        }
    }

    // What the in-game menu changed (its Options, its Controls page's Uplink keys): kept in Uplink's viewer.cfg,
    // [launcher], with the time; taken over here when newer than what this launcher last took (at start, and each
    // time its window comes to the front), and given to Uplink at the next start
    static void AdoptNow()
    {
        if (!AdoptGameSettings() || sizeBox == null) return;
        bool was = loading; loading = true; LoadOptions(); loading = was; KeyLabels(); MusicUi();
    }

    static bool AdoptGameSettings()
    {
        Dictionary<string, string> s = new Dictionary<string, string>();
        try
        {
            string f = Path.Combine(GodotData, "viewer.cfg");
            if (!File.Exists(f)) return false;
            bool sec = false;
            foreach (string raw in File.ReadAllLines(f))
            {
                string l = raw.Trim();
                if (l.StartsWith("[")) { sec = l == "[launcher]"; continue; }
                int e = l.IndexOf('=');
                if (sec && e > 0) s[l.Substring(0, e).Trim()] = l.Substring(e + 1).Trim().Trim('"');
            }
        }
        catch { return false; }
        long stamp, had;
        string st;
        if (!s.TryGetValue("stamp", out st) || !long.TryParse(st, out stamp) || (long.TryParse(Cfg("game_stamp"), out had) && had >= stamp)) return false;
        string[] allowed = { "mouse", "old_school", "fx_marks", "fx_lights", "fx_cloud_shadows", "fx_look_down", "fx_cliffs", "fx_stars", "fx_tracks", "fx_smoke", "fx_mirror", "gfx_preset", "water_ripples",
            "key_menu", "key_order", "key_photo", "key_oldschool", "key_sharp", "key_shot", "key_fps", "key_record",
            "hud_colours", "crosshair", "fps_cap", "fps_counter", "window",          // (its Graphics page)
            "subtitles", "invert_y", "gamepad", "shift_run", "order_wheel", "strict_orders", "skip_intro", "instant_look" };   // (its Options page)
        foreach (string k in allowed)
        {
            string v;
            if (!s.TryGetValue(k, out v)) continue;
            if (k.StartsWith("key_") && v != "" && !KeyOk(v.ToUpperInvariant()) && v != "MID" && v != "M4" && v != "M5") continue;
            Set(k, v);
        }
        AdoptAccessibility(s);
        // the music device (its Options page, for the game's next start): written to the TNPlus.ini files as the
        // Settings page does (only here: Uplink never writes into Terra Nova Plus's own files)
        string mu;
        if (s.TryGetValue("music", out mu) && Array.IndexOf(MUSIC, mu.ToUpperInvariant()) >= 0 && Array.IndexOf(MUSIC, mu.ToUpperInvariant()) != Music())
        {
            try { WriteMusic(Array.IndexOf(MUSIC, mu.ToUpperInvariant())); }
            catch (Exception e) { Log("the music device from Uplink's menu could not be written: " + e.Message); }
        }
        Set("game_stamp", stamp.ToString());
        SaveCfg();
        Log("settings changed in Uplink's menu taken over");
        return true;
    }

    // ------------------------------------------------------------------ the game's keys, the same in both TN+
    // TN+ reads the game's keys in TNPlus.ini next to its exe (key_game_<id> = [SHIFT+|CTRL+|ALT+]scancode); Uplink's
    // Controls page writes them there (ControlsSave). The co-op build gets the same keys (SyncKeys), and a guest's keys
    // are turned by Uplink from them (KeyMap). TN+'s own key window and importing the keys of another TN+ are not
    // offered by this launcher: Uplink's Controls page is the one place for keys
    static readonly string[] KEY_LINES = { "key_", "keys_", "mouse_", "invert_y" };

    // the key lines of one TNPlus.ini into another (its other settings kept)
    static int CopyKeys(string from, string to)
    {
        if (!File.Exists(from)) return 0;
        List<string> mine = File.Exists(to) ? new List<string>(File.ReadAllLines(to)) : new List<string>();
        mine.RemoveAll(l => Array.Exists(KEY_LINES, k => l.TrimStart().StartsWith(k)));
        int n = 0;
        foreach (string l in File.ReadAllLines(from))
            if (Array.Exists(KEY_LINES, k => l.TrimStart().StartsWith(k))) { mine.Add(l); n++; }
        Directory.CreateDirectory(Path.GetDirectoryName(to));
        File.WriteAllLines(to, mine);
        return n;
    }

    static void SyncKeys()
    {
        string solo = Path.Combine(TnpDir, "TNPlus.ini");
        if (File.Exists(solo) && Directory.Exists(TnpCoopDir)) CopyKeys(solo, Path.Combine(TnpCoopDir, "TNPlus.ini"));
    }

    // TN+'s commands that have a key of their own by default (id, scancode): the guest's keys are turned by Uplink
    static readonly string[] DEFAULT_KEYS = {
        "fwd:11", "back:2D", "turnl:1E", "turnr:20", "stop:1F", "sidel:2C", "sider:2E", "jump:39", "crouch:29", "bound:2A",
        "lookup:13", "lookdn:2F", "lookl:10", "lookr:12", "centre:21", "v360:30", "full:22", "ir:17", "zoomin:0D",
        "zoomout:0C", "mfd:0F", "w1:02", "w2:03", "w3:04", "w4:05", "asf:06", "tnext:14", "tprev:15",
        "sq1:3B", "sq2:3C", "sq3:3D", "sqall:3E", "drop:1C", "recentre:31", "maphud:32", "mapout:33", "mapin:34",
        "squadinfo:43", "sensor:44", "wrange:57", "minfo:58" };

    // TN+'s other commands (TNPlusKeys.cs), which come with a modifier or have no key to turn for a guest: with
    // DEFAULT_KEYS, every command a second bind can press
    static readonly string[] CHORD_KEYS = {
        "o_attack:ALT+1E", "o_cover:ALT+2E", "o_caution:ALT+20", "o_form:ALT+21", "o_hold:ALT+23", "o_follow:ALT+32",
        "o_nav:ALT+31", "o_pickup:ALT+19", "o_retreat:ALT+13", "o_status:ALT+1F", "o_target:ALT+14",
        "d_up:CTRL+C9", "d_down:CTRL+D1", "d_recall:CTRL+C7", "pause:19", "objectives:42", "help:35", "exit:ALT+2D" };

    // TN+'s second binds (its KEYBOARD page: the middle and side buttons, the wheel, PgUp / PgDn, Home / End, Ins /
    // Del can press a command's key as well: mouse_<command> = MID, M4, M5, WHEELUP, WHEELDOWN, PGUP...). TN+ only
    // acts on them when the game's own window is in front: behind Uplink's they did nothing (ticket #7). Uplink does
    // it instead, told here which input presses which key (TN_BINDS: NAME:[SHIFT+|CTRL+|ALT+]scancode, the command's
    // key being the player's own, or NAME:FREELOOK for the look / cursor swap).
    static string Binds()
    {
        string ini = KeysIni();
        if (!File.Exists(ini)) return "";
        Dictionary<string, string> chord = new Dictionary<string, string>();
        foreach (string dk in DEFAULT_KEYS) chord[dk.Split(':')[0]] = dk.Split(':')[1];
        foreach (string dk in CHORD_KEYS) chord[dk.Split(':')[0]] = dk.Split(':')[1];
        List<string[]> mouse = new List<string[]>();
        foreach (string l in File.ReadAllLines(ini))
        {
            Match k = Regex.Match(l, @"^\s*key_game_(\w+)\s*=\s*((?:(?:SHIFT|CTRL|ALT)\+)?[0-9A-Fa-f]{1,2})\s*$", RegexOptions.IgnoreCase);
            if (k.Success && chord.ContainsKey(k.Groups[1].Value)) chord[k.Groups[1].Value] = k.Groups[2].Value.ToUpperInvariant();
            Match m = Regex.Match(l, @"^\s*mouse_(\w+)\s*=\s*(\w+)\s*$");
            if (m.Success) mouse.Add(new[] { m.Groups[1].Value, m.Groups[2].Value.ToUpperInvariant() });
        }
        List<string> b = new List<string>();
        foreach (string[] m in mouse)
        {
            string c;
            if (m[0] == "freelook") b.Add(m[1] + ":FREELOOK");
            else if (chord.TryGetValue(m[0], out c))
            {
                int plus = c.LastIndexOf('+');                    // (TN+ writes the grey block's keys 0x80 + code: E0xx here)
                int sc = Convert.ToInt32(c.Substring(plus + 1), 16);
                b.Add(m[1] + ":" + c.Substring(0, plus + 1) + (sc >= 0x80 ? "E0" + (sc & 0x7F).ToString("X2") : sc.ToString("X2")));
            }
        }
        return string.Join(",", b.ToArray());
    }

    static string KeysIni()
    {
        string solo = Path.Combine(TnpDir, "TNPlus.ini"), coop = Path.Combine(TnpCoopDir, "TNPlus.ini");
        return File.Exists(solo) ? solo : coop;
    }

    static Dictionary<int, int> KeyMap()
    {
        Dictionary<int, int> m = new Dictionary<int, int>();
        string ini = KeysIni();
        if (!File.Exists(ini)) return m;
        Dictionary<string, int> def = new Dictionary<string, int>();
        foreach (string dk in DEFAULT_KEYS) def[dk.Split(':')[0]] = Convert.ToInt32(dk.Split(':')[1], 16);
        Dictionary<int, int> moved = new Dictionary<int, int>();          // new key -> the command's default key
        foreach (string l in File.ReadAllLines(ini))
        {
            Match mm = Regex.Match(l, @"^\s*key_game_(\w+)\s*=\s*([0-9A-Fa-f]{1,2})\s*$");   // plain keys only (no modifier)
            int d;
            if (mm.Success && def.TryGetValue(mm.Groups[1].Value, out d)) moved[Convert.ToInt32(mm.Groups[2].Value, 16)] = d;
        }
        foreach (KeyValuePair<int, int> kv in moved) m[kv.Key] = kv.Value;
        foreach (int d in moved.Values) if (!moved.ContainsKey(d) && d != 0x2A) m[d] = 0;   // the old key of a moved command: nothing
                                                                              // (Shift, the bound's: still Shift, as in TN+)
        return m;
    }

    // TN+'s freelook key (key_freelook, a PC scancode): in Uplink it gives the game's cursor and takes the mouse back.
    // Uplink is told which (TN_KEY_FREELOOK); the status line names it as this keyboard prints it. Where no TN+
    // settings say (a guest who only joins): F on a new installation, Y on one made before (keys_gen)
    static int FreelookScan()
    {
        string ini = KeysIni();
        if (File.Exists(ini))
            foreach (string l in File.ReadAllLines(ini))
            {
                Match m = Regex.Match(l, @"^\s*key_freelook\s*=\s*([0-9A-Fa-f]{1,2})\s*$");
                if (m.Success) return Convert.ToInt32(m.Groups[1].Value, 16);
            }
        return Cfg("keys_gen") == "2" ? 0x21 : 0x15;
    }

    static string ScanName(int scan)
    {
        bool grey = (scan & 0xFF00) == 0xE000;                // (E0xx: the arrows, Insert, Home... and the pad's Enter and /)
        uint vk = grey ? 0 : MapVirtualKey((uint)scan, 1);
        if (vk >= 0x70 && vk <= 0x87) return "F" + (vk - 0x6F);
        if (vk >= 0x30 && vk <= 0x5A) return ((char)vk).ToString();
        StringBuilder sb = new StringBuilder(32);
        return GetKeyNameText(((scan & 0xFF) << 16) | (grey ? 1 << 24 : 0), sb, 32) > 0 ? sb.ToString().ToUpperInvariant() : "key 0x" + scan.ToString("X2");
    }

    // ------------------------------------------------------------------ Uplink's own keys
    // The old school look on / off (\, see OldKey) and its pixel size (Shift with it) are keys of Uplink's window, not of
    // the game: TN+'s KEYBOARD page does not have them. Each can be put on another key, alone or
    // with Shift, Ctrl or Alt (TerraNovaUplink.ini: key_oldschool, key_sharp = [SHIFT+][CTRL+][ALT+]scancode, as TN+
    // writes its keys; E0xx: a key of the grey block). Uplink is told when it starts (TN_KEY_OLDSCHOOL, TN_KEY_SHARP).
    static bool KeyOk(string k) { return Regex.IsMatch(k ?? "", @"^((SHIFT|CTRL|ALT)\+)*[0-9A-F]{1,4}$"); }

    // Its key as it comes: \ (2B, the key above Enter, or next to it on an ISO keyboard), which neither the game, nor
    // TN+, nor Uplink's other keys use (F12 was the game's Mission info). An installation made before this version
    // keeps F12 (keys_gen 1: nobody's key changes with an update; the Controls page shows that clash)
    static string OldKey()
    {
        string k = Cfg("key_oldschool").ToUpperInvariant();
        return KeyOk(k) && k != "" ? k : Cfg("keys_gen") == "1" ? "58" : "2B";
    }

    static string SharpKey()
    {
        string k = Cfg("key_sharp").ToUpperInvariant();
        if (KeyOk(k)) return k;
        string o = OldKey();
        return o.Contains("SHIFT+") ? "" : "SHIFT+" + o;      // not set: Shift with the look's key (as Uplink does by itself)
    }

    // Two more keys of Uplink's window: a screenshot (Ctrl with the look's key) and the frame counter on / off
    // (Ctrl+Shift with it); none when the look's own key already has a modifier (key_shot, key_fps in the ini: another)
    static string ShotKey()
    {
        string k = Cfg("key_shot").ToUpperInvariant();
        if (KeyOk(k)) return k;
        return OldKey().Contains("+") ? "" : "CTRL+" + OldKey();
    }

    static string FpsKey()
    {
        string k = Cfg("key_fps").ToUpperInvariant();
        if (KeyOk(k)) return k;
        return OldKey().Contains("+") ? "" : "CTRL+SHIFT+" + OldKey();
    }

    // The order wheel's button (key_order in the ini): the middle mouse button unless another is chosen, a side button
    // (MID, M4, M5) or a key, written as the other keys
    static string OrderKey()
    {
        string k = Cfg("key_order").ToUpperInvariant();
        return k == "M4" || k == "M5" || (KeyOk(k) && k != "") ? k : "MID";
    }

    // The photo mode's key (key_photo in the ini): L unless another is chosen, written as the other keys. O (18) was
    // the first default, but O is the game's own Options key: a saved "18" is taken as L too
    // Record a clip on / off (key_record; Uplink's own, see viewer.gd _record_toggle): H unless another is chosen
    static string RecordKey()
    {
        string k = Cfg("key_record").ToUpperInvariant();
        return KeyOk(k) && k != "" ? k : "23";
    }

    static string PhotoKey()
    {
        string k = Cfg("key_photo").ToUpperInvariant();
        return KeyOk(k) && k != "" && k != "18" ? k : "26";
    }

    // "SHIFT+58" -> "Shift+F12", the key named as this keyboard prints it
    static string KeyName(string spec)
    {
        if (spec == "") return "no key";
        if (spec == "MID") return "Middle mouse button";
        if (spec == "M4" || spec == "M5") return "Mouse button " + spec.Substring(1);
        string[] p = spec.Split('+');
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < p.Length - 1; i++) sb.Append(p[i].Substring(0, 1) + p[i].Substring(1).ToLowerInvariant() + "+");
        return sb + ScanName(Convert.ToInt32(p[p.Length - 1], 16));
    }

    // the same, short, for a key's button: "Shift+F12", "Ctrl + F12", "Middle mouse"
    static string KeyShort(string spec, bool tight)
    {
        if (spec == "") return "None";
        if (spec == "MID") return "Middle mouse";
        if (spec == "M4" || spec == "M5") return "Mouse " + spec.Substring(1);
        string[] p = spec.Split('+');
        for (int i = 0; i < p.Length - 1; i++) p[i] = p[i].Substring(0, 1) + p[i].Substring(1).ToLowerInvariant();
        p[p.Length - 1] = ScanName(Convert.ToInt32(p[p.Length - 1], 16));
        return string.Join(tight ? "+" : " + ", p);
    }

    static void KeyLabels()
    {
        oldKeyBtn.Text = KeyShort(OldKey(), true);
        sharpKeyBtn.Text = KeyShort(SharpKey(), true);
        fpsBox.Em = FpsKey() != "" ? KeyShort(FpsKey(), true) : null;      // (the counter's own key in game, next to its switch)
        fpsBox.Invalidate();
        wheelKeyBtn.Text = KeyShort(OrderKey(), false);
        photoKeyBtn.Text = KeyShort(PhotoKey(), false);
        shotKeyBtn.Text = KeyShort(ShotKey(), false);
    }

    // the keys Uplink's window knows (viewer.gd, SCANCODES), less the modifiers and the three the question keeps
    static bool KeyKnown(int scan)
    {
        if ((scan & 0xFF00) == 0xE000)
            return Array.IndexOf(new[] { 0x1C, 0x35, 0x47, 0x48, 0x49, 0x4B, 0x4D, 0x4F, 0x50, 0x51, 0x52 }, scan & 0xFF) >= 0;
        return scan >= 0x02 && scan <= 0x58 && Array.IndexOf(new[] { 0x0E, 0x1D, 0x2A, 0x36, 0x38, 0x54, 0x55 }, scan) < 0;
    }

    // the game's command on that key, if any (the player's keys, else the game's own): Uplink would keep the key
    static string GameUses(int scan)
    {
        Dictionary<string, int> keys = new Dictionary<string, int>();
        foreach (string dk in DEFAULT_KEYS) keys[dk.Split(':')[0]] = Convert.ToInt32(dk.Split(':')[1], 16);
        string ini = KeysIni();
        if (File.Exists(ini))
            foreach (string l in File.ReadAllLines(ini))
            {
                Match m = Regex.Match(l, @"^\s*key_game_(\w+)\s*=\s*(\S+)\s*$");
                if (!m.Success || !keys.ContainsKey(m.Groups[1].Value)) continue;
                Match plain = Regex.Match(m.Groups[2].Value, "^[0-9A-Fa-f]{1,2}$");
                keys[m.Groups[1].Value] = plain.Success ? Convert.ToInt32(plain.Value, 16) : -1;    // (with a modifier: not this key alone)
            }
        foreach (KeyValuePair<string, int> kv in keys) if (kv.Value == scan) return kv.Key;
        // TN+'s second binds on keys (mouse_<command> = PGUP...): Uplink presses the command's key for them
        Dictionary<string, int> grey = new Dictionary<string, int> {
            { "PGUP", 0xE049 }, { "PGDN", 0xE051 }, { "HOME", 0xE047 }, { "END", 0xE04F }, { "INS", 0xE052 }, { "DEL", 0xE053 } };
        if (File.Exists(ini))
            foreach (string l in File.ReadAllLines(ini))
            {
                Match m = Regex.Match(l, @"^\s*mouse_(\w+)\s*=\s*(\w+)\s*$");
                int sc;
                if (m.Success && grey.TryGetValue(m.Groups[2].Value.ToUpperInvariant(), out sc) && sc == scan)
                    return m.Groups[1].Value + "'s second bind";
            }
        return null;
    }

    static void AskKey(bool sharp)
    {
        string what = sharp ? "the old school look's pixel size" : "the old school look, on / off";
        using (KeyAsk d = new KeyAsk(what, KeyName(sharp ? SharpKey() : OldKey())))
        {
            if (d.ShowDialog(form) != DialogResult.OK) return;
            string spec = d.Spec;
            string explicitSharp = KeyOk(Cfg("key_sharp").ToUpperInvariant()) ? Cfg("key_sharp").ToUpperInvariant() : "";
            if (spec != "" && spec == (sharp ? OldKey() : explicitSharp))
            { Status(KeyName(spec) + " is already the key of " + (sharp ? "the old school look" : "its pixel size") + ".", CAmber); return; }
            if (spec == FreelookScan().ToString("X2") || spec == "45")
            { Status(KeyName(spec) + " already swaps the look and the game's cursor.", CAmber); return; }
            Set(sharp ? "key_sharp" : "key_oldschool", spec);
            SaveCfg();
            KeyLabels();
            string game = spec != "" && spec.IndexOf('+') < 0 ? GameUses(Convert.ToInt32(spec, 16)) : null;
            Status("Old school look: " + KeyName(OldKey()) + ", its pixel size: " + KeyName(SharpKey()) + " (from the next time Uplink starts)." +
                (game != null ? " " + KeyName(spec) + " is one of the game's keys too (" + game + "): the game will not get it any more." : ""), game != null ? CAmber : CGreen);
        }
    }

    static void AskOrderKey()
    {
        using (KeyAsk d = new KeyAsk("the order wheel", KeyName(OrderKey()), true))
        {
            if (d.ShowDialog(form) != DialogResult.OK) return;
            string spec = d.Spec;                             // ("": the middle button it came with)
            if (spec != "" && (spec == OldKey() || spec == SharpKey() || spec == ShotKey() || spec == FpsKey() || spec == PhotoKey() || spec == RecordKey()))
            { Status(KeyName(spec) + " is already one of Uplink's keys.", CAmber); return; }
            if (spec == FreelookScan().ToString("X2") || spec == "45")
            { Status(KeyName(spec) + " already swaps the look and the game's cursor.", CAmber); return; }
            Set("key_order", spec);
            SaveCfg();
            KeyLabels();
            string game = spec != "" && spec.IndexOf('+') < 0 && spec[0] != 'M' ? GameUses(Convert.ToInt32(spec, 16)) : null;
            Status("Order wheel: " + KeyName(OrderKey()) + " (from the next time Uplink starts)." +
                (game != null ? " " + KeyName(spec) + " is one of the game's keys too (" + game + "): the game will not get it while the wheel is on." : ""),
                game != null ? CAmber : CGreen);
        }
    }

    static void AskPhotoKey()
    {
        using (KeyAsk d = new KeyAsk("photo mode", KeyName(PhotoKey())))
        {
            if (d.ShowDialog(form) != DialogResult.OK) return;
            string spec = d.Spec;                             // ("": L, the key it came with)
            string now = spec == "" ? "18" : spec;
            if (now == OldKey() || now == SharpKey() || now == ShotKey() || now == FpsKey() || now == OrderKey() || now == RecordKey())
            { Status(KeyName(now) + " is already one of Uplink's keys.", CAmber); return; }
            if (now == FreelookScan().ToString("X2") || now == "45")
            { Status(KeyName(now) + " already swaps the look and the game's cursor.", CAmber); return; }
            Set("key_photo", spec);
            SaveCfg();
            KeyLabels();
            string game = now.IndexOf('+') < 0 ? GameUses(Convert.ToInt32(now, 16)) : null;
            Status("Photo mode: " + KeyName(PhotoKey()) + " (from the next time Uplink starts)." +
                (game != null ? " " + KeyName(now) + " is one of the game's keys too (" + game + "): the game will not get it in a mission any more." : ""),
                game != null ? CAmber : CGreen);
        }
    }

    // The screenshot's key (key_shot in the ini): Ctrl with the look's key unless another is chosen
    static void AskShotKey()
    {
        using (KeyAsk d = new KeyAsk("a screenshot", KeyName(ShotKey())))
        {
            if (d.ShowDialog(form) != DialogResult.OK) return;
            string spec = d.Spec;                             // ("": Ctrl with the look's key, as it came)
            if (spec != "" && (spec == OldKey() || spec == SharpKey() || spec == FpsKey() || spec == PhotoKey() || spec == OrderKey() || spec == RecordKey()))
            { Status(KeyName(spec) + " is already one of Uplink's keys.", CAmber); return; }
            if (spec == FreelookScan().ToString("X2") || spec == "45")
            { Status(KeyName(spec) + " already swaps the look and the game's cursor.", CAmber); return; }
            Set("key_shot", spec);
            SaveCfg();
            KeyLabels();
            string game = spec != "" && spec.IndexOf('+') < 0 ? GameUses(Convert.ToInt32(spec, 16)) : null;
            Status("Screenshot: " + KeyName(ShotKey()) + " (from the next time Uplink starts)." +
                (game != null ? " " + KeyName(spec) + " is one of the game's keys too (" + game + "): the game will not get it any more." : ""),
                game != null ? CAmber : CGreen);
        }
    }

    // "Press a key": the next key pressed, with the Shift, Ctrl or Alt held (Esc: nothing changed, Del: as it came)
    class KeyAsk : Form
    {
        public string Spec;
        Label note;
        bool mouse;                                           // the middle and side mouse buttons can be given too
        public KeyAsk(string what, string now, bool mouse) : this(what, now)
        {
            this.mouse = mouse;
            ClientSize = new Size(500, 150);
            foreach (Control c in Controls)
            {
                c.Width = 468;
                if (c.Text.StartsWith("Now: ")) c.Text = "Now: " + now + ".  A key, or the middle or a side mouse button.";
                c.MouseDown += delegate(object s, MouseEventArgs e) { OnMouseDown(e); };
            }
        }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (!mouse) return;
            string b = e.Button == MouseButtons.Middle ? "MID" : e.Button == MouseButtons.XButton1 ? "M4" : e.Button == MouseButtons.XButton2 ? "M5" : null;
            if (b == null) return;
            Spec = b; DialogResult = DialogResult.OK;
        }
        // a key that takes no Shift, Ctrl or Alt (TN+'s): the line does not offer them
        public KeyAsk NoMods(string now)
        {
            foreach (Control c in Controls) if (c.Text.StartsWith("Now: ")) c.Text = "Now: " + now + ".";
            return this;
        }
        public KeyAsk(string what, string now)
        {
            Text = "Set a key"; ClientSize = new Size(420, 150); FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false; StartPosition = FormStartPosition.CenterParent; BackColor = CBack; ForeColor = CText;
            Font = form.Font; ShowInTaskbar = false; KeyPreview = true;
            Controls.Add(new Label { Text = "Press the key for " + what + ".", Location = new Point(16, 18), Size = new Size(388, 22),
                Font = Px(14f, 600), ForeColor = CAmber });
            Controls.Add(new Label { Text = "Now: " + now + ".  Alone, or with Shift, Ctrl or Alt held.", Location = new Point(16, 48), Size = new Size(388, 20) });
            Controls.Add(new Label { Text = "Esc: change nothing.    Del: the key it came with.", Location = new Point(16, 72), Size = new Size(388, 20), ForeColor = CDim });
            note = new Label { Location = new Point(16, 108), Size = new Size(388, 20), ForeColor = CRed };
            Controls.Add(note);
        }
        protected override void OnLoad(EventArgs e) { Dpi(this); base.OnLoad(e); }
        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (msg.Msg != 0x100 && msg.Msg != 0x104) return base.ProcessCmdKey(ref msg, keyData);      // WM_KEYDOWN, WM_SYSKEYDOWN
            Keys k = keyData & Keys.KeyCode;
            if (k == Keys.ShiftKey || k == Keys.ControlKey || k == Keys.Menu || k == Keys.LWin || k == Keys.RWin) return true;
            if (keyData == Keys.Escape) { DialogResult = DialogResult.Cancel; return true; }
            if (keyData == Keys.Delete || keyData == Keys.Back) { Spec = ""; DialogResult = DialogResult.OK; return true; }
            long lp = msg.LParam.ToInt64();
            int scan = (int)((lp >> 16) & 0xFF) | (((lp >> 24) & 1) != 0 ? 0xE000 : 0);
            if (!KeyKnown(scan)) { note.Text = "Uplink can't use that key: pick another one."; return true; }
            Spec = ((keyData & Keys.Shift) != 0 ? "SHIFT+" : "") + ((keyData & Keys.Control) != 0 ? "CTRL+" : "") +
                ((keyData & Keys.Alt) != 0 ? "ALT+" : "") + scan.ToString("X2");
            DialogResult = DialogResult.OK;
            return true;
        }
    }

    // ------------------------------------------------------------------ install, update, repair
    // PLAY: Uplink, Godot, TN+, Python. HOST: the same with TN+'s co-op build. JOIN and MAP VIEWER: Uplink and Godot
    static void Install(Mode mode)
    {
        int upd = UpdInstall(mode);                        // release.json (RELEASE CHANNELS, at the end): 1 = Uplink, TN+, the launcher done there
        UpdOfferDone();                                    // (installed by this pass: no Update now button any more)
        Dictionary<string, string> heads = upd == 0 ? Heads() : new Dictionary<string, string>();
        string up = Get(heads, Head(UPLINK_REPO, UPLINK_BRANCH));
        if (upd == 0 && (!File.Exists(Path.Combine(UplinkDir, "project.godot")) || (up != null && up != Cfg("uplink_sha"))))
        {
            Missing("Uplink");
            Status("Downloading Uplink...", CAmber);
            Repo(UPLINK_REPO, UPLINK_BRANCH, UplinkDir);
            if (up != null) Set("uplink_sha", up);
            SaveCfg();
        }
        if (upd == 0) SelfUpdate();
        if (!File.Exists(GodotExe))
        {
            Missing("Godot " + GODOT_VER);
            Status("Downloading Godot " + GODOT_VER + " (about 90 MB, once)...", CAmber);
            string z = Download(GODOT_URL, "godot.zip");
            UpdVerifyDep("godot", z);
            Unzip(z, Path.GetDirectoryName(GodotExe));
            File.Delete(z);
        }
        if (mode == Mode.Play || mode == Mode.Host)
        {
            bool coop = mode == Mode.Host;
            string tp = Get(heads, Head(TNPLUS_REPO, coop ? TNPLUS_COOP_BRANCH : TNPLUS_BRANCH)), key = coop ? "tnplus_coop_sha" : "tnplus_sha";
            if (upd == 0 && (!File.Exists(coop ? TnpCoopExe : TnpExe) || (tp != null && tp != Cfg(key))))
            {
                Missing(coop ? "Terra Nova Plus (co-op), components\\tnplus_coop," : "Terra Nova Plus");
                Status("Downloading and building Terra Nova Plus" + (coop ? " (co-op)" : "") + "...", CAmber);
                BuildTnp(coop);
                if (tp != null) Set(key, tp);
                SaveCfg();
            }
            if (!File.Exists(PythonExe) || !File.Exists(Path.Combine(Comp, "python", "Lib", "site-packages", "psutil", "__init__.py")))
            {
                Missing("Python");
                Status("Downloading Python for the live mode (about 30 MB, once)...", CAmber);
                InstallPython();
            }
            PythonPaths();
        }
        Ui(RefreshUi);
        Progress(0);
    }

    static string Head(string repo, string branch) { return repo + "@" + branch; }

    static Dictionary<string, string> Heads()
    {   // the last commits of Uplink (stable), TN+ (stable) and its co-op build (coop-stable): both co-op PCs must run the same
        Dictionary<string, string> d = new Dictionary<string, string>();
        if (NoUpdate) return d;
        foreach (string[] rb in new[] { new[] { UPLINK_REPO, UPLINK_BRANCH }, new[] { TNPLUS_REPO, TNPLUS_BRANCH }, new[] { TNPLUS_REPO, TNPLUS_COOP_BRANCH } })
            try
            {
                string j = Text("https://api.github.com/repos/" + rb[0] + "/commits/" + rb[1]);
                Match m = Regex.Match(j, "\"sha\"\\s*:\\s*\"([0-9a-f]{40})\"");
                if (m.Success) d[Head(rb[0], rb[1])] = m.Groups[1].Value;
            }
            catch (Exception e) { Log("GitHub not reachable (" + e.Message + "): keeping the installed files"); break; }
        return d;
    }

    static string Get(Dictionary<string, string> d, string k) { string v; return d.TryGetValue(k, out v) ? v : null; }

    static void CheckUpdates()
    {
        if (UpdCheck()) return;                            // (release.json: RELEASE CHANNELS)
        Dictionary<string, string> h = Heads();
        string up = Get(h, Head(UPLINK_REPO, UPLINK_BRANCH));
        Ui(delegate {
            if (NoUpdate) { verLabel.Text = "Updates are off here (no_update.txt)"; verLabel.On = CLedOff; }
            else if (up == null) { verLabel.Text = "Couldn't check for updates (offline?)"; verLabel.On = CLedOff; }
            else if (Cfg("uplink_sha") == "") { verLabel.Text = "Uplink " + up.Substring(0, 7) + " will be installed"; verLabel.On = CAmber; }
            else if (up == Cfg("uplink_sha")) { verLabel.Text = "Uplink " + VerFull(VERSION) + ", up to date"; verLabel.On = CGreen; }
            else { verLabel.Text = "Update available at the next start"; verLabel.On = CAmber; }
            verLabel.Invalidate();
        });
    }

    // a newer launcher in Uplink's files (launcher\TerraNovaUplink.cs, its VERSION): built next to this one, swapped in
    // by a small batch file once this one has closed, then started again. Looked at on every install pass (a player who
    // said no is asked again the next time the launcher is opened), once per run
    static bool selfAsked;
    static void SelfUpdate()
    {
        string src = Path.Combine(UplinkDir, "launcher", "TerraNovaUplink.cs");
        if (selfAsked || !File.Exists(src) || form == null || NoUpdate) return;
        Match m = Regex.Match(File.ReadAllText(src), "const string VERSION = \"([0-9.]+)\"");
        Version now, theirs;
        if (!m.Success || !Version.TryParse(VERSION, out now) || !Version.TryParse(m.Groups[1].Value, out theirs) || theirs <= now) return;
        selfAsked = true;
        Status("Building the new launcher " + theirs + "...", CAmber);
        string dir = Path.GetDirectoryName(src), outExe = Path.Combine(Root, "Terra Nova Uplink.new.exe"), res = "";
        foreach (string h in HEROES) if (File.Exists(Path.Combine(dir, h))) res += "/resource:" + h + " ";   // (the pages' pictures)
        Process p = Run(Csc(), "/nologo /optimize /target:winexe /win32manifest:app.manifest /win32icon:icon.ico /r:System.Windows.Forms.dll " +
            "/r:System.Drawing.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Management.dll " + res +
            "/out:\"" + outExe + "\" TerraNovaUplink.cs", dir, null, true);
        p.WaitForExit();
        if (p.ExitCode != 0 || !File.Exists(outExe)) { Log("new launcher didn't build"); return; }
        if (!Ask("A new Terra Nova Uplink launcher (" + theirs + ") is ready. Restart now?")) return;
        string me = Application.ExecutablePath, bat = Path.Combine(Root, "update.bat");
        File.WriteAllText(bat, "@echo off\r\nping -n 3 127.0.0.1 >nul\r\nmove /y \"" + outExe + "\" \"" + me + "\" >nul\r\nstart \"\" \"" + me + "\"\r\n");
        Process.Start(new ProcessStartInfo("cmd.exe", "/c \"" + bat + "\"") { CreateNoWindow = true, UseShellExecute = false });
        Environment.Exit(0);
    }

    static void Repair()
    {
        if (busy) return;
        if (NoUpdate) { Status("Updates are off in this folder (no_update.txt): nothing to repair from.", CRed); return; }
        if (!Ask("Download and install everything again? (your settings and keys are kept)")) return;
        Background(delegate {
            // (everything is removed before it comes again: offline, nothing would be left to play. 404: no
            // release.json yet, the branches' heads as before)
            if (!RelLoad() && relCode != 404)
            { Status("Repair needs the internet: GitHub can't be reached. Nothing was removed.", CRed); return; }   // (why: the log)
            StopAll();
            stopping = false;
            foreach (string d in new[] { "uplink", "godot", "python", "tnplus_src", "tnplus_coop_src", "tmp" })
                try { if (Directory.Exists(Path.Combine(Comp, d))) Directory.Delete(Path.Combine(Comp, d), true); } catch (Exception e) { Log(e.Message); }
            try { File.Delete(TnpExe); } catch { }
            try { File.Delete(TnpCoopExe); } catch { }
            try { foreach (string f in Directory.GetFiles(Comp, "*.part*")) File.Delete(f); } catch (Exception e) { Log(e.Message); }   // (no download goes on from a kept part: all again)
            stepHave = new bool[4];                           // (the panel ticks nothing that is about to come again)
            Set("uplink_sha", ""); Set("tnplus_sha", ""); Set("tnplus_coop_sha", ""); SaveCfg();
            Install(Mode.Play);
            Status("Repaired: everything is installed again.", CGreen);
        });
    }

    // the player's own saves in components: his co-op games' (HOST's game keeps them there), the copies and those that
    // Saves put away (any file there: he may have given one a name of his own). Uninstall leaves them, and an Uplink
    // installed in this folder again finds them
    static string[] HisSaves()
    {
        string kept = Path.Combine(Comp, "save backups");
        return Array.FindAll(new[] { Path.Combine(TnpCoopDir, "coop_overlay"), kept }, delegate(string d)
        {
            try { return Directory.Exists(d) && Directory.GetFiles(d, d == kept ? "*" : "SAVE*.RES", SearchOption.AllDirectories).Length > 0; }
            catch { return true; }                            // (it can't be looked into: it stays)
        });
    }

    static void Uninstall()
    {
        if (busy) return;
        if (!Ask("Remove everything Terra Nova Uplink installed in this folder (about 300 MB)? The missions made in the mission editor are removed too. " +
                 (HisSaves().Length > 0 ? "Your co-op saves and the copies of your saves stay, in the components folder. " : "") +
                 (legacyEdits ? "Your game is not touched: what an earlier beta's editor changed in it stays (to put its files back first, see the Maps page)."
                              : "Your game is not touched."))) return;
        StopAll();
        UpdPrepStop();                                        // (an update that was coming in the background)
        string[] his = HisSaves();                            // (a co-op game open until now may have saved since)
        try { if (Directory.Exists(Comp)) DeleteTree(Comp, his); }
        catch (Exception e)                                   // (a file held: said, never "Done" with half of it still there)
        {
            Log(e.Message);
            // (half of it is gone: if he plays after all, PLAY installs everything again instead of starting what is left)
            foreach (string f in new[] { Path.Combine(UplinkDir, "project.godot"), PythonExe, TnpExe, TnpCoopExe }) try { UDelFile(f); } catch { }
            Set("uplink_sha", ""); Set("tnplus_sha", ""); Set("tnplus_coop_sha", ""); SaveCfg();
            MessageBox.Show(form, "Not everything could be removed: a file is still in use (an antivirus scan can hold one). Wait a moment, then click Uninstall again.", TITLE);
            return;
        }
        try { File.Delete(Ini); } catch { }
        MessageBox.Show(form, "Done. " + (his.Length > 0 ? "Your co-op saves and the copies of your saves are still in the components folder. " : "") +
                              "You can now delete " + Path.GetFileName(Application.ExecutablePath) + ".", TITLE);
        Environment.Exit(0);
    }

    static string Csc()
    {
        string c = Path.Combine(Environment.GetEnvironmentVariable("WINDIR"), @"Microsoft.NET\Framework64\v4.0.30319\csc.exe");
        return File.Exists(c) ? c : Path.Combine(Environment.GetEnvironmentVariable("WINDIR"), @"Microsoft.NET\Framework\v4.0.30319\csc.exe");
    }

    static void Repo(string repo, string branch, string dest)
    {
        string z = Download("https://github.com/" + repo + "/archive/refs/heads/" + branch + ".zip", "repo.zip");
        string tmp = Path.Combine(Comp, "tmp");
        if (Directory.Exists(tmp)) Directory.Delete(tmp, true);
        Unzip(z, tmp);
        File.Delete(z);
        string top = Directory.GetDirectories(tmp)[0];
        if (Directory.Exists(dest)) Directory.Delete(dest, true);
        Directory.Move(top, dest);
        Directory.Delete(tmp, true);
    }

    // TN+ from its sources (main for PLAY, coop for HOST), built with build.bat's compiler line
    static void BuildTnp(bool coop)
    {
        string src = Path.Combine(Comp, coop ? "tnplus_coop_src" : "tnplus_src");
        Repo(TNPLUS_REPO, coop ? TNPLUS_COOP_BRANCH : TNPLUS_BRANCH, src);
        string cmd = File.ReadAllText(Path.Combine(src, "src", "build.bat"));
        Match m = Regex.Match(cmd, "(?m)^\"%CSC%\"([^\\r\\n]+)");   // build.bat's compiler line, without its pause
        if (!m.Success) throw new Exception("TN+ build.bat not understood");
        if (busy && phase != Phase.GameUp) { stepNow = 2; SetPhase(Phase.Building); }
        Process p = Run(Csc(), m.Groups[1].Value.Trim(), Path.Combine(src, "src"), null, true);
        p.WaitForExit();
        string built = Path.Combine(src, "src", "TNPlus.exe");
        if (p.ExitCode != 0 || !File.Exists(built)) throw new Exception("Terra Nova Plus didn't build (see the log)");
        string dir = coop ? TnpCoopDir : TnpDir;
        Directory.CreateDirectory(dir);
        File.Copy(built, Path.Combine(dir, "TNPlus.exe"), true);       // its TNPlus.ini stays next to it
    }

    static void InstallPython()
    {
        string dir = Path.Combine(Comp, "python");
        if (Directory.Exists(dir)) Directory.Delete(dir, true);
        string z = Download(PY_URL, "python.zip");
        UpdVerifyDep("python", z);
        Unzip(z, dir);
        File.Delete(z);
        string site = Path.Combine(dir, "Lib", "site-packages");
        Directory.CreateDirectory(site);
        PythonPaths();
        foreach (string[] w in WHEELS)
        {
            string j = Text("https://pypi.org/pypi/" + w[0] + "/" + w[1] + "/json");
            Match m = Regex.Match(j, "\"url\"\\s*:\\s*\"(https://[^\"]+" + Regex.Escape(w[2]) + ")\"");
            if (!m.Success) throw new Exception(w[0] + " " + w[1] + ": no wheel for this Python");
            string wf = Download(m.Groups[1].Value, w[0] + ".whl");
            UpdVerifyDep(w[0], wf);
            Unzip(wf, site);                   // a wheel is a zip of the package
            File.Delete(wf);
        }
        Process t = Run(PythonExe, "-c \"import numpy, psutil; print('python ok', numpy.__version__, psutil.__version__)\"", dir, null, true);
        t.WaitForExit();
        if (t.ExitCode != 0) throw new Exception("the embedded Python doesn't import numpy / psutil");
    }

    // the embedded Python only searches what its ._pth file lists (not even the script's folder): site-packages for
    // numpy / psutil, and Uplink's live folder for the bridge's own modules (tnre...)
    static void PythonPaths()
    {
        string dir = Path.Combine(Comp, "python");
        if (!Directory.Exists(dir)) return;
        foreach (string pth in Directory.GetFiles(dir, "python*._pth"))
        {
            string t = File.ReadAllText(pth).Replace("#import site", "import site");
            foreach (string need in new[] { @"Lib\site-packages", @"..\uplink\live" })
                if (!Regex.IsMatch(t, "(?m)^" + Regex.Escape(need) + @"\s*$")) t = t.TrimEnd() + "\r\n" + need + "\r\n";
            File.WriteAllText(pth, t);
        }
    }

    static string Text(string url)
    {
        using (WebClient c = new WebClient())
        {
            c.Headers[HttpRequestHeader.UserAgent] = TITLE + "/" + VERSION;
            c.Encoding = Encoding.UTF8;
            return c.DownloadString(Net(url));
        }
    }

    // a download into components\, written as name.part and renamed once whole. Cut (connection dropped, server
    // error): tried again up to 3 times, from where it stopped when the server allows it (its ETag, HTTP 206); a STOP
    // keeps the .part, so the next start goes on from there. The checks after it (sha-256, unzip) are the callers'
    static string Download(string url, string name)
    {
        string dest = Path.Combine(Comp, name), part = dest + ".part", tagFile = part + ".etag";
        Log("download " + url);
        fetchState = 1;
        Interlocked.Exchange(ref dlGot, 0); Interlocked.Exchange(ref dlTotal, -1);
        dlActive = true;
        if (busy && (phase == Phase.Preparing || phase == Phase.Building)) SetPhase(Phase.Downloading);
        try
        {
            for (int attempt = 1; ; attempt++)
            {
                try { DownloadOnce(url, part, tagFile); break; }
                catch (Exception e)
                {
                    if (stopping || attempt >= 4 || !Transient(e)) throw;
                    int wait = attempt == 1 ? 2 : attempt == 2 ? 5 : 10;
                    Log("download cut (" + e.Message + "): trying again in " + wait + " s (" + attempt + " of 3)");
                    Status("Connection dropped: trying again (" + attempt + " of 3)...", CAmber);
                    for (int t = 0; t < wait * 10; t++) { if (stopping) throw new Exception("stopped"); Thread.Sleep(100); }
                }
            }
            if (File.Exists(dest)) File.Delete(dest);
            File.Move(part, dest);
            try { File.Delete(tagFile); } catch { }
            fetchState = 2;
            return dest;
        }
        finally { dlActive = false; }
    }

    static void DownloadOnce(string url, string part, string tagFile)
    {
        long have = File.Exists(part) ? new FileInfo(part).Length : 0;
        string etag = have > 0 && File.Exists(tagFile) ? File.ReadAllText(tagFile).Trim() : "";
        if (have > 0 && etag == "") { File.Delete(part); have = 0; }   // (nothing to tell the server which file it was: from the start)
        HttpWebRequest rq = (HttpWebRequest)WebRequest.Create(Net(url));
        rq.UserAgent = TITLE + "/" + VERSION;
        rq.Timeout = 30000; rq.ReadWriteTimeout = 60000;
        if (have > 0) { rq.AddRange(have); rq.Headers["If-Range"] = etag; }
        try
        {
            using (HttpWebResponse rs = (HttpWebResponse)rq.GetResponse())
            using (Stream s = rs.GetResponseStream())
            {
                bool resumed = have > 0 && rs.StatusCode == HttpStatusCode.PartialContent && ContentRangeStart(rs) == have;
                if (!resumed && rs.StatusCode == HttpStatusCode.PartialContent)
                {   // (a part of the file, but not the one asked: never taken for the whole file; from the start next try)
                    try { File.Delete(part); } catch { }
                    try { File.Delete(tagFile); } catch { }
                    throw new IOException("the download was cut (the server sent another part of the file)");
                }
                if (!resumed) have = 0;                   // (the server sent the whole file: start over)
                else Log("download goes on from " + have + " bytes");
                string tag = rs.Headers["ETag"];
                if (string.IsNullOrEmpty(tag) || tag.StartsWith("W/")) { try { File.Delete(tagFile); } catch { } }
                else File.WriteAllText(tagFile, tag);
                long total = rs.ContentLength >= 0 ? have + rs.ContentLength : -1, got = have;
                Interlocked.Exchange(ref dlTotal, total);
                Interlocked.Exchange(ref dlGot, got);
                panelNote = null;                             // (bytes come again: no more "Connection dropped")
                using (FileStream f = new FileStream(part, resumed ? FileMode.Append : FileMode.Create, FileAccess.Write, FileShare.Read))
                {
                    byte[] buf = new byte[1 << 16];
                    int n, last = -1;
                    while ((n = s.Read(buf, 0, buf.Length)) > 0)
                    {
                        if (stopping) throw new Exception("stopped");
                        f.Write(buf, 0, n);
                        got += n;
                        Interlocked.Exchange(ref dlGot, got);
                        int pct = total > 0 ? (int)(got * 100 / total) : Math.Max(1, (int)(got / 1000000 % 100));
                        if (pct != last) { last = pct; Progress(pct); }
                    }
                }
                if (total > 0 && got != total) throw new IOException("the download was cut (" + got + " of " + total + " bytes)");
            }
        }
        catch (WebException e)
        {
            HttpWebResponse r = e.Response as HttpWebResponse;
            if (r != null && (int)r.StatusCode == 416)
            {   // (what is kept is not a start of this file: from the start next time)
                try { File.Delete(part); } catch { }
                try { File.Delete(tagFile); } catch { }
            }
            throw;
        }
    }

    // "bytes 1000-1999/5000" -> 1000 (-1: not said)
    static long ContentRangeStart(HttpWebResponse rs)
    {
        Match m = Regex.Match(rs.Headers["Content-Range"] ?? "", @"^\s*bytes\s+(\d+)-");
        long v;
        return m.Success && long.TryParse(m.Groups[1].Value, out v) ? v : -1;
    }

    // worth trying again: the connection dropped or timed out, a server error. Not: no internet at all (no name
    // found: the card at once), refused (403, 404, 429), TLS, a full disk or a file in use
    static bool Transient(Exception e)
    {
        WebException w = e as WebException;
        if (w != null)
        {
            switch (w.Status)
            {
                case WebExceptionStatus.ConnectFailure: case WebExceptionStatus.ReceiveFailure: case WebExceptionStatus.SendFailure:
                case WebExceptionStatus.Timeout: case WebExceptionStatus.ConnectionClosed: case WebExceptionStatus.KeepAliveFailure:
                case WebExceptionStatus.PipelineFailure:
                    return true;
                case WebExceptionStatus.ProtocolError:
                    HttpWebResponse r = w.Response as HttpWebResponse;
                    int code = r != null ? (int)r.StatusCode : 0;
                    return code >= 500 || code == 416;
            }
            return false;
        }
        int h = e.HResult & 0xFFFF;
        return e.GetType() == typeof(IOException) && !DiskFull(e) && h != 0x20 && h != 0x21;
    }

    static void Unzip(string zip, string dest)
    {
        Directory.CreateDirectory(dest);
        using (ZipArchive a = ZipFile.OpenRead(zip))
            foreach (ZipArchiveEntry e in a.Entries)
            {
                string to = Path.GetFullPath(Path.Combine(dest, e.FullName));
                if (!to.StartsWith(Path.GetFullPath(dest), StringComparison.OrdinalIgnoreCase)) continue;   // no way out of dest
                if (e.FullName.EndsWith("/")) { Directory.CreateDirectory(to); continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(to));
                e.ExtractToFile(to, true);
            }
    }
}

// ====================================================================================================================
// A COPY FROM THE PLAYER'S OWN CD ("Set up a CD copy": the nodosbox / noexe cards, and Change). Uplink runs the game
// the way the Steam edition lays it out (TNOVA, _ISO\TNF108.ISO, _DOSBOX with DOSBox Staging and its two conf files:
// TN+'s IsInstall). A CD install has none of that. This makes a PREPARED COPY in a new folder from the player's own
// files: his TNOVA, the 1.09 exe from the official patch he downloaded (1.08 installs), an ISO made from his CD (a
// drive, or an image file of 2048 or 2352-byte sectors, read by content), the CD's MOVIE folder, and his own DOSBox
// Staging with conf files written here. Nothing is shipped or downloaded; his folder, CD and DOSBox are only read.
// The pure parts are checked by live/test_launcher_cd.py
// ====================================================================================================================
static partial class Uplink
{
    const string CD_PATCH_PAGE = "https://www.patches-scrolls.de/patch/4169/7/";
    const string CD_DOSBOX_PAGE = "https://www.dosbox-staging.org/download/windows/";
    const string SHA_EN109 = "b762c54509f1716282c4d357a72013b8d84ba25f17b0483b733678ff81e63dd1";   // English 1.09 (the official patch, Steam, GOG)
    const string SHA_EN108 = "edcd680b2d3464c3a3971595b044fbd6f33f6bd714b20a04cc70e1f6a233278a";   // English CD 1.08
    const string SHA_FR109 = "5d93d29df03b9365ee7264690c3557945f92f4414057b91f6e3bda9066513c48";   // French CD (1.09)
    const string SHA_PATCH = "5dbc73e3e038554d75ffdf41d1cd924368aeca671f03fe6f1447d551f59981a7";   // tnv109.zip, the official 1.09 patch
    const string SHA_CD_EN = "c26bc5a566d0ee734e944402a35f2f3c4574f7c731b35bc40234a3a0813d3bf7";   // the English CD as a 2048-byte ISO
    const string CD_COPY_NOTE = "UPLINK_CD_COPY.txt";

    // ---- the game's exe, by the launcher's own rule (TnpKnows: the hashes named in the TNPlus.exe about to run, so every
    // exe that TN+ takes counts): "known" (the copy uses it as it is), "en108" (the English CD's 1.08: the copy gets the
    // official 1.09 exe), "other" (not one Uplink can use). tnp null (no TN+ to read): the two 1.09 exes
    static string CdExeKind(byte[] exe, byte[] tnp)
    {
        string h = ShaOf(exe);
        if (tnp != null ? TnpKnows(tnp, exe) : h == SHA_EN109 || h == SHA_FR109) return "known";
        return h == SHA_EN108 ? "en108" : "other";
    }

    static string CdExeName(byte[] exe)
    {
        return exe.Length == EN_EXE ? "English 1.09" : exe.Length == FR_EXE ? "French 1.09" : "This version";
    }

    // TN.CFG's install_level: 0 Minimal, 1 Normal (the installer's default), 2 Large (Steam, GOG). -1: not said
    static int CdLevel(string cfg)
    {
        Match m = Regex.Match(cfg, @"(?im)^[ \t]*install_level[ \t]+(\d+)");
        return m.Success ? int.Parse(m.Groups[1].Value) : -1;
    }

    // the copy's TN.CFG once every file of a Large install is in it: install_level 2 (never a lower one)
    static string CdLevel2(string cfg)
    {
        if (Regex.IsMatch(cfg, @"(?im)^[ \t]*install_level[ \t]+\d+")) return Regex.Replace(cfg, @"(?im)^([ \t]*install_level[ \t]+)\d+", "${1}2");
        return cfg + (cfg.Length == 0 || cfg.EndsWith("\n") ? "" : "\r\n") + "install_level 2\r\n";
    }

    // the copy's TN.CFG, byte for byte but the lines changed (CdFixCfg, CdLevel2): read and written as Latin-1, where
    // each byte is one character, so no other byte can change whatever the file holds
    static byte[] CdCfgBytes(byte[] b)
    {
        Encoding l1 = Encoding.GetEncoding(28591);
        return l1.GetBytes(CdLevel2(CdFixCfg(l1.GetString(b))));
    }

    // a Steam or GOG copy, never taken as a "CD install": "gog108" (GOG Galaxy's default 1.08 build: its Beta branch is
    // what Uplink needs), "store" (Steam's folder, GOG's files, or the DOSBox folder an edition brings), null (neither)
    static string CdStore(string d)
    {
        if (string.IsNullOrEmpty(d)) return null;
        try
        {
            if (!Directory.Exists(d)) return null;
            if (IsOldGog(d) || (File.Exists(Path.Combine(d, "dosboxTerraNova.conf")) && !CanStart(d))) return "gog108";
            if (IsSteam(d) || Directory.Exists(Path.Combine(d, "_DOSBOX")) || File.Exists(Path.Combine(d, "dosboxTerraNova.conf"))
                || Directory.GetFiles(d, "goggame-*.info").Length > 0) return "store";
        }
        catch { }
        return null;
    }

    // the copy's _TN.BAT: the game runs the copy's own exe (a Minimal or Normal install runs the CD's: D:\__ff.exe)
    const string CD_TN_BAT = "@echo off\r\nc:\\tnova\\__ff.exe %1 %2 %3 %4 %5 %6\r\n";

    // the CD's own copy list (INSTALL.SCR, the same on the English and French CDs): each file the installer copies, with
    // the lowest install level that copies it. Back: { path on the CD ("DATA/RESBASE.RES"), path in TNOVA, level }.
    // Everything a Large install has on disk is there, whatever level the player chose
    static List<string[]> CdScr(string text)
    {
        List<string[]> l = new List<string[]>();
        foreach (Match m in Regex.Matches(text, "(?m)^[ \\t]*\"([^\"]*)\"[ \\t]*,[ \\t]*\"([^\"]*)\"[ \\t]*,[ \\t]*\"([^\"]*)\"[ \\t]*,[ \\t]*\"([^\"]*)\"[ \\t]*,[ \\t]*(\\d+)[ \\t]*,[ \\t]*(\\d+)"))
        {
            string src = m.Groups[1].Value.Trim().Trim('\\'), name = m.Groups[2].Value.Trim(), dest = m.Groups[3].Value.Trim().Trim('\\'), ren = m.Groups[4].Value.Trim();
            if (m.Groups[5].Value != "0" || name == "" || name.IndexOfAny(new[] { '\\', '/', ':' }) >= 0 || ren.IndexOfAny(new[] { '\\', '/', ':' }) >= 0 || dest.Contains("..") || dest.IndexOfAny(new[] { '/', ':' }) >= 0) continue;
            l.Add(new[] { ((src == "" ? "" : src + "/") + name).Replace('\\', '/').ToUpperInvariant(),
                ((dest == "" ? "" : dest + "\\") + (ren != "" ? ren : name)).ToUpperInvariant(), m.Groups[6].Value });
        }
        return l;
    }

    // the install and the CD in the same language (and data): the files both have, byte for byte. Null: they match
    static string CdMixWhy(byte[] mine, byte[] cd)
    {
        if (mine == null || cd == null || (mine.Length == cd.Length && ShaOf(mine) == ShaOf(cd))) return null;
        Func<byte[], string> lang = b => b.Length == 8312 ? "English" : b.Length == 8336 ? "French" : null;   // (DATA\RESMISS.RES)
        string a = lang(mine), b2 = lang(cd);
        return a != null && b2 != null && a != b2 ? a + " game, " + b2 + " CD: use the CD it came from" : "This CD doesn't match your game's files";
    }

    // the 1.09 exe from what the player picked: the official patch's zip (tnv109.zip) or its __FF.EXE, known by the
    // exe's SHA-256 (the zip's own is only logged). Null: not it, why says so
    static byte[] CdPatchExe(string file, out string why)
    {
        why = null;
        try
        {
            if (new FileInfo(file).Length > 32 * 1024 * 1024) { why = "That file isn't the official 1.09 patch"; return null; }
            byte[] b = File.ReadAllBytes(file);
            if (b.Length > 4 && b[0] == 'P' && b[1] == 'K')
            {
                using (ZipArchive z = new ZipArchive(new MemoryStream(b), ZipArchiveMode.Read))
                    foreach (ZipArchiveEntry e in z.Entries)
                        if (e.Name.Equals("__FF.EXE", StringComparison.OrdinalIgnoreCase) && e.Length == EN_EXE)
                            using (Stream s = e.Open())
                            using (MemoryStream m = new MemoryStream())
                            {
                                s.CopyTo(m);
                                byte[] x = m.ToArray();
                                if (ShaOf(x) != SHA_EN109) continue;
                                Log("CD copy: the patch " + file + (ShaOf(b) == SHA_PATCH ? " is the official tnv109.zip" : " holds the official 1.09 exe (another zip)"));
                                return x;
                            }
                why = "That zip has no 1.09 exe: it isn't the official patch";
                return null;
            }
            if (b.Length == EN_EXE && ShaOf(b) == SHA_EN109) return b;
            why = "That file isn't the official 1.09 patch";
        }
        catch (Exception e) { why = "That file can't be read (" + e.Message.TrimEnd('.') + ")"; }
        return null;
    }

    // ---- a CD: its 2048-byte data sectors, from an image file (2048, or 2352 with the data at Off) or a drive
    class CdSrc : IDisposable
    {
        public Stream S;
        public int Raw = 2048, Off;
        public long Sectors;                                  // in the file (an image), or the volume's (a drive)
        byte[] one = new byte[2352];
        public void Read(long lba, byte[] buf, int at)
        {
            if (Raw == 2048) { S.Position = lba * 2048; CdFill(S, buf, at, 2048); return; }
            S.Position = lba * Raw;
            CdFill(S, one, 0, Raw);
            Array.Copy(one, Off, buf, at, 2048);
        }
        public void Dispose() { if (S != null) S.Dispose(); S = null; }
    }

    static void CdFill(Stream s, byte[] b, int at, int n)
    {
        while (n > 0) { int r = s.Read(b, at, n); if (r <= 0) throw new EndOfStreamException("the CD ends early"); at += r; n -= r; }
    }

    // the sector layout of an image, by its content (never its name): 2048 (an ISO 9660 image), 2352 with the data at
    // 16 (raw MODE1) or 24 (raw MODE2 form 1). 0: none of these (compressed, proprietary, audio...)
    static int CdLayout(Stream s, out int off)
    {
        off = 0;
        byte[] b = new byte[40];
        if (s.Length >= 17L * 2048)
        {
            s.Position = 16L * 2048; CdFill(s, b, 0, 6);
            if (b[0] == 1 && Encoding.ASCII.GetString(b, 1, 5) == "CD001") return 2048;
        }
        if (s.Length >= 17L * 2352)
        {
            s.Position = 16L * 2352; CdFill(s, b, 0, 40);
            bool sync = b[0] == 0 && b[11] == 0;
            for (int i = 1; i < 11; i++) sync &= b[i] == 0xFF;
            int o = !sync ? 0 : b[15] == 1 ? 16 : b[15] == 2 ? 24 : 0;
            if (o > 0 && b[o] == 1 && Encoding.ASCII.GetString(b, o + 1, 5) == "CD001") { off = o; return 2352; }
        }
        return 0;
    }

    // the file holding the sectors: a .cue names it, a .ccd / .mds has it next to it under the same name. Null: why
    static string CdDataFile(string file, out string why)
    {
        why = null;
        string ext = Path.GetExtension(file).ToLowerInvariant(), dir = Path.GetDirectoryName(file);
        if (ext == ".cue")
        {
            MatchCollection ms = Regex.Matches(File.ReadAllText(file), "(?im)^\\s*FILE\\s+\"?([^\"\\r\\n]+?)\"?\\s+\\w+\\s*$");
            if (ms.Count != 1) { why = "Several files: mount the image as a drive, or use the disc"; return null; }
            string f = Path.Combine(dir, ms[0].Groups[1].Value.Trim());
            if (!File.Exists(f)) { why = "The file this .cue names isn't next to it: " + Path.GetFileName(f); return null; }
            return f;
        }
        if (ext == ".ccd" || ext == ".mds")
            foreach (string e in ext == ".ccd" ? new[] { ".img", ".bin" } : new[] { ".mdf" })
            {
                string f = Path.ChangeExtension(file, e);
                if (File.Exists(f)) return f;
            }
        return file;
    }

    static CdSrc CdOpenFile(string file, out string why)
    {
        why = null;
        string f = CdDataFile(file, out why);
        if (f == null) return null;
        FileStream s = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20);
        int off, raw = CdLayout(s, out off);
        if (raw == 0)
        {
            s.Dispose();
            why = "Can't read this image: mount it as a drive, or use the disc";
            return null;
        }
        return new CdSrc { S = s, Raw = raw, Off = off, Sectors = s.Length / raw };
    }

    // an image cut short (a download or a copy that stopped): fewer sectors than the disc itself declares. Null: whole
    static string CdShort(CdSrc c)
    {
        long need;
        try { need = IsoBlocks(c); } catch { return null; }
        return c.Sectors >= need ? null : "This image is incomplete: " + CdGb(c.Sectors * 2048) + " of the CD's " + CdGb(need * 2048);
    }

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sec, uint disp, uint flags, IntPtr tmpl);

    // a drive's CD (a disc, or an image Windows mounted), read as a volume: 2048-byte sectors
    static CdSrc CdOpenDrive(string letter, out string why)
    {
        why = null;
        Microsoft.Win32.SafeHandles.SafeFileHandle h = CreateFile("\\\\.\\" + letter.TrimEnd('\\', ':') + ":", 0x80000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
        if (h.IsInvalid)
        {
            why = "Windows didn't let Uplink read drive " + letter.TrimEnd('\\', ':') + ": (error " + Marshal.GetLastWin32Error() + ")";
            return null;
        }
        CdSrc c = new CdSrc { S = new FileStream(h, FileAccess.Read, 1) };
        try { c.Sectors = IsoBlocks(c); }
        catch (Exception e) { c.Dispose(); why = "Drive " + letter.TrimEnd('\\', ':') + ": can't be read (" + e.Message.TrimEnd('.') + ")"; return null; }
        return c;
    }

    // ---- ISO 9660: the directories of the CD
    class IsoEntry { public string Name; public long Lba, Size; public bool Dir; }

    static byte[] IsoPvd(CdSrc c)
    {
        byte[] p = new byte[2048];
        c.Read(16, p, 0);
        if (p[0] != 1 || Encoding.ASCII.GetString(p, 1, 5) != "CD001") throw new InvalidDataException("no ISO 9660 volume");
        return p;
    }

    static long IsoBlocks(CdSrc c)
    {
        byte[] p = IsoPvd(c);
        if (BitConverter.ToUInt16(p, 128) != 2048) throw new InvalidDataException("not 2048-byte blocks");
        return BitConverter.ToUInt32(p, 80);
    }

    static List<IsoEntry> IsoList(CdSrc c, IsoEntry dir)
    {
        List<IsoEntry> l = new List<IsoEntry>();
        long size = Math.Min(dir.Size, 1 << 20);
        int n = (int)((size + 2047) / 2048);
        byte[] d = new byte[n * 2048];
        for (int i = 0; i < n; i++) c.Read(dir.Lba + i, d, i * 2048);
        int p = 0;
        while (p < size)
        {
            int len = d[p];
            if (len == 0) { p = (p / 2048 + 1) * 2048; continue; }
            if (len < 34 || p + len > d.Length) break;
            int nl = d[p + 32];
            if (!(nl == 1 && d[p + 33] <= 1) && p + 33 + nl <= d.Length)
            {
                string name = Encoding.ASCII.GetString(d, p + 33, nl);
                int semi = name.IndexOf(';');
                if (semi >= 0) name = name.Substring(0, semi);
                l.Add(new IsoEntry { Name = name.TrimEnd('.').ToUpperInvariant(), Lba = BitConverter.ToUInt32(d, p + 2),
                    Size = BitConverter.ToUInt32(d, p + 10), Dir = (d[p + 25] & 2) != 0 });
            }
            p += len;
        }
        return l;
    }

    // a file or folder by its path ("MOVIE", "DATA/RESMISS.RES"); null: not there
    static IsoEntry IsoFind(CdSrc c, string path)
    {
        byte[] p = IsoPvd(c);
        IsoEntry e = new IsoEntry { Name = "", Dir = true, Lba = BitConverter.ToUInt32(p, 158), Size = BitConverter.ToUInt32(p, 166) };
        foreach (string part in path.Split('/'))
        {
            if (e == null || !e.Dir) return null;
            e = IsoList(c, e).Find(x => x.Name == part.ToUpperInvariant());
        }
        return e;
    }

    // null when the CD has what the game and this copy read from it (the English and French discs alike, never their label
    // or the image's hash): __FF.EXE, INSTALL.SCR, DATA\RESMISS.RES and the folders MAPS, MOVIE, SOUND, SPEECH
    static string CdNotTn(CdSrc c)
    {
        try
        {
            foreach (string d in new[] { "MAPS", "MOVIE", "SOUND", "SPEECH" })
            {
                IsoEntry e = IsoFind(c, d);
                if (e == null || !e.Dir) return "This isn't the Terra Nova CD (no " + d + " folder)";
            }
            foreach (string f in new[] { "__FF.EXE", "INSTALL.SCR", "DATA/RESMISS.RES" })
            {
                IsoEntry e = IsoFind(c, f);
                if (e == null || e.Dir) return "This isn't the Terra Nova CD (no " + f.Replace('/', '\\') + ")";
            }
            return null;
        }
        catch (Exception e) { return "This isn't a CD Uplink can read (" + e.Message.TrimEnd('.') + ")"; }
    }

    static long IsoDirBytes(CdSrc c, string path)
    {
        IsoEntry d = IsoFind(c, path);
        long n = 0;
        if (d != null && d.Dir) foreach (IsoEntry e in IsoList(c, d)) if (!e.Dir) n += e.Size;
        return n;
    }

    // a small file of the CD (up to 8 MB: the exe, INSTALL.SCR, a DATA file). Null: not there
    static byte[] IsoBytes(CdSrc c, string path)
    {
        IsoEntry e = IsoFind(c, path);
        if (e == null || e.Dir || e.Size > 8 << 20) return null;
        byte[] b = new byte[(e.Size + 2047) / 2048 * 2048];
        for (long i = 0; i < b.Length / 2048; i++) c.Read(e.Lba + i, b, (int)(i * 2048));
        Array.Resize(ref b, (int)e.Size);
        return b;
    }

    // one file of the CD into a file (through .part: never half there). go: bytes so far (from done), false = stop
    static bool IsoCopyFile(CdSrc c, IsoEntry e, string to, ref long done, Func<long, bool> go)
    {
        byte[] b = new byte[2048 * 64];
        Directory.CreateDirectory(Path.GetDirectoryName(to));
        using (FileStream o = new FileStream(to + ".part", FileMode.Create, FileAccess.Write))
            for (long left = e.Size, s = e.Lba; left > 0; )
            {
                int k = (int)Math.Min(64, (left + 2047) / 2048);
                for (int j = 0; j < k; j++) c.Read(s + j, b, j * 2048);
                int w = (int)Math.Min(left, k * 2048L);
                o.Write(b, 0, w);
                left -= w; s += k; done += w;
                if (go != null && !go(done)) return false;
            }
        File.Move(to + ".part", to);
        return true;
    }

    // what a Large install has on disk (INSTALL.SCR) and this TNOVA lacks, but the exe (its own step): { CD entry, path in
    // TNOVA }. Minimal / Normal installs lack DATA and SPEECH files that Uplink reads from TNOVA only
    static List<KeyValuePair<IsoEntry, string>> CdMissing(CdSrc c, string tnova)
    {
        List<KeyValuePair<IsoEntry, string>> l = new List<KeyValuePair<IsoEntry, string>>();
        byte[] scr = IsoBytes(c, "INSTALL.SCR");
        if (scr == null) return l;
        foreach (string[] f in CdScr(Encoding.ASCII.GetString(scr)))
        {
            if (f[0] == "__FF.EXE" || int.Parse(f[2]) > 2 || File.Exists(Path.Combine(tnova, f[1]))) continue;
            IsoEntry e = IsoFind(c, f[0]);
            if (e != null && !e.Dir) l.Add(new KeyValuePair<IsoEntry, string>(e, f[1]));
        }
        return l;
    }

    // the CD's sectors 0..n-1 into an ISO file (2048 bytes each). go: sectors done so far, false = stop (null back).
    // Back: the ISO's SHA-256
    static string CdWriteIso(CdSrc c, long n, string to, Func<long, bool> go)
    {
        using (FileStream o = new FileStream(to, FileMode.CreateNew, FileAccess.Write, FileShare.None, 1 << 20))
        using (System.Security.Cryptography.SHA256 h = System.Security.Cryptography.SHA256.Create())
        {
            const int BLK = 64;
            byte[] b = new byte[2048 * BLK];
            for (long i = 0; i < n; i += BLK)
            {
                int k = (int)Math.Min(BLK, n - i);
                for (int j = 0; j < k; j++) c.Read(i + j, b, j * 2048);
                o.Write(b, 0, k * 2048);
                h.TransformBlock(b, 0, k * 2048, null, 0);
                if (go != null && !go(i + k)) return null;
            }
            h.TransformFinalBlock(new byte[0], 0, 0);
            return Hex(h.Hash);
        }
    }

    // the files of a CD folder into a folder (those already there are kept). Back: false = stopped
    static bool CdCopyDir(CdSrc c, string path, string to, Func<long, bool> go)
    {
        IsoEntry d = IsoFind(c, path);
        if (d == null || !d.Dir) throw new IOException("the CD has no " + path + " folder");
        Directory.CreateDirectory(to);
        byte[] b = new byte[2048 * 64];
        long done = 0;
        foreach (IsoEntry e in IsoList(c, d))
        {
            if (e.Dir) continue;
            string f = Path.Combine(to, e.Name);
            if (File.Exists(f)) { done += e.Size; continue; }
            using (FileStream o = new FileStream(f + ".part", FileMode.Create, FileAccess.Write))
                for (long left = e.Size, s = e.Lba; left > 0; )
                {
                    int k = (int)Math.Min(64, (left + 2047) / 2048);
                    for (int j = 0; j < k; j++) c.Read(s + j, b, j * 2048);
                    int w = (int)Math.Min(left, k * 2048L);
                    o.Write(b, 0, w);
                    left -= w; s += k; done += w;
                    if (go != null && !go(done)) return false;
                }
            File.Move(f + ".part", f);
        }
        return true;
    }

    // ---- DOSBox Staging: the exe in the folder the player picked (dosbox.exe in the official builds, dosbox-staging.exe
    // in the editions' copy; never dosbox_with_debugger.exe), or in the one folder inside it that has it (the official
    // zip holds one folder, dosbox-staging-v0.83.1: the folder it was unzipped into may be picked)
    static string CdDosboxExe(string dir)
    {
        if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return null;
        string e = CdDosboxExe2(dir);
        if (e != null) return e;
        List<string> l = new List<string>();
        foreach (string s in Directory.GetDirectories(dir)) { e = CdDosboxExe2(s); if (e != null) l.Add(e); }
        return l.Count == 1 ? l[0] : null;
    }
    static string CdDosboxExe2(string dir)
    {
        foreach (string n in new[] { "dosbox.exe", "dosbox-staging.exe" })
            if (File.Exists(Path.Combine(dir, n))) return Path.Combine(dir, n);
        return null;
    }

    // its version, from the exe's own version block (nothing started; the official 0.83.1: "DOSBox Staging", 0.83.1.0);
    // without one, "--version" in a hidden process. Null: not DOSBox Staging
    static Version CdDosboxVer(string exe)
    {
        try
        {
            FileVersionInfo v = FileVersionInfo.GetVersionInfo(exe);
            string who = ((v.ProductName ?? "") + " " + (v.FileDescription ?? "") + " " + (v.CompanyName ?? "")).Replace('-', ' ').Replace('_', ' ');
            if (who.IndexOf("DOSBox Staging", StringComparison.OrdinalIgnoreCase) >= 0 && v.FileMajorPart + v.FileMinorPart > 0)
                return new Version(v.FileMajorPart, v.FileMinorPart, Math.Max(0, v.FileBuildPart));
            ProcessStartInfo psi = new ProcessStartInfo(exe, "--version") { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true,
                RedirectStandardError = true, WindowStyle = ProcessWindowStyle.Hidden, WorkingDirectory = Path.GetDirectoryName(exe) };
            using (Process p = Process.Start(psi))
            {
                string o = p.StandardOutput.ReadToEnd();
                if (!p.WaitForExit(8000)) { try { p.Kill(); } catch { } }
                Match m = Regex.Match(o, @"(?i)dosbox staging[^\d]{0,20}(\d+)\.(\d+)(?:\.(\d+))?");
                if (m.Success) return new Version(int.Parse(m.Groups[1].Value), int.Parse(m.Groups[2].Value), m.Groups[3].Success ? int.Parse(m.Groups[3].Value) : 0);
            }
        }
        catch { }
        return null;
    }

    static readonly Version CD_DOSBOX_MIN = new Version(0, 82, 0);   // (cpu_cycles, which TN+ sets, came with 0.82)

    // ---- the DOSBox conf files of the copy (our own text; what TN+ and the launcher read in them: TN+ starts DOSBox
    // from _DOSBOX with "-conf dosbox_terranova_windows.conf -conf <its launch conf>", made from the launch file below;
    // the launcher reads its imgmount line for the mission editor's play)
    static string CdConfMain()
    {
        return "# Terra Nova on DOSBox Staging, for a copy made from the player's own CD by Terra Nova Uplink (Set up a CD copy).\r\n" +
            "# Terra Nova Plus starts DOSBox with this file, then its own launch file (made from dosbox_terranova_windows_launch.conf).\r\n" +
            "[sdl]\r\nfullscreen = true\r\nfullresolution = desktop\r\n" +
            "[dosbox]\r\nmachine = svga_s3\r\nmemsize = 32\r\n" +
            "[render]\r\naspect = auto\r\n" +
            "[cpu]\r\ncore = auto\r\ncputype = auto\r\ncpu_cycles = 120000\r\ncpu_cycles_protected = auto\r\n" +
            "[mixer]\r\nrate = 48000\r\n" +
            "[sblaster]\r\nsbtype = sb16\r\nsbbase = 220\r\nirq = 7\r\ndma = 1\r\nhdma = 5\r\n" +
            "[midi]\r\nmididevice = auto\r\nmpu401 = intelligent\r\n" +
            "[mouse]\r\nmouse_capture = onclick\r\n" +
            "[dos]\r\nxms = true\r\nems = true\r\numb = true\r\n";
    }

    // C: = the copy's root (so C:\TNOVA, where TN.CFG and _TN.BAT look), D: = the CD
    static string CdConfLaunch()
    {
        return "# Terra Nova's drives and start, for a copy made from the player's own CD by Terra Nova Uplink.\r\n" +
            "[autoexec]\r\nmount C \"..\"\r\nimgmount D \"..\\_ISO\\TNF108.ISO\" -t iso -fs iso\r\nC:\r\nCD \\TNOVA\r\nCLS\r\nCALL TN.BAT\r\nEXIT\r\n";
    }

    // next to the exe it makes DOSBox Staging portable: it reads this one, not the player's own settings
    // (%LOCALAPPDATA%\DOSBox\dosbox-staging.conf)
    static string CdConfPortable()
    {
        return "# Empty on purpose: next to dosbox-staging.exe it keeps this DOSBox to the copy's own settings\r\n" +
            "# (Terra Nova Uplink, Set up a CD copy).\r\n";
    }

    // the copy's _DOSBOX: the whole folder of the player's DOSBox Staging (DLLs, resources, plugins...), its exe as
    // dosbox-staging.exe (TN+'s name), and our conf files next to it, the portable one included (the official builds
    // have none: they would read the player's %LOCALAPPDATA%\DOSBox\dosbox-staging.conf). Back: false = stopped
    static bool CdCopyDosbox(string exe, string db, ref long done, Func<long, bool> go)
    {
        if (!CdCopyTree(Path.GetDirectoryName(exe), db, true, ref done, go)) return false;
        File.Copy(exe, Path.Combine(db, "dosbox-staging.exe"), false);
        File.WriteAllText(Path.Combine(db, "dosbox_terranova_windows.conf"), CdConfMain());
        File.WriteAllText(Path.Combine(db, "dosbox_terranova_windows_launch.conf"), CdConfLaunch());
        File.WriteAllText(Path.Combine(db, "dosbox-staging.conf"), CdConfPortable());
        return true;
    }

    // TN.CFG for the copy's drives: C:\TNOVA and the CD as D:. An install made elsewhere (C:\GAMES\TNOVA, a CD drive
    // E:) names other places in its paths: those are changed, nothing else (no change: the same text back)
    static string CdFixCfg(string text)
    {
        Match t = Regex.Match(text, @"(?im)^[ \t]*targ_dir[ \t]+([^\s+]+)"), d = Regex.Match(text, @"(?im)^[ \t]*cd_dir[ \t]+([A-Za-z]:)");
        string targ = t.Success ? t.Groups[1].Value.TrimEnd('\\') : null, cd = d.Success ? d.Groups[1].Value : null;
        bool moveT = targ != null && !targ.Equals(@"c:\tnova", StringComparison.OrdinalIgnoreCase);
        bool moveD = cd != null && !cd.Equals("D:", StringComparison.OrdinalIgnoreCase);
        if (!moveT && !moveD) return text;
        string[] lines = text.Split('\n');
        for (int i = 0; i < lines.Length; i++)
        {
            Match k = Regex.Match(lines[i], @"^[ \t]*(\w+)");
            if (!k.Success) continue;
            string key = k.Groups[1].Value.ToLowerInvariant();
            if (!(key.EndsWith("_path") || key == "targ_dir" || key == "cd_dir")) continue;
            string l = lines[i];
            if (moveT) l = Regex.Replace(l, "(?i)(?<=[\\s+])" + Regex.Escape(targ) + "(?=[\\\\+\\s]|$)", @"c:\tnova".Replace("$", "$$"));
            if (moveD) l = Regex.Replace(l, "(?i)(?<=[\\s+])" + Regex.Escape(cd) + "(?=[\\\\+\\s]|$)", "D:");
            lines[i] = l;
        }
        return string.Join("\n", lines);
    }

    // the player's install: the folder holding TN.CFG and DATA\RESMISS.RES (TNOVA), the one picked or its TNOVA. Every
    // install level has both; only a Large one has the exe (Minimal and Normal run the CD's)
    static string CdInstallIn(string dir)
    {
        if (string.IsNullOrEmpty(dir)) return null;
        foreach (string d in new[] { Path.Combine(dir, "TNOVA"), dir })
            if (Directory.Exists(d) && File.Exists(Path.Combine(d, "TN.CFG")) && File.Exists(Path.Combine(d, "DATA", "RESMISS.RES")))
                return d;
        return null;
    }

    // a game installed from a CD: a Terra Nova (TN.CFG and DATA) that PLAY can't start and that isn't a Steam or GOG copy
    static bool CdInstall(string g)
    {
        return !string.IsNullOrEmpty(g) && !CanStart(g) && CdStore(g) == null && CdInstallIn(g) != null;
    }

    // a place the copy can't go (null: it can): inside the player's game folder, his DOSBox's folder, or a Steam or GOG game
    static string CdPlaceBad(string full, string mine, string dos)
    {
        full = Path.GetFullPath(full);
        Func<string, bool> under = d => d != null && (full.TrimEnd('\\') + "\\").StartsWith(Path.GetFullPath(d).TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase);
        if (under(mine)) return "Pick a folder outside your game's folder";
        if (under(dos)) return "Pick a folder outside DOSBox's folder";
        for (string d = Path.GetDirectoryName(full); d != null; d = Path.GetDirectoryName(d))
            if (CdStore(d) != null) return "Pick a folder outside the Steam or GOG game";
        return null;
    }

    // where the copy goes unless the player picks a place: next to the launcher's folder (deleting or replacing that folder
    // keeps the copy), inside it only when its parent takes no new folder; never a place CdPlaceBad refuses (all refused:
    // the first one, and the window says why)
    static string CdDefaultTarget(string root, Func<string, bool> canWrite, Func<string, string> bad)
    {
        string r = Path.GetFullPath(root), up = r.Length > 3 ? Path.GetDirectoryName(r.TrimEnd('\\')) : null, first = null;
        List<string> bases = new List<string>();
        if (up != null && canWrite(up)) bases.Add(up);
        bases.Add(r);
        foreach (string b in bases)
            for (int n = 1; ; n++)
            {
                string t = Path.Combine(b, n == 1 ? "Terra Nova (CD copy)" : "Terra Nova (CD copy " + n + ")");
                if (Directory.Exists(t) && Directory.EnumerateFileSystemEntries(t).GetEnumerator().MoveNext()) continue;
                if (first == null) first = t;
                if (bad(t) == null) return t;
                break;
            }
        return first;
    }

    // its exe (TN+ keeps the original next to its prepared copy). Null: none (a Minimal or Normal install)
    static string CdGameExe(string tnova)
    {
        foreach (string n in new[] { "__FF.EXE.tnplus-original", "__FF.EXE" })
            if (File.Exists(Path.Combine(tnova, n))) return Path.Combine(tnova, n);
        return null;
    }

    // what is copied from the player's folders: everything but UNIVBE.DRV in TNOVA (the game would use that VESA driver;
    // DOSBox has its own, as in the Steam edition); in DOSBox's folder not its uninstaller, its own settings and logs,
    // captures, nor conf files of the editions
    static bool CdSkip(string rel, bool dosbox)
    {
        string n = Path.GetFileName(rel).ToLowerInvariant();
        bool top = rel.IndexOf('\\') < 0;
        if (!dosbox) return top && n == "univbe.drv";
        if (n.StartsWith("unins")) return true;
        if (top && (n == "dosbox-staging.conf" || n == "stderr.txt" || n == "stdout.txt" || n == "capture" || n.StartsWith("dosbox_terranova")
            || n == "dosbox.exe" || n == "dosbox-staging.exe")) return true;
        return false;
    }

    static long CdTreeBytes(string dir, bool dosbox)
    {
        long n = 0;
        foreach (string f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories))
            if (!CdSkip(f.Substring(dir.Length).TrimStart('\\'), dosbox)) n += new FileInfo(f).Length;
        return n;
    }

    static bool CdCopyTree(string from, string to, bool dosbox, ref long done, Func<long, bool> go)
    {
        Directory.CreateDirectory(to);
        foreach (string d in Directory.GetDirectories(from, "*", SearchOption.AllDirectories))
        {
            string rel = d.Substring(from.Length).TrimStart('\\');
            if (!CdSkip(rel, dosbox) && !CdSkipUnder(rel, dosbox)) Directory.CreateDirectory(Path.Combine(to, rel));
        }
        foreach (string f in Directory.GetFiles(from, "*", SearchOption.AllDirectories))
        {
            string rel = f.Substring(from.Length).TrimStart('\\');
            if (CdSkip(rel, dosbox) || CdSkipUnder(rel, dosbox)) continue;
            File.Copy(f, Path.Combine(to, rel), false);
            done += new FileInfo(f).Length;
            if (go != null && !go(done)) return false;
        }
        return true;
    }

    static bool CdSkipUnder(string rel, bool dosbox)
    {   // (a file in a skipped folder: DOSBox's capture folder)
        int i = rel.IndexOf('\\');
        return i > 0 && CdSkip(rel.Substring(0, i), dosbox);
    }

    static string CdGb(long b)
    {
        if (b < 1000L << 20) return (b <= 0 ? 0 : Math.Max(1, (b + (1 << 20) - 1) >> 20)) + " MB";
        return (b / 1073741824.0).ToString(b < 10L * 1073741824 ? "0.0" : "0", CultureInfo.InvariantCulture) + " GB";
    }

    // the folder picker / the file picker (filter null: a folder), opened in start (its nearest folder that exists; null:
    // Windows' own choice). (Tests replace this one function)
    static string CdAsk(string key, string title, string filter, IWin32Window owner, string start = null)
    {
        try { while (start != null && !Directory.Exists(start)) start = Path.GetDirectoryName(start); } catch { start = null; }
        if (filter == null)
            using (FolderBrowserDialog d = new FolderBrowserDialog { Description = title, ShowNewFolderButton = key == "target" })
            {
                if (start != null) d.SelectedPath = start;
                return d.ShowDialog(owner) == DialogResult.OK ? d.SelectedPath : null;
            }
        using (OpenFileDialog d = new OpenFileDialog { Title = title, Filter = filter, CheckFileExists = true })
        {
            if (start != null) d.InitialDirectory = start;
            return d.ShowDialog(owner) == DialogResult.OK ? d.FileName : null;
        }
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    static extern int SHGetKnownFolderPath([MarshalAs(UnmanagedType.LPStruct)] Guid id, uint flags, IntPtr token, out IntPtr path);

    // the player's Downloads folder (where it really is, moved or not)
    static string Downloads()
    {
        IntPtr p;
        try
        {
            if (SHGetKnownFolderPath(new Guid("374DE290-123F-4565-9164-39C4925E467B"), 0, IntPtr.Zero, out p) == 0)
                try { return Marshal.PtrToStringUni(p); } finally { Marshal.FreeCoTaskMem(p); }
        }
        catch { }
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
    }

    // what was picked in the window, kept while the launcher stays open (the window opened again starts from it)
    static string cdLastFolder, cdLastPatch, cdLastDos, cdLastImage, cdLastDrive, cdLastTarget;

    static void CdHelpOpen()
    {
        if (busy) { Status("Stop the game first, then set up the CD copy.", CAmber); return; }
        using (CdHelp h = new CdHelp()) h.ShowDialog(form);
    }

    // a path, dimmed, shortened in its middle when long (not a sentence: never cut at its end)
    class PathText : Drawn
    {
        public Color Ink = CDim;
        public PathText() : base(false) { F = F11; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            StrIn(g, Text, F, Ink, new RectangleF(0, 0, W, H), TFPath);
        }
    }

    // ---- the window: five steps (each a line of state, with what to do), then Prepare
    class CdHelp : Form
    {
        const int WW = 640, HH = 508, RX = 16, Y0 = 82, RH = 64;
        Surface root;
        LedLine[] st = new LedLine[5];
        PathText[] sub = new PathText[5];
        Btn bFolder, bReadme, bPatchPage, bPatch, bDosPage, bDos, bDrive, bImage, bTarget, bPrepare, bClose;
        LedLine prog;
        string tnova, mineDir, exeKind = "", why0, why1, why2, why3;   // (mineDir: the player's own folder, never written in)
        string store;                                         // (the folder picked is a Steam or GOG copy: CdStore)
        long tnovaBytes;
        int level = -1;                                       // (TN.CFG's install_level: 0 Minimal, 1 Normal, 2 Large)
        byte[] diskExe, cdExe, cdResmiss, cdResgame;          // (diskExe null: the install runs the CD's exe)
        byte[] tnpBytes;                                      // (the TNPlus.exe PLAY starts: the exes it takes)
        string cdExeKind = "", mix;
        List<string[]> cdFiles = new List<string[]>();        // (what a Large install has on disk: CD path, TNOVA path, level, size)
        long missBytes;
        int missCount;
        byte[] patch;
        string patchFile;
        string dosExe;
        Version dosVer;
        long dosBytes;
        string cdFile, cdDrive;
        long cdSectors, cdMovie;
        bool cdOk;
        string target;
        volatile bool cancel;
        volatile bool working;
        string note;                                          // (what the last Prepare said, until something is picked again)
        Color noteInk;

        public CdHelp()
        {
            Text = "Set up a CD copy";
            FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false; ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent; BackColor = CBack; Font = form.Font;
            try { Icon = form.Icon; } catch { }
            root = new Surface { Location = Point.Empty, Size = new Size(WW, HH) };
            root.Look = delegate(Graphics g) {
                Spaced(g, "SET UP A CD COPY", F10b, CAmber, RX, 14, 1.2f);
                using (Pen l = new Pen(CLine))
                    for (int i = 0; i <= 5; i++) g.DrawLine(l, RX, Y0 - 8 + i * RH, WW - RX, Y0 - 8 + i * RH);
            };
            Controls.Add(root);
            Line("For a game installed from your own CD. Uplink builds a ready copy in a new folder,", 34);
            Line("from your files only: nothing is downloaded, your folder and CD are not changed.", 52);
            string[] heads = { "1   Your Terra Nova folder", "2   Game version", "3   DOSBox Staging", "4   Your CD", "5   Where the copy goes" };
            for (int i = 0; i < 5; i++)
            {
                int y = Y0 + i * RH;
                root.Controls.Add(new Txt { Text = heads[i], F = F12s, Ink = Color.White, Location = new Point(RX, y), Size = new Size(380, 18) });
                st[i] = new LedLine { F = F12, Location = new Point(RX, y + 20), Size = new Size(388, 18) };
                root.Controls.Add(st[i]);
                sub[i] = new PathText { Location = new Point(RX + 17, y + 39), Size = new Size(WW - 2 * RX - 17, 16) };
                root.Controls.Add(sub[i]);
            }
            bFolder = Key(root, WW - RX - 120, Y0 + 12, 120, 26, "Browse...");
            bReadme = Key(root, WW - RX - 120 - 8 - 112, Y0 + 12, 112, 26, "README");   // (GOG's 1.08 build: its Beta branch, as the README says)
            bPatchPage = Key(root, WW - RX - 120 - 8 - 112, Y0 + RH + 12, 112, 26, "Patch page");
            bPatch = Key(root, WW - RX - 120, Y0 + RH + 12, 120, 26, "Pick the zip...");
            bDosPage = Key(root, WW - RX - 120 - 8 - 112, Y0 + 2 * RH + 12, 112, 26, "Download page");
            bDos = Key(root, WW - RX - 120, Y0 + 2 * RH + 12, 120, 26, "Pick its folder...");
            bDrive = Key(root, WW - RX - 120 - 8 - 112, Y0 + 3 * RH + 12, 112, 26, "Drive...");
            bImage = Key(root, WW - RX - 120, Y0 + 3 * RH + 12, 120, 26, "Image file...");
            bTarget = Key(root, WW - RX - 120, Y0 + 4 * RH + 12, 120, 26, "Change...");
            prog = new LedLine { F = F12, Location = new Point(RX, Y0 + 5 * RH + 6), Size = new Size(WW - 2 * RX, 20) };
            root.Controls.Add(prog);
            bPrepare = Key(root, WW - RX - 110 - 10 - 140, HH - 16 - 34, 140, 34, "Prepare");
            bPrepare.Fill = COrange; bPrepare.Line = COrange; bPrepare.Ink = Color.FromArgb(30, 14, 0); bPrepare.F = F12s;
            bClose = Key(root, WW - RX - 110, HH - 16 - 34, 110, 34, "Close");

            bFolder.Click += delegate { string p = CdAsk("folder", "Pick the folder you installed Terra Nova in from your CD (TNOVA, or the folder that holds it)", null, this, mineDir ?? cdLastFolder); if (p != null) SetFolder(p); };
            bReadme.Click += delegate { Open("https://github.com/" + UPLINK_REPO + "#quick-start"); };
            bPatchPage.Click += delegate { Log("CD copy: patch page opened"); Open(CD_PATCH_PAGE); };
            bPatch.Click += delegate { string p = CdAsk("patch", "Pick the 1.09 patch you downloaded (tnv109.zip)", "The 1.09 patch (tnv109.zip)|*.zip;*.exe|All files|*.*", this, patchFile != null ? Path.GetDirectoryName(patchFile) : Downloads()); if (p != null) SetPatch(p); };
            bDosPage.Click += delegate { Log("CD copy: DOSBox Staging page opened"); Open(CD_DOSBOX_PAGE); };
            bDos.Click += delegate { string p = CdAsk("dosbox", "Pick your DOSBox Staging folder (the one with dosbox.exe)", null, this, cdLastDos ?? Downloads()); if (p != null) SetDosbox(p); };
            bDrive.Click += delegate { DriveMenu(); };
            bImage.Click += delegate {
                string p = CdAsk("image", "Pick the image file of your CD", "CD images|*.iso;*.img;*.bin;*.cue;*.ccd;*.mdf;*.mds;*.nrg;*.cdi;*.chd|All files|*.*", this,
                    cdFile != null ? Path.GetDirectoryName(cdFile) : mineDir);
                if (p != null) SetImage(p);
            };
            bTarget.Click += delegate {
                string p = CdAsk("target", "Pick where the copy goes (a new or empty folder)", null, this, target);
                if (p == null) return;
                if (Directory.Exists(p) && Directory.EnumerateFileSystemEntries(p).GetEnumerator().MoveNext()) p = Path.Combine(p, "Terra Nova (CD copy)");
                target = cdLastTarget = p; note = null; ShowAll();
            };
            bPrepare.Click += delegate { if (!working) Prepare(); };
            bClose.Click += delegate { if (working) { cancel = true; Progress("Cancelling...", CAmber); } else Close(); };
            FormClosing += delegate(object s, FormClosingEventArgs e) { if (working) { cancel = true; e.Cancel = true; } };

            try { tnpBytes = File.Exists(TnpExe) ? File.ReadAllBytes(TnpExe) : null; } catch { tnpBytes = null; }
            Retarget();
            ClientSize = new Size(S(WW), S(HH));
            ScaleTree(root);
            root.Size = ClientSize;
            DarkBar(this);
            // what was picked before (while the launcher stays open), each checked again; step 1: the game in use when it
            // is a CD install, else the folder picked before
            if (cdLastPatch != null && File.Exists(cdLastPatch)) SetPatch(cdLastPatch);
            if (cdLastDos != null && Directory.Exists(cdLastDos)) SetDosbox(cdLastDos);
            if (cdLastImage != null && File.Exists(cdLastImage)) SetImage(cdLastImage);
            else if (cdLastDrive != null && DriveReady(cdLastDrive)) SetDrive(cdLastDrive);
            if (cdLastTarget != null) target = cdLastTarget;
            string gd = Game();
            if (CdInstall(gd)) SetFolder(gd);
            else if (cdLastFolder != null && Directory.Exists(cdLastFolder)) SetFolder(cdLastFolder);
            else ShowAll();
        }

        static bool DriveReady(string l) { try { return new DriveInfo(l).IsReady; } catch { return false; } }

        // the default place (CdDefaultTarget), again once the game's or DOSBox's folder is known, unless one was picked
        void Retarget()
        {
            if (cdLastTarget != null) return;
            string dd = dosExe != null ? Path.GetDirectoryName(dosExe) : null;
            target = CdDefaultTarget(Root, CanWrite, t => CdPlaceBad(t, mineDir, dd));
        }

        // a folder that takes a new folder (one made and removed at once)
        static bool CanWrite(string dir)
        {
            try
            {
                string t = Path.Combine(dir, ".uplink-write-test-" + Process.GetCurrentProcess().Id);
                Directory.CreateDirectory(t);
                Directory.Delete(t);
                return true;
            }
            catch { return false; }
        }

        void Line(string s, int y) { root.Controls.Add(new Txt { Text = s, F = F12, Ink = CSoft, Location = new Point(RX, y), Size = new Size(WW - 2 * RX, 18) }); }

        void SetFolder(string p)
        {
            note = null;
            tnova = CdInstallIn(p); exeKind = ""; why0 = null; tnovaBytes = 0; level = -1; diskExe = null;
            mineDir = tnova == null ? null : string.Equals(Path.GetFullPath(p).TrimEnd('\\'), tnova.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase) ? tnova : Path.GetDirectoryName(tnova);
            string home = tnova != null ? Path.GetDirectoryName(tnova) : null;
            store = home != null && File.Exists(Path.Combine(home, CD_COPY_NOTE)) && CanStart(home) ? null : CdStore(p) ?? CdStore(Path.GetDirectoryName(Path.GetFullPath(p)));
            if (home != null && store == null && CanStart(home)) why0 = "That copy is already ready for Uplink";
            else if (store == "gog108") why0 = "GOG's 1.08 build: Uplink needs its Beta branch";
            else if (store != null) why0 = "That's a Steam or GOG copy, not a CD install";
            else if (tnova == null) why0 = "No Terra Nova install in that folder";
            else
                try
                {
                    level = CdLevel(File.ReadAllText(Path.Combine(tnova, "TN.CFG")));
                    string ge = CdGameExe(tnova);
                    diskExe = ge != null ? File.ReadAllBytes(ge) : null;
                    exeKind = diskExe != null ? CdExeKind(diskExe, tnpBytes) : "";
                    tnovaBytes = CdTreeBytes(tnova, false);
                }
                catch (Exception e) { why0 = "That folder can't be read (" + e.Message.TrimEnd('.') + ")"; }
            if (tnova != null && why0 == null) cdLastFolder = p;
            Recalc();
            Retarget();
            Log("CD copy: folder " + p + " -> " + (tnova ?? "none") + ", install_level " + level + ", exe " + (diskExe != null ? exeKind : "none (runs the CD's)") + (why0 != null ? ", " + why0 : ""));
            ShowAll();
        }

        // what the copy adds from the CD to this install, and whether the two match (after a folder or a CD is picked)
        void Recalc()
        {
            missBytes = 0; missCount = 0; mix = null;
            if (tnova == null || why0 != null || !cdOk) return;
            try
            {
                Func<string, byte[]> mine = n => { string f = Path.Combine(tnova, "DATA", n); return File.Exists(f) ? File.ReadAllBytes(f) : null; };
                mix = CdMixWhy(mine("RESMISS.RES"), cdResmiss) ?? CdMixWhy(mine("RESGAME.RES"), cdResgame);
            }
            catch (Exception e) { mix = "Your game's DATA can't be read (" + e.Message.TrimEnd('.') + ")"; }
            if (mix == null)
                foreach (string[] f in cdFiles)
                    if (!File.Exists(Path.Combine(tnova, f[1]))) { missCount++; missBytes += long.Parse(f[3]); }
            Log("CD copy: " + missCount + " files to add from the CD (" + CdGb(missBytes) + ")" + (mix != null ? ", " + mix : ""));
        }

        // the exe the copy will run: the install's own, else the CD's ("" until the CD is picked)
        string Kind() { return diskExe != null ? exeKind : cdOk && mix == null ? cdExeKind : ""; }
        byte[] KindExe() { return diskExe ?? cdExe; }

        void SetPatch(string p)
        {
            note = null;
            string why;
            patch = CdPatchExe(p, out why); patchFile = p; why1 = why;
            if (patch != null) cdLastPatch = p;
            Log("CD copy: patch " + p + (patch != null ? " ok" : ": " + why));
            ShowAll();
        }

        void SetDosbox(string p)
        {
            note = null;
            dosExe = CdDosboxExe(p); dosVer = null; why2 = null; dosBytes = 0;
            if (dosExe == null) why2 = "No DOSBox Staging in that folder";
            else
            {
                dosVer = CdDosboxVer(dosExe);
                if (dosVer == null) why2 = "That isn't DOSBox Staging";
                else if (dosVer < CD_DOSBOX_MIN) why2 = "DOSBox Staging " + dosVer.ToString(3) + " is too old: 0.82 or later";
                else try { dosBytes = CdTreeBytes(Path.GetDirectoryName(dosExe), true) + new FileInfo(dosExe).Length; } catch (Exception e) { why2 = "That folder can't be read (" + e.Message.TrimEnd('.') + ")"; }
            }
            if (why2 == null) cdLastDos = p;
            Retarget();
            Log("CD copy: DOSBox " + p + " -> " + (dosExe ?? "none") + " " + (dosVer != null ? dosVer.ToString(3) : "") + (why2 != null ? ", " + why2 : ""));
            ShowAll();
        }

        // the drives holding the Terra Nova CD (a disc, or an image Windows mounted), and the CD drives without it
        void DriveMenu()
        {
            ContextMenuStrip m = new ContextMenuStrip { Renderer = new ToolStripProfessionalRenderer(new DarkColors()), ForeColor = CText, Font = FBody };
            foreach (DriveInfo d in DriveInfo.GetDrives())
            {
                string l = d.Name.Substring(0, 2);
                bool ready = false, tn = false;
                string label = "";
                try { ready = d.IsReady; if (ready) { label = d.VolumeLabel; tn = File.Exists(Path.Combine(d.Name, "__FF.EXE")) && Directory.Exists(Path.Combine(d.Name, "MOVIE")) && Directory.Exists(Path.Combine(d.Name, "DATA")); } }
                catch { }
                if (tn) m.Items.Add(l + "   Terra Nova CD" + (label != "" ? " (" + label + ")" : ""), null, delegate { SetDrive(l); });
                else if (d.DriveType == DriveType.CDRom) m.Items.Add(l + "   " + (ready ? "not the Terra Nova CD" : "no disc")).Enabled = false;
            }
            if (m.Items.Count == 0) m.Items.Add("No drive holds the Terra Nova CD").Enabled = false;
            m.Show(bDrive, new Point(0, bDrive.Height));
        }

        void SetDrive(string l)
        {
            note = null;
            cdDrive = l; cdFile = null;
            string why;
            using (CdSrc c = CdOpenDrive(l, out why)) CheckCd(c, why, "drive " + l);
            if (cdOk) { cdLastDrive = l; cdLastImage = null; }
        }

        void SetImage(string p)
        {
            note = null;
            cdFile = p; cdDrive = null;
            string why;
            CdSrc c = null;
            try { c = CdOpenFile(p, out why); }
            catch (Exception e) { why = "That file can't be read (" + e.Message.TrimEnd('.') + ")"; }
            using (c) CheckCd(c, why, p);
            if (cdOk) { cdLastImage = p; cdLastDrive = null; }
        }

        void CheckCd(CdSrc c, string why, string what)
        {
            cdOk = false; cdSectors = cdMovie = 0; cdExe = cdResmiss = cdResgame = null; cdExeKind = ""; cdFiles = new List<string[]>();
            if (c != null) why = CdNotTn(c) ?? CdShort(c);   // (an image cut short: refused now, not halfway through Prepare)
            if (c != null && why == null)
                try
                {
                    cdSectors = c.Sectors;
                    cdMovie = IsoDirBytes(c, "MOVIE");
                    cdExe = IsoBytes(c, "__FF.EXE");
                    cdExeKind = cdExe != null ? CdExeKind(cdExe, tnpBytes) : "other";
                    cdResmiss = IsoBytes(c, "DATA/RESMISS.RES");
                    cdResgame = IsoBytes(c, "DATA/RESGAME.RES");
                    foreach (string[] f in CdScr(Encoding.ASCII.GetString(IsoBytes(c, "INSTALL.SCR"))))
                    {
                        if (f[0] == "__FF.EXE" || int.Parse(f[2]) > 2) continue;
                        IsoEntry e = IsoFind(c, f[0]);
                        if (e != null && !e.Dir) cdFiles.Add(new[] { f[0], f[1], f[2], e.Size.ToString(CultureInfo.InvariantCulture) });
                    }
                    cdOk = true;
                }
                catch (Exception e) { why = "That CD can't be read (" + e.Message.TrimEnd('.') + ")"; }
            why3 = why;
            Log("CD copy: CD " + what + (c != null ? " (" + c.Raw + "-byte sectors" + (c.Raw == 2352 ? ", data at " + c.Off : "") + ", " + cdSectors + " sectors)" : "") +
                (cdOk ? " ok, its exe " + cdExeKind + " (" + (cdExe != null ? cdExe.Length : 0) + " bytes), " + cdFiles.Count + " files in its copy list" : ": " + why));
            Recalc();
            ShowAll();
        }

        // the copy's size: the CD's part only once a CD that can be used is picked (CdKnown); until then the line says so
        bool CdKnown() { return cdOk && mix == null; }
        long Need() { return tnovaBytes + (CdKnown() ? cdSectors * 2048 + cdMovie + missBytes : 0) + (diskExe == null || Kind() == "en108" ? EN_EXE : 0) + dosBytes; }

        long Free()
        {
            try { return new DriveInfo(Path.GetPathRoot(Path.GetFullPath(target))).AvailableFreeSpace; } catch { return -1; }
        }

        bool TargetOk(out string why)
        {
            why = null;
            try
            {
                string full = Path.GetFullPath(target);
                if (Directory.Exists(full) && Directory.EnumerateFileSystemEntries(full).GetEnumerator().MoveNext()) why = "That folder isn't empty: pick another";
                else if ((why = CdPlaceBad(full, mineDir, dosExe != null ? Path.GetDirectoryName(dosExe) : null)) != null) { }
                else if (Free() >= 0 && Need() > 0 && Free() < Need() + (64L << 20)) why = "Not enough space: needs about " + CdGb(Need()) + ", " + CdGb(Free()) + " free";
            }
            catch (Exception e) { why = "That place can't be used (" + e.Message.TrimEnd('.') + ")"; }
            return why == null;
        }

        bool[] Done()
        {
            string w;
            bool f = tnova != null && why0 == null;
            string k = Kind();
            bool v = f && (k == "known" || (k == "en108" && patch != null));
            return new[] { f, v, dosExe != null && why2 == null, cdOk && mix == null, TargetOk(out w) };
        }

        // a state line too long for its row because of a Windows message in it ("That folder can't be read (Access to
        // the path ... is denied)"): the message goes to the line under it. Either line still too long is cut with "…"
        void Row(int i, bool ok, string state, string more)
        {
            int k = state.IndexOf(" (");
            if (!ok && k > 0 && state.EndsWith(")") && Fit(state, F12, 388 - 17) != state)
            {
                more = Fit(state.Substring(k + 2, state.Length - k - 3), F11, WW - 2 * RX - 17);
                state = state.Substring(0, k);
            }
            st[i].Text = Fit(state, F12, 388 - 17); st[i].On = ok ? CGreen : CAmber; st[i].Invalidate();
            sub[i].Text = more ?? ""; sub[i].Invalidate();
        }

        static string Fit(string s, Font f, float w)
        {
            using (Bitmap bm = new Bitmap(8, 8))
            using (Graphics g = Graphics.FromImage(bm))
            {
                if (StrW(g, s, f) <= w) return s;
                while (s.Length > 1 && StrW(g, s.TrimEnd() + "\u2026", f) > w) s = s.Substring(0, s.Length - 1);
                return s.TrimEnd() + "\u2026";
            }
        }

        void ShowAll()
        {
            bool[] d = Done();
            // 1 the folder
            if (tnova == null && why0 == null) Row(0, false, "Pick the folder you installed the game in", "Its TNOVA folder, or the folder that holds it");
            else if (why0 != null) Row(0, false, why0, store == "gog108" ? "In GOG Galaxy: More > Manage installation > Configure... > Beta channels, pick Beta" :
                store != null ? "This is only for a game installed from your own CD" :
                why0.StartsWith("That copy is already") ? "Pick it with Change on the Play page" : "It needs TNOVA with TN.CFG and DATA");
            else Row(0, true, "Your CD install" + (level == 0 ? " (Minimal)" : level == 1 ? " (Normal)" : level == 2 ? " (Large)" : "") + ": found", tnova);
            // 2 the exe (the install's own, or at Minimal and Normal the CD's)
            string k = Kind();
            bool needPatch = d[0] && k == "en108";
            if (!d[0]) Row(1, false, "Checked once your folder is picked", "");
            else if (k == "") Row(1, false, "Your install runs the game from the CD", cdOk && mix != null ? "Checked once the CD your game came from is picked (step 4)" :
                cdFile != null || cdDrive != null ? "Checked once your CD can be read (step 4)" : "Checked once your CD is picked (step 4)");
            else if (k == "known") Row(1, true, CdExeName(KindExe()) + (diskExe == null ? " from your CD" : "") + ": ready", "");
            else if (k == "en108" && patch != null) Row(1, true, "English 1.08: the copy gets the official 1.09", patchFile);
            else if (k == "en108") Row(1, false, why1 ?? "English 1.08: it needs the official 1.09 patch",
                "On the Patch page, click \"patch 1.09\", then Download; then Pick the zip in your Downloads");
            else Row(1, false, "Uplink doesn't know this version of the game", "Terra Nova Plus doesn't take this __FF.EXE");
            // 3 DOSBox
            if (dosExe == null && why2 == null) Row(2, false, "Install DOSBox Staging 0.82 or later", "Download page: get it there, then Pick its folder (installed or unzipped)");
            else if (why2 != null) Row(2, false, why2, dosExe ?? "Pick the folder that has dosbox.exe");
            else Row(2, true, "DOSBox Staging " + dosVer.ToString(3) + ": ready", Path.GetDirectoryName(dosExe));
            // 4 the CD
            if (cdFile == null && cdDrive == null) Row(3, false, "Pick the drive with your CD, or an image file", "A disc, or an image Windows mounted, is a drive");
            else if (!cdOk) Row(3, false, why3 ?? "That CD can't be used", cdDrive != null ? "Drive " + cdDrive : cdFile);
            else if (mix != null) Row(3, false, mix, cdDrive != null ? "Drive " + cdDrive : cdFile);
            else Row(3, true, cdDrive != null ? "The Terra Nova CD, in drive " + cdDrive : "Image file: the Terra Nova CD", cdDrive != null ? "Read once into _ISO\\TNF108.ISO" : cdFile);
            // 5 where
            string tw;
            bool tok = TargetOk(out tw);
            long fr = Free();
            Row(4, tok, tw ?? (Need() > 0 ? "Needs about " + CdGb(Need()) + (CdKnown() ? "" : " + your CD") + (fr >= 0 ? ", " + CdGb(fr) + " free" : "") : "A new folder"), target);
            bPatchPage.Visible = bPatch.Visible = needPatch;
            bReadme.Visible = store == "gog108" && why0 != null;
            bool all = d[0] && d[1] && d[2] && d[3] && d[4];
            bPrepare.Enabled = all && !working;
            bPrepare.Fill = bPrepare.Line = bPrepare.Enabled ? COrange : Mix(COrange, CBack, 0.72f);   // (dimmed until every step is done)
            bPrepare.Invalidate();
            foreach (Btn b in new[] { bFolder, bPatch, bDos, bDrive, bImage, bTarget }) b.Enabled = !working;
            bClose.Text = working ? "Cancel" : "Close";
            if (!working)
            {
                List<string> todo = new List<string>();
                for (int i = 0; i < 5; i++) if (!d[i]) todo.Add((i + 1).ToString());
                if (note != null) Progress(note, noteInk);
                else Progress(all ? "Ready: Prepare makes the copy (about " + CdGb(Need()) + ")" :
                    "To do: step" + (todo.Count > 1 ? "s " : " ") + string.Join(", ", todo.ToArray()), all ? CGreen : CLedOff);
            }
            root.Dirty();
        }

        void Progress(string s, Color c)
        {
            prog.Text = Fit(s, F12, WW - 2 * RX - 17); prog.On = c; prog.Invalidate();
        }

        void Prepare()
        {
            working = true; cancel = false;
            ShowAll();
            string final = Path.GetFullPath(target), part = final + ".preparing";
            string tn = tnova, dexe = dosExe, file = cdFile, drive = cdDrive;
            byte[] exe = Kind() == "en108" ? patch : null, tnp = tnpBytes;
            bool exeFromCd = diskExe == null && Kind() == "known";
            long total = Need();
            Log("CD copy: preparing " + final + " (about " + CdGb(total) + ")");
            new Thread(delegate() {
                string step = "starting", fail = null;
                long base0 = 0;
                int said = Environment.TickCount - 1000;
                Func<string, int, int, Func<long, bool>> go = delegate(string what, int n, int of) {
                    step = what;
                    long b0 = base0;
                    return delegate(long done) {
                        if (Environment.TickCount - said < 150) return !cancel;
                        said = Environment.TickCount;
                        int pct = total > 0 ? (int)Math.Min(99, (b0 + done) * 100 / total) : 0;
                        string s = "Step " + n + " of " + of + ": " + what + " (" + pct + " %)...";
                        BeginInvoke((Action)delegate { if (working && !cancel) Progress(s, CAmber); });
                        return !cancel;
                    };
                };
                try
                {
                    if (Directory.Exists(part))
                    {
                        if (!File.Exists(Path.Combine(part, CD_COPY_NOTE))) throw new IOException(part + " is in the way");
                        Directory.Delete(part, true);
                    }
                    Directory.CreateDirectory(part);
                    File.WriteAllText(Path.Combine(part, CD_COPY_NOTE), "Terra Nova, prepared by Terra Nova Uplink (Set up a CD copy) from the player's own CD, " +
                        DateTime.Now.ToString("yyyy-MM-dd HH:mm") + ".\r\nThe game's folder: " + tn + "\r\nThe CD: " + (drive != null ? "drive " + drive : file) +
                        "\r\nDOSBox Staging: " + dexe + "\r\n");
                    long done = 0;
                    if (!CdCopyTree(tn, Path.Combine(part, "TNOVA"), false, ref done, go("copying your TNOVA folder", 1, 4))) throw new OperationCanceledException();
                    base0 += done;
                    string tn2 = Path.Combine(part, "TNOVA");
                    Directory.CreateDirectory(Path.Combine(part, "_ISO"));
                    string iso = Path.Combine(part, "_ISO", "TNF108.ISO"), sha;
                    string why;
                    using (CdSrc c = drive != null ? CdOpenDrive(drive, out why) : CdOpenFile(file, out why))
                    {
                        if (c == null) throw new IOException(why);
                        Func<long, bool> g2 = go("writing _ISO\\TNF108.ISO from your CD", 2, 4);
                        sha = CdWriteIso(c, c.Sectors, iso, s => g2(s * 2048));   // (it counts sectors, the line bytes)
                        if (sha == null) throw new OperationCanceledException();
                        base0 += c.Sectors * 2048;
                    }
                    Log("CD copy: _ISO\\TNF108.ISO written from " + (drive != null ? "drive " + drive : file) + ", SHA-256 " + sha + (sha == SHA_CD_EN ? " (the English CD as known)" : ""));
                    using (CdSrc c = new CdSrc { S = new FileStream(iso, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20) })
                    {
                        c.Sectors = c.S.Length / 2048;
                        string bad = CdNotTn(c);
                        if (bad != null) throw new IOException("the ISO made from your CD is not right: " + bad);
                        // what a Large install has on disk and this one left on the CD (Minimal, Normal), the CD's exe
                        // when the install runs it from there, then MOVIE (no install copies it; Uplink reads it in TNOVA)
                        foreach (string d in new[] { "DATA", "SOUND", "MAPS", "SPEECH" }) Directory.CreateDirectory(Path.Combine(tn2, d));
                        List<KeyValuePair<IsoEntry, string>> miss = CdMissing(c, tn2);
                        long d3 = 0;
                        Func<long, bool> g3 = go("copying what your install left on the CD", 3, 4);
                        foreach (KeyValuePair<IsoEntry, string> m in miss)
                            if (!IsoCopyFile(c, m.Key, Path.Combine(tn2, m.Value), ref d3, g3)) throw new OperationCanceledException();
                        if (exeFromCd && !IsoCopyFile(c, IsoFind(c, "__FF.EXE"), Path.Combine(tn2, "__FF.EXE"), ref d3, g3)) throw new OperationCanceledException();
                        Log("CD copy: " + miss.Count + " files added from the CD (" + d3 + " bytes)" + (exeFromCd ? ", the CD's exe among them" : ""));
                        base0 += d3;
                        if (!CdCopyDir(c, "MOVIE", Path.Combine(tn2, "MOVIE"), go("copying the CD's MOVIE folder", 3, 4))) throw new OperationCanceledException();
                        base0 += IsoDirBytes(c, "MOVIE");
                    }
                    step = "putting the game's exe in";
                    if (exe != null) File.WriteAllBytes(Path.Combine(tn2, "__FF.EXE"), exe);
                    if (CdExeKind(File.ReadAllBytes(Path.Combine(tn2, "__FF.EXE")), tnp) != "known") throw new IOException("the copy's __FF.EXE isn't one Terra Nova Plus takes");
                    step = "writing TN.CFG and _TN.BAT";
                    File.WriteAllText(Path.Combine(tn2, "_TN.BAT"), CD_TN_BAT);
                    string cfg = Path.Combine(tn2, "TN.CFG");
                    byte[] c0 = File.ReadAllBytes(cfg), c1 = CdCfgBytes(c0);
                    if (Convert.ToBase64String(c1) != Convert.ToBase64String(c0)) { File.WriteAllBytes(cfg, c1); Log("CD copy: the copy's TN.CFG set to C:\\TNOVA, D: and install_level 2"); }
                    done = 0;
                    if (!CdCopyDosbox(dexe, Path.Combine(part, "_DOSBOX"), ref done, go("copying your DOSBox Staging", 4, 4))) throw new OperationCanceledException();
                    step = "finishing";
                    if (cancel) throw new OperationCanceledException();
                    if (Directory.Exists(final)) Directory.Delete(final);   // (an empty folder picked: TargetOk)
                    Directory.Move(part, final);
                }
                catch (OperationCanceledException) { fail = ""; }
                catch (Exception e) { fail = Sentence("Stopped while " + step + ": " + e.Message.TrimEnd('.')); Log("CD copy: " + e); }
                if (fail != null)
                    try { if (Directory.Exists(part)) Directory.Delete(part, true); }
                    catch (Exception e) { Log("CD copy: " + part + " not removed: " + e.Message); }
                Log("CD copy: " + (fail == null ? "ready in " + final : fail == "" ? "cancelled, nothing kept" : fail));
                BeginInvoke((Action)delegate {
                    working = false;
                    if (fail == null)
                    {
                        cdLastFolder = cdLastTarget = null;   // (that one is done: the next starts from a new place)
                        if (!Installs().Exists(x => string.Equals(x, final, StringComparison.OrdinalIgnoreCase)))
                            Set("game_dirs", (Cfg("game_dirs") + "|" + final).Trim('|'));
                        Set("game_dir", final); SaveCfg(); ShowGame(); FillMissions(); RefreshUi();
                        FailHide();
                        ShowPage(0);
                        Status("Your CD copy is ready: click PLAY.", CGreen);
                        DialogResult = DialogResult.OK;
                        Close();
                        return;
                    }
                    note = fail == "" ? "Cancelled: nothing was kept" : fail; noteInk = fail == "" ? CAmber : CRed;
                    ShowAll();
                });
            }) { IsBackground = true }.Start();
        }
    }
}

// ====================================================================================================================
// RELEASE CHANNELS (since 2.7.1). This region is the same text in every launcher from 2.7.1 on; only the "host glue"
// region after it differs (where the window puts the switch, the badge, the label). The manifest and how to publish:
// docs/release-manifest.md.
//  - release.json (branch "release" of this repo) names, for each channel (stable, beta), the version, the exact
//    commits of Uplink and of Terra Nova Plus (solo and co-op builds) with the SHA-256 of their files, the launcher's
//    version and the oldest launcher that may install it, the changelog, the beta's invitation.
//  - Beta updates (Settings > Updates, off unless switched on): the newer of beta and stable; no beta: stable.
//  - Everything is downloaded into components\updates and checked against those hashes, and only then swapped in;
//    what it replaced is kept in components\previous (Tools > Roll back), the settings of each version in
//    components\settings. Nothing is replaced while anything runs from components\, nothing at all with
//    no_update.txt beside the exe, and two launchers never update the same folder at once (components\updates\
//    update.lock).
//  - Offline, GitHub down or rate-limited, a bad download, a failed build: the installed version stays and plays.
//  - Checks only: TN_UPLINK_TEST_SERVER=http://127.0.0.1:PORT sends every GitHub request to a local fake GitHub
//    (tools/release/fake_github.py); any other value, or one that is not a loopback address, is ignored.
// ====================================================================================================================
static partial class Uplink
{
    const string REL_URL = "https://raw.githubusercontent.com/" + UPLINK_REPO + "/release/release.json";
    const string REL_HOSTS = "https://codeload.github.com/skw-1337/ https://github.com/skw-1337/ https://raw.githubusercontent.com/skw-1337/";
    static readonly Color UOrange = Color.FromArgb(232, 134, 42), UInk = Color.FromArgb(21, 20, 15), UEdge = Color.FromArgb(42, 74, 68);
    static string UpdDir { get { return Path.Combine(Comp, "updates"); } }
    static string PrevDir { get { return Path.Combine(Comp, "previous"); } }
    static string SetDir { get { return Path.Combine(Comp, "settings"); } }
    static Dictionary<string, object> rel;                    // this pass's release.json (null: not read)
    static int relCode;                                       // 0: read, 404: not published yet, -1: not reachable / not valid
    static string relError = "";
    static RelChan relStable, relBeta, relTarget;
    static volatile bool updAuto;                             // the player has just asked for it: no question
    static bool updNoticed;

    // ---- versions: 2.7.1, 2.8.0-beta.1 (semver: a pre-release comes before its release, beta.2 after beta.1)
    class SemVer : IComparable<SemVer>
    {
        public int Major, Minor, Patch;
        public string[] Pre;
        public static SemVer Parse(string v)
        {
            if (v == null) return null;
            Match m = Regex.Match(v.Trim(), @"^v?(\d{1,6})\.(\d{1,6})(?:\.(\d{1,6}))?(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z.-]+)?$");
            if (!m.Success) return null;
            return new SemVer { Major = int.Parse(m.Groups[1].Value), Minor = int.Parse(m.Groups[2].Value),
                Patch = m.Groups[3].Success ? int.Parse(m.Groups[3].Value) : 0, Pre = m.Groups[4].Success ? m.Groups[4].Value.Split('.') : new string[0] };
        }
        public bool IsPre { get { return Pre.Length > 0; } }
        public string Line { get { return Major + "." + Minor; } }                                        // "2.8"
        public string Short { get { return (Patch == 0 ? Line : Line + "." + Patch) + (IsPre ? " " + Pre[0] : ""); } }    // "2.8 beta", "2.7.1"
        public string Full { get { return (Patch == 0 ? Line : Line + "." + Patch) + (IsPre ? " " + string.Join(" ", Pre) : ""); } }   // "2.8 beta 1"
        public int CompareTo(SemVer o)
        {
            int c = Major.CompareTo(o.Major);
            if (c == 0) c = Minor.CompareTo(o.Minor);
            if (c == 0) c = Patch.CompareTo(o.Patch);
            if (c != 0) return Math.Sign(c);
            if (Pre.Length == 0 || o.Pre.Length == 0) return o.Pre.Length.CompareTo(Pre.Length) > 0 ? 1 : o.Pre.Length == Pre.Length ? 0 : -1;
            for (int i = 0; i < Math.Min(Pre.Length, o.Pre.Length); i++)
            {
                long a, b;
                bool na = Regex.IsMatch(Pre[i], "^[0-9]{1,15}$") && long.TryParse(Pre[i], out a), nb = Regex.IsMatch(o.Pre[i], "^[0-9]{1,15}$") && long.TryParse(o.Pre[i], out b);
                if (na && nb) c = long.Parse(Pre[i]).CompareTo(long.Parse(o.Pre[i]));
                else c = na ? -1 : nb ? 1 : string.CompareOrdinal(Pre[i], o.Pre[i]);
                if (c != 0) return Math.Sign(c);
            }
            return Math.Sign(Pre.Length.CompareTo(o.Pre.Length));
        }
    }
    static int VerCmp(string a, string b)
    {
        SemVer x = SemVer.Parse(a), y = SemVer.Parse(b);
        if (x == null || y == null) return x == null ? (y == null ? 0 : -1) : 1;
        return x.CompareTo(y);
    }
    static string VerShort(string v) { SemVer s = SemVer.Parse(v); return s == null ? v : s.Short; }
    static string VerFull(string v) { SemVer s = SemVer.Parse(v); return s == null ? v : s.Full; }
    // the version of Uplink's files here (what the last install from a release said; before any: this launcher's)
    static string Installed { get { string v = Cfg("upd_version"); return SemVer.Parse(v) != null ? v : VERSION; } }

    // ---- a small JSON reader (the launcher is built by Windows' own C# compiler with a fixed list of references, no
    // JSON library): objects -> Dictionary, arrays -> List, strings, numbers (double), true / false, null
    class UJson
    {
        string s; int i;
        public static object Parse(string text)
        {
            UJson j = new UJson { s = text, i = 0 };
            object v = j.Value();
            j.Ws();
            if (j.i != j.s.Length) throw new FormatException("JSON: text after the end, at " + j.i);
            return v;
        }
        void Ws() { while (i < s.Length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n' || s[i] == '\uFEFF')) i++; }
        char Peek() { Ws(); if (i >= s.Length) throw new FormatException("JSON: unexpected end"); return s[i]; }
        void Expect(char c) { if (Peek() != c) throw new FormatException("JSON: '" + c + "' expected at " + i); i++; }
        object Value()
        {
            char c = Peek();
            if (c == '{')
            {
                i++;
                Dictionary<string, object> d = new Dictionary<string, object>();
                if (Peek() == '}') { i++; return d; }
                while (true)
                {
                    string k = Str(); Expect(':'); d[k] = Value();
                    if (Peek() == ',') { i++; continue; }
                    Expect('}'); return d;
                }
            }
            if (c == '[')
            {
                i++;
                List<object> l = new List<object>();
                if (Peek() == ']') { i++; return l; }
                while (true)
                {
                    l.Add(Value());
                    if (Peek() == ',') { i++; continue; }
                    Expect(']'); return l;
                }
            }
            if (c == '"') return Str();
            foreach (string w in new[] { "true", "false", "null" })
                if (string.CompareOrdinal(s, i, w, 0, w.Length) == 0) { i += w.Length; return w == "null" ? null : (object)(w == "true"); }
            int st = i;
            while (i < s.Length && "+-0123456789.eE".IndexOf(s[i]) >= 0) i++;
            if (st == i) throw new FormatException("JSON: unexpected '" + c + "' at " + i);
            return double.Parse(s.Substring(st, i - st), NumberStyles.Float, CultureInfo.InvariantCulture);
        }
        string Str()
        {
            Expect('"');
            StringBuilder b = new StringBuilder();
            while (true)
            {
                if (i >= s.Length) throw new FormatException("JSON: unfinished string");
                char c = s[i++];
                if (c == '"') return b.ToString();
                if (c != '\\') { b.Append(c); continue; }
                char e = s[i++];
                switch (e)
                {
                    case 'n': b.Append('\n'); break;
                    case 't': b.Append('\t'); break;
                    case 'r': b.Append('\r'); break;
                    case 'b': b.Append('\b'); break;
                    case 'f': b.Append('\f'); break;
                    case 'u': b.Append((char)Convert.ToInt32(s.Substring(i, 4), 16)); i += 4; break;
                    default: b.Append(e); break;
                }
            }
        }
    }
    static object JGet(object o, string k) { Dictionary<string, object> d = o as Dictionary<string, object>; object v; return d != null && d.TryGetValue(k, out v) ? v : null; }
    static string JStr(object o, string k) { return JGet(o, k) as string; }

    // ---- what a channel of release.json says
    class RelPart { public string Ref, Url, Tree, Version; public Dictionary<string, string> Files; }
    class RelChan
    {
        public string Name, Version, Launcher, MinLauncher, Title, Subtitle;
        public SemVer V;
        public RelPart Uplink, Tnp, TnpCoop;
        public List<KeyValuePair<string, List<string>>> Changes = new List<KeyValuePair<string, List<string>>>();
        public List<string[]> Pictures = new List<string[]>();      // url, sha256, caption
    }
    static bool OurUrl(string u)
    {
        if (u == null) return false;
        foreach (string h in REL_HOSTS.Split(' ')) if (u.StartsWith(h, StringComparison.Ordinal)) return true;
        return false;
    }
    static RelPart RelPartOf(object o, string repo)
    {
        if (o == null) return null;
        RelPart p = new RelPart { Ref = JStr(o, "ref"), Tree = JStr(o, "tree_sha256"), Version = JStr(o, "version"), Url = JStr(o, "url") };
        if (p.Ref == null || !Regex.IsMatch(p.Ref, "^[0-9a-f]{40}$") || p.Tree == null || !Regex.IsMatch(p.Tree, "^[0-9a-f]{64}$")) return null;
        if (p.Url == null) p.Url = "https://codeload.github.com/" + repo + "/zip/" + p.Ref;
        if (!OurUrl(p.Url)) return null;                       // (only this project's GitHub, only https)
        Dictionary<string, object> f = JGet(o, "files") as Dictionary<string, object>;
        if (f != null)
        {
            p.Files = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (KeyValuePair<string, object> kv in f) { string h = kv.Value as string; if (h != null && Regex.IsMatch(h, "^[0-9a-f]{64}$")) p.Files[kv.Key] = h; }
        }
        return p;
    }
    static RelChan RelChannel(string name)
    {
        object c = JGet(JGet(rel, "channels"), name);
        if (c == null) return null;
        RelChan r = new RelChan { Name = name, Version = JStr(c, "version"), Launcher = JStr(c, "launcher"), MinLauncher = JStr(c, "min_launcher") };
        r.V = SemVer.Parse(r.Version);
        r.Uplink = RelPartOf(JGet(c, "uplink"), UPLINK_REPO);
        r.Tnp = RelPartOf(JGet(c, "tnplus"), TNPLUS_REPO);
        r.TnpCoop = RelPartOf(JGet(c, "tnplus_coop"), TNPLUS_REPO);
        if (r.V == null || r.Uplink == null || r.Tnp == null || r.TnpCoop == null || SemVer.Parse(r.Launcher) == null || (r.MinLauncher != null && SemVer.Parse(r.MinLauncher) == null))
        { Log("release.json: channel " + name + " left out (incomplete or not valid)"); return null; }
        List<object> cl = JGet(c, "changelog") as List<object>;
        if (cl != null)
            foreach (object sec in cl)
            {
                List<string> items = new List<string>();
                List<object> il = JGet(sec, "items") as List<object>;
                if (il != null) foreach (object it in il) if (it is string) items.Add((string)it);
                if (JStr(sec, "section") != null && items.Count > 0) r.Changes.Add(new KeyValuePair<string, List<string>>(JStr(sec, "section"), items));
            }
        object inv = JGet(c, "invitation");
        r.Title = JStr(inv, "title");
        r.Subtitle = JStr(inv, "subtitle");
        List<object> pics = JGet(inv, "images") as List<object>;
        if (pics != null)
            foreach (object p in pics)
            {
                string u = JStr(p, "url"), h = JStr(p, "sha256");
                if (OurUrl(u) && h != null && Regex.IsMatch(h, "^[0-9a-f]{64}$")) r.Pictures.Add(new[] { u, h, JStr(p, "caption") ?? "" });
            }
        return r;
    }

    // release.json read now (each check, each install pass); then the channel this folder follows
    static bool RelLoad()
    {
        rel = null; relStable = relBeta = relTarget = null;
        if (NoUpdate) { relCode = -1; relError = "updates are off here (no_update.txt)"; return false; }
        try
        {
            byte[] b = UFetch(REL_URL, null, 15000, false, 1 << 20);
            rel = UJson.Parse(Encoding.UTF8.GetString(b)) as Dictionary<string, object>;
            if (rel == null || !(JGet(rel, "schema") is double)) throw new FormatException("not a release manifest");
            relCode = 0;
        }
        catch (UpdNetError e) { relCode = e.Code == 404 ? 404 : -1; relError = e.Message; rel = null; Log("release.json: " + e.Message); return false; }
        catch (Exception e) { relCode = -1; relError = "release.json not valid"; rel = null; Log("release.json: " + e.Message); return false; }
        relStable = RelChannel("stable");
        relBeta = RelChannel("beta");
        bool beta = Cfg("beta_updates") == "1";
        relTarget = relStable;
        if (beta && relBeta != null && (relStable == null || relBeta.V.CompareTo(relStable.V) > 0)) relTarget = relBeta;
        Log("release.json: stable " + (relStable != null ? relStable.Version : "-") + ", beta " + (relBeta != null ? relBeta.Version : "-") +
            ", followed: " + (relTarget != null ? relTarget.Name + " " + relTarget.Version : "none") + ", installed " + Installed);
        return true;
    }

    // what is installed, as a channel (a version rolled back from is not put back by itself: this one is kept)
    static RelChan RelInstalled()
    {
        RelChan r = new RelChan { Name = Cfg("upd_channel"), Version = Installed, Launcher = VERSION };
        r.V = SemVer.Parse(r.Version);
        r.Uplink = new RelPart { Ref = Cfg("uplink_sha") };
        if (Cfg("upd_tnplus_ref") != "") r.Tnp = new RelPart { Ref = Cfg("upd_tnplus_ref"), Tree = Cfg("upd_tnplus_tree"), Url = "https://codeload.github.com/" + TNPLUS_REPO + "/zip/" + Cfg("upd_tnplus_ref") };
        if (Cfg("upd_tnplus_coop_ref") != "") r.TnpCoop = new RelPart { Ref = Cfg("upd_tnplus_coop_ref"), Tree = Cfg("upd_tnplus_coop_tree"), Url = "https://codeload.github.com/" + TNPLUS_REPO + "/zip/" + Cfg("upd_tnplus_coop_ref") };
        return r;
    }

    // ---- the network: every GitHub address through Net (the checks' fake GitHub), timeouts on the tick counter
    static string TestServer
    {
        get
        {
            string t = Environment.GetEnvironmentVariable("TN_UPLINK_TEST_SERVER");
            return t != null && Regex.IsMatch(t, @"^http://(127\.0\.0\.1|localhost):\d{2,5}/?$") ? t.TrimEnd('/') : null;
        }
    }
    static string Net(string url)
    {
        string t = TestServer;
        if (t == null || url == null) return url;
        foreach (string[] p in new[] { new[] { "https://raw.githubusercontent.com/", "/raw/" }, new[] { "https://codeload.github.com/", "/codeload/" },
            new[] { "https://api.github.com/", "/api/" }, new[] { "https://github.com/", "/gh/" }, new[] { "https://www.python.org/", "/py/" },
            new[] { "https://pypi.org/", "/pypi/" }, new[] { "https://files.pythonhosted.org/", "/pyfiles/" } })
            if (url.StartsWith(p[0], StringComparison.Ordinal)) return t + p[1] + url.Substring(p[0].Length);
        return url;
    }
    class UpdNetError : Exception { public int Code; public UpdNetError(string m, int code) : base(m) { Code = code; } }
    class UpdFail : Exception { public string Why; public UpdFail(string why, string m) : base(m) { Why = why; } }
    static bool DiskFull(Exception e) { int h = e.HResult & 0xFFFF; return e is IOException && (h == 0x70 || h == 0x27); }
    static string DiskText() { return "Not enough free disk space to update Uplink (" + Root + "). Nothing was changed: the installed version still plays."; }
    static string ReadOnlyText()
    {
        return "Uplink can't update itself in this folder: it is read-only for you (" + Root + "). Nothing was changed and the installed " +
            "version still plays. To get updates, move the Terra Nova Uplink folder to one of yours (Documents, for example).";
    }

    // one GET: the body, or (to != null) a file, written as .part and renamed once whole. 403 / 429: GitHub's limit
    static byte[] UFetch(string url, string to, int ms, bool progress, long max)
    {
        string u = Net(url);
        Log("get " + u);
        string part = to != null ? to + ".part" : null;
        try
        {
            HttpWebRequest rq = (HttpWebRequest)WebRequest.Create(u);
            rq.UserAgent = TITLE + "/" + VERSION;
            rq.Timeout = ms; rq.ReadWriteTimeout = ms;
            rq.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
            Stopwatch sw = Stopwatch.StartNew();
            using (HttpWebResponse rs = (HttpWebResponse)rq.GetResponse())
            using (Stream s = rs.GetResponseStream())
            using (Stream f = part != null ? (Stream)File.Create(part) : new MemoryStream())
            {
                long total = rs.ContentLength, got = 0;
                byte[] buf = new byte[1 << 16];
                int n, last = -1;
                while ((n = s.Read(buf, 0, buf.Length)) > 0)
                {
                    if (stopping) throw new UpdNetError("stopped", 0);
                    f.Write(buf, 0, n);
                    got += n;
                    if (got > max) throw new UpdNetError("too big", 0);
                    if (to == null && sw.ElapsedMilliseconds > ms * 2) throw new UpdNetError("no answer (too slow)", 0);
                    if (progress)
                    {
                        int pct = total > 0 ? (int)(got * 100 / total) : (int)(got / 1000000 % 100);
                        if (pct != last) { last = pct; UProgress(Math.Max(1, pct)); }
                    }
                }
                if (total > 0 && got != total) throw new UpdNetError("the download was cut (" + got + " of " + total + " bytes)", 0);
                if (to == null) return ((MemoryStream)f).ToArray();
            }
            if (File.Exists(to)) File.Delete(to);
            File.Move(part, to);
            return null;
        }
        catch (WebException e)
        {
            HttpWebResponse r = e.Response as HttpWebResponse;
            int code = r != null ? (int)r.StatusCode : 0;
            throw new UpdNetError(code == 403 || code == 429 ? "GitHub's limit for now (HTTP " + code + ")" : code != 0 ? "HTTP " + code :
                e.Status == WebExceptionStatus.Timeout ? "no answer (timeout)" : e.Message, code);
        }
        catch (IOException e) { if (DiskFull(e)) throw new UpdFail("disk", DiskText()); throw new UpdNetError(e.Message, 0); }
        finally { if (progress) UProgress(0); if (part != null) try { if (File.Exists(part)) File.Delete(part); } catch { } }
    }
    // a download's progress: the bar at the foot of the page; the update's background download: its button
    static void UProgress(int pct)
    {
        if (!updQuiet) { Progress(pct); return; }
        if (pct > 0) updPrepPct = pct;
        if (updPrepWaited) Progress(pct);
        UpdNowUi();
    }

    // ---- files
    static string Sha256File(string f)
    {
        using (System.Security.Cryptography.SHA256 h = System.Security.Cryptography.SHA256.Create())
        using (FileStream s = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.Read)) return Hex(h.ComputeHash(s));
    }
    static string Hex(byte[] b) { StringBuilder sb = new StringBuilder(b.Length * 2); foreach (byte x in b) sb.Append(x.ToString("x2")); return sb.ToString(); }
    // what Godot and Python make by themselves, and our own list, are not the release's files
    static bool TreeSkip(string r) { return r.StartsWith(".godot/") || r.StartsWith("__pycache__/") || r.Contains("/__pycache__/") || r == ".release-files"; }
    // a folder's files, "relative/path" -> SHA-256, in ordinal order (as release.json's tree_sha256 is made)
    static SortedDictionary<string, string> TreeFiles(string dir)
    {
        SortedDictionary<string, string> d = new SortedDictionary<string, string>(StringComparer.Ordinal);
        string root = Path.GetFullPath(dir).TrimEnd('\\') + "\\";
        foreach (string f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories))
        {
            string r = Path.GetFullPath(f).Substring(root.Length).Replace('\\', '/');
            if (!TreeSkip(r)) d[r] = Sha256File(f);
        }
        return d;
    }
    // the tree's SHA-256: of the lines "<sha256 of the file> <path>\n", in that order
    static string TreeDigest(SortedDictionary<string, string> files)
    {
        StringBuilder sb = new StringBuilder();
        foreach (KeyValuePair<string, string> kv in files) sb.Append(kv.Value).Append(' ').Append(kv.Key).Append('\n');
        using (System.Security.Cryptography.SHA256 h = System.Security.Cryptography.SHA256.Create()) return Hex(h.ComputeHash(Encoding.UTF8.GetBytes(sb.ToString())));
    }
    static void UDel(string dir)
    {
        if (!Directory.Exists(dir)) return;
        foreach (string f in Directory.GetFiles(dir, "*", SearchOption.AllDirectories)) try { File.SetAttributes(f, FileAttributes.Normal); } catch { }
        Directory.Delete(dir, true);
    }
    static void UDelFile(string f) { if (File.Exists(f)) { File.SetAttributes(f, FileAttributes.Normal); File.Delete(f); } }
    static string URead(string f) { try { return File.Exists(f) ? File.ReadAllText(f).Trim() : ""; } catch { return ""; } }
    static Dictionary<string, string> UReadIni(string f)
    {
        if (!File.Exists(f)) return null;
        Dictionary<string, string> d = new Dictionary<string, string>();
        foreach (string l in File.ReadAllLines(f)) { int e = l.IndexOf('='); if (e > 0 && !l.StartsWith(";")) d[l.Substring(0, e).Trim()] = l.Substring(e + 1).Trim(); }
        return d;
    }
    static string USafe(string v) { return Regex.Replace(v ?? "", "[^0-9A-Za-z.+-]", "_"); }
    // a rename recorded, so that a step that fails puts everything back as it was (UUndo)
    static void URen(List<string[]> done, string from, string to)
    {
        if (Directory.Exists(from)) Directory.Move(from, to); else File.Move(from, to);
        done.Add(new[] { from, to });
    }
    static void UUndo(List<string[]> done)
    {
        for (int i = done.Count - 1; i >= 0; i--)
            try { if (Directory.Exists(done[i][1])) Directory.Move(done[i][1], done[i][0]); else File.Move(done[i][1], done[i][0]); }
            catch (Exception e) { Log("undo " + done[i][1] + ": " + e.Message); }
        done.Clear();
    }
    // a program run hidden, its output kept: the exit code (-1: too long, -2: could not be started at all)
    static int UExec(string exe, string args, string dir, int ms, out string output)
    {
        Log("> " + Path.GetFileName(exe) + " " + args);
        StringBuilder sb = new StringBuilder();
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo(exe, args) { WorkingDirectory = dir, UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardOutput = true, RedirectStandardError = true };
            using (Process p = Process.Start(psi))
            {
                p.OutputDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
                p.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
                p.BeginOutputReadLine();
                p.BeginErrorReadLine();
                if (!p.WaitForExit(ms)) { try { p.Kill(); } catch { } output = "it took too long"; return -1; }
                p.WaitForExit();
                lock (sb) output = sb.ToString();
                return p.ExitCode;
            }
        }
        catch (Exception e) { output = e.Message; return -2; }
    }
    static string FirstError(string log)
    {
        foreach (string l in (log ?? "").Split('\n')) if (l.Contains("error")) return l.Trim();
        return (log ?? "").Trim().Split('\n')[0].Trim();
    }

    // ---- safety checks before anything is downloaded or replaced
    static FileStream updLock;
    static bool UpdTakeLock(int waitMs)
    {
        Stopwatch sw = Stopwatch.StartNew();
        Directory.CreateDirectory(UpdDir);
        while (true)
        {
            try { updLock = new FileStream(Path.Combine(UpdDir, "update.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None); return true; }
            catch (IOException) { if (sw.ElapsedMilliseconds >= waitMs) return false; Thread.Sleep(250); }
        }
    }
    static void UpdReleaseLock() { if (updLock != null) { try { updLock.Dispose(); } catch { } updLock = null; } }
    // a program running from components\ (Uplink's Godot, the bridge's Python, TN+, its DOSBox): its name
    static string UpdInUse()
    {
        int me = Process.GetCurrentProcess().Id;
        string comp = Path.GetFullPath(Comp).TrimEnd('\\') + "\\", upd = Path.GetFullPath(UpdDir) + "\\";
        try
        {
            using (System.Management.ManagementObjectSearcher s = new System.Management.ManagementObjectSearcher("SELECT ProcessId, Name, ExecutablePath, CommandLine FROM Win32_Process"))
                foreach (System.Management.ManagementObject o in s.Get())
                {
                    if (Convert.ToInt32(o["ProcessId"]) == me) continue;
                    string t = (o["ExecutablePath"] as string ?? "") + " " + (o["CommandLine"] as string ?? "");
                    if (t.IndexOf(comp, StringComparison.OrdinalIgnoreCase) >= 0 && t.IndexOf(upd, StringComparison.OrdinalIgnoreCase) < 0) return o["Name"] as string ?? "a program";
                }
        }
        catch (Exception e) { Log("process list: " + e.Message); }
        return null;
    }
    static void UpdCanWrite(long need)
    {
        foreach (string d in new[] { Root, UpdDir })
            try { Directory.CreateDirectory(d); string p = Path.Combine(d, ".write-test"); File.WriteAllText(p, "x"); File.Delete(p); }
            catch (UnauthorizedAccessException) { throw new UpdFail("readonly", ReadOnlyText()); }
            catch (IOException e) { if (DiskFull(e)) throw new UpdFail("disk", DiskText()); throw; }
        try
        {
            DriveInfo di = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(Root)));
            long free = di.AvailableFreeSpace;
            string force = TestServer != null ? Environment.GetEnvironmentVariable("TN_UPLINK_TEST_FREE") : null;   // (checks: a full disk)
            if (force != null) long.TryParse(force, out free);
            if (free < need) throw new UpdFail("disk", DiskText());
        }
        catch (ArgumentException) { }                         // (a network path: not known)
    }
    static void UpdLast(string s) { Set("upd_last", s); SaveCfg(); Log("update: " + s); }
    static void UpdNoticeOnce(string s, Color c) { if (updNoticed) { Log(s); return; } updNoticed = true; Status(s, c); }

    // ---- the install pass's first step (Install). 0: no release.json published yet, nothing installed from one:
    // the branches' heads as 2.7 did. 1: done here (installed, nothing to do, or not possible now: what is installed plays)
    static int UpdInstall(Mode mode)
    {
        if (NoUpdate) return 0;
        UpdPrepWait();                                        // (the update's background download: its files are this pass's)
        bool have = File.Exists(Path.Combine(UplinkDir, "project.godot"));
        bool resume = Cfg("upd_resume") != "";
        if (!RelLoad())
        {
            if (relCode == 404 && Cfg("upd_channel") == "") return 0;
            if (!have) { if (Cfg("upd_channel") == "") return 0; throw new Exception("Uplink isn't installed and the update can't be checked (" + relError + ")"); }
            UpdLast((relCode == 404 ? "norelease " : "offline ") + relError);
            UpdNoticeOnce("Couldn't check for updates (" + relError + "): playing the installed version.", CDim);
            UpdLabel("Couldn't check for updates (" + relError + ")", CDim);
            UpdTnpMissing(mode);
            return 1;
        }
        RelChan t = relTarget;
        if (t == null) { UpdLast("nochannel"); if (!have) throw new Exception("release.json has no channel to install"); return 1; }
        if (have && Cfg("upd_skip") != "" && Cfg("upd_skip") == t.Version && !resume)
        {
            UpdLast("skip " + t.Version);
            UpdNoticeOnce("Uplink " + t.V.Short + " is skipped (you rolled back): Tools > Check for updates installs it.", CDim);
            t = RelInstalled();
        }
        bool locked;
        try { locked = UpdTakeLock(resume ? 20000 : 0); }
        catch (Exception e)
        {                                                     // (components\updates can't even be made: a read-only folder)
            if (!have) throw;
            UpdLast("failed readonly");
            Log("update lock: " + e.Message);
            Status(e is UnauthorizedAccessException ? ReadOnlyText() : "The update couldn't start (" + e.Message + "): the installed version still plays.", CRed);
            UpdLabel("Update not installed: read-only folder", CRed);
            return 1;
        }
        if (!locked)
        {
            UpdLast("locked");
            UpdNoticeOnce("Another Uplink launcher is updating this folder: playing the installed version.", CAmber);
            if (!have) throw new Exception("another Uplink launcher is installing this folder");
            return 1;
        }
        try { UpdApply(t, mode, updAuto || resume || form == null); }
        catch (UpdFail e)
        {
            UpdLast("failed " + e.Why);
            Status(e.Message, CRed);
            UpdLabel("Update not installed: " + (e.Why == "readonly" ? "read-only folder" : e.Why == "disk" ? "disk full" : "see the log"), CRed);
            if (!have) throw new Exception(e.Message);
        }
        catch (UpdNetError e)
        {
            UpdLast("netfail " + e.Message);
            UpdNoticeOnce("Couldn't download the update (" + e.Message + "): playing the installed version. It will be tried again next time.", CAmber);
            if (!have) throw new Exception("the download failed (" + e.Message + ")");
        }
        catch (UnauthorizedAccessException) { UpdLast("failed readonly"); Status(ReadOnlyText(), CRed); if (!have) throw; }
        catch (Exception e)
        {                                                     // (anything else: never in the way of PLAY when something is installed)
            if (!have) throw;
            UpdLast("failed other");
            Log(e.ToString());
            Status("The update couldn't be installed (" + (DiskFull(e) ? "disk full" : e.Message) + "): the installed version still plays.", CRed);
        }
        finally
        {
            if (Cfg("upd_last").StartsWith("failed") || Cfg("upd_last").StartsWith("netfail")) UpdCleanStage();
            UpdReleaseLock();
            if (Cfg("upd_resume") != "") { Set("upd_resume", ""); SaveCfg(); }
            Progress(0);
        }
        return 1;
    }

    // after a failed update: nothing of it left in components\updates (a staged tree is kept only for a launcher restart)
    static void UpdCleanStage()
    {
        if (!Directory.Exists(UpdDir)) return;
        foreach (string d in Directory.GetDirectories(UpdDir))
            if (Path.GetFileName(d).StartsWith("s-") || Path.GetFileName(d) == "launcher")
                try { UDel(d); } catch (Exception e) { Log("clean-up of " + d + ": " + e.Message); }
        foreach (string f in Directory.GetFiles(UpdDir))
            if (f.EndsWith(".exe") || f.EndsWith(".zip") || f.EndsWith(".part"))
                try { UDelFile(f); } catch (Exception e) { Log("clean-up of " + f + ": " + e.Message); }
    }

    // offline: the TN+ this mode needs must at least be there
    static void UpdTnpMissing(Mode mode)
    {
        if (mode == Mode.Play && !File.Exists(TnpExe)) throw new Exception("Terra Nova Plus isn't installed yet and the update can't be checked (" + relError + ")");
        if (mode == Mode.Host && !File.Exists(TnpCoopExe)) throw new Exception("Terra Nova Plus's co-op build isn't installed yet and the update can't be checked (" + relError + ")");
    }

    // ---- bring this folder to channel t. The launcher first when it changes (built from t's sources, tested, swapped
    // in, restarted: the new one does the rest); then Uplink's files and the TN+ builds, all staged and checked
    // before the first one is replaced, undone together if one swap fails. auto: no question (asked for just now)
    static void UpdApply(RelChan t, Mode mode, bool auto)
    {
        SemVer me = SemVer.Parse(VERSION), lv = SemVer.Parse(t.Launcher), minv = SemVer.Parse(t.MinLauncher);
        bool have = File.Exists(Path.Combine(UplinkDir, "project.godot"));
        bool game = !have || Cfg("uplink_sha") != t.Uplink.Ref;
        if (minv != null && me != null && minv.CompareTo(me) > 0 && lv.CompareTo(minv) < 0)
            throw new UpdFail("manifest", "release.json is not consistent (launcher " + t.Launcher + " below its minimum " + t.MinLauncher + "): nothing was changed.");
        // a newer launcher always; an older one only with the files it came with (going back to stable, a roll back)
        bool launcher = me == null || lv.CompareTo(me) > 0 || (lv.CompareTo(me) < 0 && game);
        List<string> kinds = new List<string>();
        foreach (string k in new[] { "tnplus", "tnplus_coop" })
        {
            RelPart p = k == "tnplus" ? t.Tnp : t.TnpCoop;
            string exe = k == "tnplus" ? TnpExe : TnpCoopExe;
            bool need = (k == "tnplus" ? mode == Mode.Play : mode == Mode.Host) || File.Exists(exe);
            if (!need) continue;
            if (p == null || p.Tree == null || p.Tree == "") { if (!File.Exists(exe)) BuildTnp(k == "tnplus_coop"); continue; }   // (no release commit known: as before)
            if (!File.Exists(exe) || Cfg(k + "_sha") != p.Ref) kinds.Add(k);
        }
        if (!game && !launcher && kinds.Count == 0)
        {
            if (Cfg("upd_version") != t.Version && t.Uplink.Tree != null) UpdRecord(t);    // (installed by the branches' heads: the same files)
            UpdLast("uptodate " + t.Version);
            return;
        }
        string by = UpdInUse();
        if (by != null)
        {
            UpdLast("deferred " + t.Version + " " + by);
            UpdNoticeOnce("Uplink " + VerShort(t.Version) + " is ready to install: it will be the next time you press PLAY with nothing running (" + by + " runs now).", CAmber);
            UpdLabel("Uplink " + VerShort(t.Version) + " ready: installed at the next start", CAmber);
            return;
        }
        UpdCanWrite(200L << 20);
        string tree = game || launcher ? StageTree(t.Uplink, "Uplink " + VerShort(t.Version)) : null;
        if (launcher)
        {
            string exe = UpdBuildLauncher(tree, t.Launcher);
            if (!auto && !Ask("Uplink " + VerShort(t.Version) + " comes with a new launcher. Restart now to install it?\n\n(No: you play the installed version this time.)"))
            { UpdLast("put off " + t.Version); return; }
            PrevBegin(t.Version);
            Set("upd_resume", t.Version);
            SaveCfg();
            UpdSwapLauncher(exe);                             // (does not come back)
            return;
        }
        // the TN+ builds, in components\updates: nothing replaced yet
        Dictionary<string, string> built = new Dictionary<string, string>();
        foreach (string k in kinds) built[k] = UpdBuildTnp(k == "tnplus" ? t.Tnp : t.TnpCoop, k);
        string from = Installed;
        bool back = have && VerCmp(t.Version, from) < 0;
        List<string> kept = new List<string>();
        List<string[]> done = new List<string[]>();
        if (game && have) { PrevBegin(t.Version); SettingsSave(from); }
        try
        {
            if (game)
            {
                StringBuilder list = new StringBuilder();
                foreach (KeyValuePair<string, string> kv in TreeFiles(tree)) list.Append(kv.Value).Append(' ').Append(kv.Key).Append('\n');
                if (have) kept = UpdKeepUserFiles(UplinkDir, tree);
                File.WriteAllText(Path.Combine(tree, ".release-files"), list.ToString());
                if (have)
                {
                    string pu = Path.Combine(PrevDir, "uplink");
                    UDel(pu);
                    URen(done, UplinkDir, pu);
                }
                else UDel(UplinkDir);                         // (what an Uninstall cut by a held file left of it)
                URen(done, tree, UplinkDir);
            }
            foreach (KeyValuePair<string, string> kv in built)
            {
                string dir = kv.Key == "tnplus" ? TnpDir : TnpCoopDir, exe = Path.Combine(dir, "TNPlus.exe");
                Directory.CreateDirectory(dir);
                if (File.Exists(exe))
                {
                    string slot = game && have ? Path.Combine(PrevDir, kv.Key, "TNPlus.exe") : exe + ".old";
                    Directory.CreateDirectory(Path.GetDirectoryName(slot));
                    UDelFile(slot);
                    URen(done, exe, slot);
                }
                URen(done, kv.Value, exe);
            }
        }
        catch (Exception e)
        {
            UUndo(done);
            if (DiskFull(e)) throw new UpdFail("disk", DiskText());
            if (e is UnauthorizedAccessException) throw new UpdFail("readonly", ReadOnlyText());
            throw new UpdFail("swap", "Uplink " + VerShort(t.Version) + " couldn't be put in place (" + e.Message + "): the installed version is unchanged and still plays.");
        }
        // done: what is installed now
        if (game || (Cfg("upd_version") != t.Version && t.Uplink.Tree != null)) UpdRecord(t);
        foreach (string k in built.Keys) { Set(k + "_sha", (k == "tnplus" ? t.Tnp : t.TnpCoop).Ref); UDelFile(Path.Combine(k == "tnplus" ? TnpDir : TnpCoopDir, "TNPlus.exe.old")); }
        SaveCfg();
        UpdLast("ok " + t.Version);
        try { foreach (string d in Directory.GetDirectories(UpdDir, "s-*")) UDel(d); } catch (Exception e) { Log("clean-up: " + e.Message); }
        if (kept.Count > 0)
            Status(kept.Count + " file" + (kept.Count > 1 ? "s" : "") + " you had changed in components\\uplink " + (kept.Count > 1 ? "were" : "was") +
                " kept beside the new one" + (kept.Count > 1 ? "s" : "") + " as .user-modified (" + kept[0] + (kept.Count > 1 ? ", ..." : "") + ").", CAmber);
        else if (game) Status("Uplink " + VerFull(t.Version) + " is installed.", CGreen);
        Ui(RefreshUi);
        if (back)
        {
            bool restored = SettingsRestore(t.Version);
            string say = restored
                ? "Your Uplink " + VerShort(t.Version) + " settings are back as you left them. What you changed in " + VerShort(from) + " is kept in components\\settings."
                : "Uplink " + VerShort(t.Version) + " keeps the settings you had in " + VerShort(from) + ": anything it doesn't know is left as it is.";
            UpdRestartWith(say);
        }
    }

    static void UpdRecord(RelChan t)
    {
        Set("uplink_sha", t.Uplink.Ref);
        Set("upd_version", t.Version);
        Set("upd_channel", t.Name);
        if (t.Tnp != null) { Set("upd_tnplus_ref", t.Tnp.Ref); Set("upd_tnplus_tree", t.Tnp.Tree); }
        if (t.TnpCoop != null) { Set("upd_tnplus_coop_ref", t.TnpCoop.Ref); Set("upd_tnplus_coop_tree", t.TnpCoop.Tree); }
        if (Cfg("upd_skip") != "" && VerCmp(t.Version, Cfg("upd_skip")) > 0) Set("upd_skip", "");
        SaveCfg();
    }

    // Uplink's files the player changed (their SHA-256 is not the installed release's): kept beside the new ones as
    // <name>.user-modified; files of the player's own (not the release's) come along. Gives the changed ones' paths
    static List<string> UpdKeepUserFiles(string live, string staged)
    {
        List<string> kept = new List<string>();
        Dictionary<string, string> was = null;
        string lf = Path.Combine(live, ".release-files");
        if (File.Exists(lf))
        {
            was = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (string l in File.ReadAllLines(lf)) if (l.Length > 66) was[l.Substring(65)] = l.Substring(0, 64);
        }
        else
            foreach (RelChan c in new[] { relStable, relBeta })
                if (c != null && c.Uplink.Ref == Cfg("uplink_sha") && c.Uplink.Files != null) was = c.Uplink.Files;
        if (was == null) { Log("no list of the installed files: files changed by hand can't be told apart (left with the old version)"); return kept; }
        foreach (KeyValuePair<string, string> kv in TreeFiles(live))
        {
            string src = Path.Combine(live, kv.Key.Replace('/', '\\')), dst = Path.Combine(staged, kv.Key.Replace('/', '\\'));
            string h;
            if (was.TryGetValue(kv.Key, out h))
            {
                if (h == kv.Value) continue;
                Directory.CreateDirectory(Path.GetDirectoryName(dst));
                File.Copy(src, dst + ".user-modified", true);
                kept.Add(kv.Key);
                Log("changed by hand, kept as " + kv.Key + ".user-modified");
            }
            else if (!File.Exists(dst)) { Directory.CreateDirectory(Path.GetDirectoryName(dst)); File.Copy(src, dst); }
        }
        return kept;
    }

    // a release's tree (Uplink, TN+'s sources): downloaded, unpacked and checked in components\updates, given back only
    // whole and matching release.json (one checked before a launcher restart is taken again, checked again)
    static string StageTree(RelPart p, string what)
    {
        string dir = Path.Combine(UpdDir, "s-" + p.Ref.Substring(0, 12)), zip = dir + ".zip", tmp = dir + ".x";   // (short: deep paths stay under 260)
        if (Directory.Exists(dir)) { if (TreeOk(dir, p)) return dir; UDel(dir); }
        if (!updQuiet) Status("Downloading " + what + "...", CAmber);
        UFetch(p.Url, zip, 30000, true, 2L << 30);
        UDel(tmp);
        try { UUnzip(zip, tmp); }
        catch (InvalidDataException) { UDel(tmp); throw new UpdFail("damaged", what + ": the download is damaged. Nothing was changed; it will be tried again next time."); }
        catch (PathTooLongException) { UDel(tmp); throw new UpdFail("path", what + " can't be unpacked here: the folder's path is too long (" + Root + "). Move the Terra Nova Uplink folder higher up (C:\\Games, for example). Nothing was changed."); }
        catch (IOException e) { UDel(tmp); if (DiskFull(e)) throw new UpdFail("disk", DiskText()); throw; }
        finally { try { File.Delete(zip); } catch { } }
        Directory.Move(tmp, dir);
        if (!TreeOk(dir, p))
        {
            UDel(dir);
            throw new UpdFail("hash", what + " as downloaded doesn't match the release (SHA-256): nothing was changed. It will be tried again next time.");
        }
        return dir;
    }
    // an archive as GitHub makes it, unpacked without its top folder ("terra-nova-uplink-<commit>/": 58 letters less)
    static void UUnzip(string zip, string dest)
    {
        Directory.CreateDirectory(dest);
        string full = Path.GetFullPath(dest).TrimEnd('\\') + "\\";
        using (ZipArchive a = ZipFile.OpenRead(zip))
        {
            string top = null;
            bool one = true;
            foreach (ZipArchiveEntry e in a.Entries)
            {
                int s = e.FullName.IndexOf('/');
                string t = s > 0 ? e.FullName.Substring(0, s + 1) : null;
                if (t == null || (top != null && t != top)) one = false;
                if (top == null) top = t;
            }
            foreach (ZipArchiveEntry e in a.Entries)
            {
                string n = one && top != null ? e.FullName.Substring(top.Length) : e.FullName;
                if (n == "") continue;
                string to = Path.GetFullPath(Path.Combine(dest, n.Replace('/', '\\')));
                if (!to.StartsWith(full, StringComparison.OrdinalIgnoreCase)) continue;            // (no way out of dest)
                if (n.EndsWith("/")) { Directory.CreateDirectory(to); continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(to));
                e.ExtractToFile(to, true);
            }
        }
    }
    static bool TreeOk(string dir, RelPart p)
    {
        string d = TreeDigest(TreeFiles(dir));
        if (d == p.Tree) return true;
        Log("tree " + Path.GetFileName(dir) + ": SHA-256 " + d + ", release.json " + p.Tree);
        return false;
    }

    // a new program just written: an antivirus that takes it away (or locks it) is told apart from a failed build
    static string AvText(string what)
    {
        return "Windows or an antivirus took " + what + " away just after it was built. Nothing was changed: the installed version still plays. " +
            "If your antivirus quarantined it, restore it or allow the Terra Nova Uplink folder, then Tools > Check for updates.";
    }
    static void UAvCheck(string exe, string what)
    {
        Thread.Sleep(1500);                                   // (the time an antivirus takes to look at a new program)
        try { using (FileStream f = new FileStream(exe, FileMode.Open, FileAccess.Read, FileShare.Read)) if (f.Length < 4096) throw new IOException("empty"); }
        catch (Exception e) { Log(what + ": " + e.Message); throw new UpdFail("antivirus", AvText(what)); }
    }

    // the Graphics page's previews as build.bat embeds them (previews\*.jpg as previews.<name>), "" without any
    static string PreviewRes(string dir)
    {
        string pv = Path.Combine(dir, "previews"), res = "";
        if (!Directory.Exists(pv)) return res;
        string[] fs = Directory.GetFiles(pv, "*.jpg");
        Array.Sort(fs, StringComparer.OrdinalIgnoreCase);
        foreach (string f in fs) res += "/resource:previews\\" + Path.GetFileName(f) + ",previews." + Path.GetFileName(f) + " ";
        return res;
    }
    // the launcher of t, from t's sources with its build.bat's line, tested (--selftest: it must start and say its version)
    static string UpdBuildLauncher(string tree, string want, string into = "launcher", bool quiet = false)
    {
        string dir = Path.Combine(tree, "launcher"), cs = Path.Combine(dir, "TerraNovaUplink.cs");
        Match v = File.Exists(cs) ? Regex.Match(File.ReadAllText(cs), "const string VERSION = \"([^\"]+)\"") : Match.Empty;
        if (!v.Success || v.Groups[1].Value != want) throw new UpdFail("manifest", "Uplink's launcher sources are not version " + want + ": nothing was changed.");
        string outDir = Path.Combine(UpdDir, into);
        UDel(outDir);
        Directory.CreateDirectory(outDir);
        string exe = Path.Combine(outDir, Path.GetFileName(Application.ExecutablePath)), args = null, bat = Path.Combine(dir, "build.bat");
        if (File.Exists(bat))
        {
            Match m = Regex.Match(File.ReadAllText(bat), "(?m)^\"%CSC%\"\\s+(.*?)/out:\"Terra Nova Uplink\\.exe\"\\s+TerraNovaUplink\\.cs\\s*$");
            if (m.Success) args = m.Groups[1].Value + "/out:\"" + exe + "\" TerraNovaUplink.cs";
            if (args != null) args = args.Replace("%PV%", PreviewRes(dir));          // (build.bat's for loop over previews\*.jpg)
            if (args != null && Regex.IsMatch(args, "%[A-Za-z_][A-Za-z0-9_]*%")) args = null;   // (another variable: the line below)
        }
        if (args == null)
        {
            string res = PreviewRes(dir);
            foreach (string f in Directory.GetFiles(dir, "bg_*.jpg")) res += "/resource:" + Path.GetFileName(f) + " ";
            args = "/nologo /optimize /target:winexe /platform:anycpu /win32manifest:app.manifest /win32icon:icon.ico /r:System.Windows.Forms.dll /r:System.Drawing.dll " +
                "/r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Management.dll " + res + "/out:\"" + exe + "\" TerraNovaUplink.cs";
        }
        if (!quiet) Status("Building the launcher of Uplink " + VerShort(want) + "...", CAmber);
        string log;
        int code = UExec(Csc(), args, dir, 180000, out log);
        if (code != 0 || !File.Exists(exe))
        {
            Log("csc: " + log);
            if (code == 0 && !File.Exists(exe)) throw new UpdFail("antivirus", AvText("the new launcher"));
            throw new UpdFail("build", "The new launcher (" + VerShort(want) + ") didn't build (" + FirstError(log) + "). Nothing was changed: Uplink " +
                VerShort(Installed) + " still plays.");
        }
        UAvCheck(exe, "the new launcher");
        string said;
        int sc = UExec(exe, "--selftest", outDir, 30000, out said);
        if (sc != 0 || !said.Contains(TITLE + " " + want)) { Log("selftest " + sc + ": " + said); throw new UpdFail("antivirus", AvText("the new launcher")); }
        Log("selftest: " + said.Trim().Replace("\r\n", ", "));   // (it copies the saves too: CopiesAtUpdate)
        return exe;
    }

    // a running program can be renamed, not deleted: this one becomes <exe>.old (put in components\previous by the new
    // one), the new one takes its name and is started; the checks (no window) are told by exit code 3
    static void UpdSwapLauncher(string exe)
    {
        string me = Application.ExecutablePath, old = me + ".old";
        try
        {
            UDelFile(old);
            File.Move(me, old);
            try { File.Move(exe, me); }
            catch { File.Move(old, me); throw; }
        }
        catch (UnauthorizedAccessException) { throw new UpdFail("readonly", ReadOnlyText()); }
        catch (IOException e) { if (DiskFull(e)) throw new UpdFail("disk", DiskText()); throw new UpdFail("swap", "The new launcher couldn't be put in place (" + e.Message + "): nothing was changed."); }
        Log("launcher " + VERSION + " replaced, starting the new one");
        UpdReleaseLock();
        if (form == null) { Console.WriteLine("launcher updated"); Environment.Exit(3); }
        Process.Start(new ProcessStartInfo(me) { UseShellExecute = false, WorkingDirectory = Root });
        Environment.Exit(0);
    }
    // A launcher built by one from before 2.7.1 (SelfUpdate: the pages' pictures only, not build.bat's line) is not the
    // file of the Release page, and some antivirus programs take that small one for an unknown program. Once per
    // version, when the window opens, the same version is built again from Uplink's files as build.bat does, tested,
    // and put in this one's place: this one, renamed .plain, runs on to its end and is deleted by the next start.
    // Nothing is downloaded, nothing restarts, and a build that fails changes nothing
    static void LauncherRebuild()
    {
        try
        {
            string me = Application.ExecutablePath, plain = me + ".plain";
            try { if (File.Exists(plain)) File.Delete(plain); } catch { }
            if (form == null || Cfg("launcher_rebuilt") == VERSION || Cfg("upd_resume") != "") return;
            if (Array.Exists(typeof(Uplink).Assembly.GetManifestResourceNames(), n => n.StartsWith("previews."))) return;
            string dir = Path.Combine(UplinkDir, "launcher");
            if (File.Exists(plain) || !File.Exists(Path.Combine(dir, "TerraNovaUplink.cs")) || PreviewRes(dir) == "" || !File.Exists(Csc())) return;
            string exe;
            try { exe = UpdBuildLauncher(UplinkDir, VERSION, "rebuild", true); }
            catch (Exception e) { Log("launcher not built again: " + e.Message); Set("launcher_rebuilt", VERSION); SaveCfg(); return; }
            if (busy) return;                                 // (something started meanwhile: at the next start)
            File.Move(me, plain);
            try { File.Move(exe, me); }
            catch { File.Move(plain, me); throw; }
            Set("launcher_rebuilt", VERSION);
            SaveCfg();
            Log("launcher " + VERSION + " built again as the released one (" + new FileInfo(me).Length + " bytes)");
        }
        catch (Exception e) { Log("launcher not built again: " + e.Message); }
    }
    // restarted (the settings put back are what the window must show): what to say, said by the next start
    static void UpdRestartWith(string say)
    {
        Set("upd_say", say);
        SaveCfg();
        Log(say);
        if (form == null) { Console.WriteLine(say); return; }
        UpdReleaseLock();
        Process.Start(new ProcessStartInfo(Application.ExecutablePath) { UseShellExecute = false, WorkingDirectory = Root });
        Environment.Exit(0);
    }

    // a TN+ build of release part p, in components\updates (TN+'s build.bat's compiler line, as BuildTnp)
    static string UpdBuildTnp(RelPart p, string kind)
    {
        string what = kind == "tnplus" ? "Terra Nova Plus" : "Terra Nova Plus (co-op build)";
        string src = StageTree(p, what), bat = Path.Combine(src, "src", "build.bat");
        Match m = File.Exists(bat) ? Regex.Match(File.ReadAllText(bat), "(?m)^\"%CSC%\"([^\\r\\n]+)") : Match.Empty;
        if (!m.Success) throw new UpdFail("build", what + ": its build.bat is not understood. Nothing was changed.");
        Status("Building " + what + "...", CAmber);
        string log;
        int code = UExec(Csc(), m.Groups[1].Value.Trim(), Path.Combine(src, "src"), 180000, out log);
        string built = Path.Combine(src, "src", "TNPlus.exe"), outExe = Path.Combine(UpdDir, kind + "-" + p.Ref.Substring(0, 12) + ".exe");
        if (code != 0 || !File.Exists(built))
        {
            Log("csc: " + log);
            throw new UpdFail("build", what + " didn't build (" + FirstError(log) + "). Nothing was changed: the installed version still plays.");
        }
        UDelFile(outExe);
        File.Copy(built, outExe);
        UDel(src);
        UAvCheck(outExe, what);
        return outExe;
    }

    // ---- components\previous: what the last change of version replaced (Tools > Roll back). for.txt: the version it
    // was begun for (a launcher restart in between keeps it); state.ini: the version keys before
    static readonly string[] STATE_KEYS = { "upd_version", "upd_channel", "uplink_sha", "tnplus_sha", "tnplus_coop_sha", "upd_tnplus_ref", "upd_tnplus_tree",
        "upd_tnplus_coop_ref", "upd_tnplus_coop_tree" };
    static void PrevBegin(string forVersion)
    {
        if (URead(Path.Combine(PrevDir, "for.txt")) == forVersion && File.Exists(Path.Combine(PrevDir, "state.ini"))) return;
        UDel(PrevDir);
        Directory.CreateDirectory(PrevDir);
        StringBuilder sb = new StringBuilder();
        foreach (string k in STATE_KEYS) sb.Append(k + " = " + (k == "upd_version" ? Installed : Cfg(k)) + "\r\n");
        sb.Append("launcher = " + VERSION + "\r\n");
        File.WriteAllText(Path.Combine(PrevDir, "state.ini"), sb.ToString());
        File.WriteAllText(Path.Combine(PrevDir, "for.txt"), forVersion);
    }
    // at each start: the launcher this one replaced goes to components\previous; what the last one had to say is said
    static void UpdStartup()
    {
        string[] args = Environment.GetCommandLineArgs();
        if (args.Length > 1 && args[1] == "--rollback")      // checks: Tools > Roll back, without the window
        {
            try { UpdRollbackCore(); Console.WriteLine("rolled back"); Environment.Exit(0); }
            catch (Exception e) { Log(e.Message); Console.WriteLine(e.Message); Environment.Exit(1); }
        }
        if (args.Length > 2 && args[1] == "--cooptext")      // checks: the session line said for Uplink's co-op lines
        {
            for (int i = 2; i < args.Length; i++) Console.WriteLine(UpdCoopText(args[i]));
            Environment.Exit(0);
        }
        // a 2.7 launcher in a folder whose path has accents builds this one as "Terra Nova Uplink.new.exe" but its
        // update.bat can't move it (cmd reads the path in another code page): opened by hand, it takes its place
        string self = Application.ExecutablePath;
        if (args.Length == 1 && self.EndsWith(".new.exe", StringComparison.OrdinalIgnoreCase))
            try
            {
                string target = self.Substring(0, self.Length - 8) + ".exe";
                if (File.Exists(target)) { UDelFile(target + ".old"); File.Move(target, target + ".old"); }
                File.Move(self, target);
                try { File.Delete(Path.Combine(Root, "update.bat")); } catch { }
                Process.Start(new ProcessStartInfo(target) { UseShellExecute = false, WorkingDirectory = Root });
                Environment.Exit(0);
            }
            catch (Exception e) { Log("taking the place of the launcher before: " + e.Message); }
        string old = Application.ExecutablePath + ".old";
        if (File.Exists(old))
            for (int i = 0; i < 20; i++)
                try
                {
                    string slot = Path.Combine(PrevDir, "launcher", Path.GetFileName(Application.ExecutablePath));
                    Directory.CreateDirectory(Path.GetDirectoryName(slot));
                    UDelFile(slot);
                    File.Move(old, slot);
                    break;
                }
                catch (Exception e) { if (i == 19) Log("the launcher before: " + e.Message); else Thread.Sleep(250); }
    }
    static string PrevVersion() { Dictionary<string, string> st = UReadIni(Path.Combine(PrevDir, "state.ini")); string v; return st != null && st.TryGetValue("upd_version", out v) && v != "" ? v : null; }

    // Tools > Roll back to previous version: what components\previous holds and what is installed swap places (so that
    // a second roll back goes forward again); the older version's settings come back; the version left is not put back
    // by itself (upd_skip) until a newer one comes, or Tools > Check for updates
    static void UpdRollback()
    {
        string back = PrevVersion();
        if (back == null || !Directory.Exists(Path.Combine(PrevDir, "uplink"))) { Status("No previous version is kept in this folder.", CText); return; }
        if (busy) return;
        if (!Ask("Go back to Uplink " + VerFull(back) + "? (installed now: " + VerFull(Installed) + ")\n\nThe launcher restarts.")) return;
        Background(UpdRollbackCore);
    }
    static void UpdRollbackCore()
    {
        string back = PrevVersion(), now = Installed;
        if (back == null || !Directory.Exists(Path.Combine(PrevDir, "uplink"))) throw new Exception("no previous version is kept in this folder");
        KeepCopies(Cfg("game_dir"), 5000, "before going back to " + back);   // (up to 2.8.0, START AT writes over saves)
        UpdPrepWait();
        if (!UpdTakeLock(3000)) throw new Exception("another Uplink launcher is updating this folder");
        List<string[]> done = new List<string[]>();
        try
        {
            string by = UpdInUse();
            if (by != null) throw new Exception("close Uplink and the game first (" + by + " is running)");
            UpdCanWrite(0);
            Dictionary<string, string> st = UReadIni(Path.Combine(PrevDir, "state.ini"));
            SettingsSave(now);
            StringBuilder sb = new StringBuilder();          // components\previous will hold what is installed now
            foreach (string k in STATE_KEYS) sb.Append(k + " = " + (k == "upd_version" ? now : Cfg(k)) + "\r\n");
            string me = Application.ExecutablePath, pl = Path.Combine(PrevDir, "launcher", Path.GetFileName(me)), tmp = Path.Combine(Comp, "swap.tmp");
            bool swapLauncher = File.Exists(pl);
            sb.Append("launcher = " + VERSION + "\r\n");
            UDel(tmp); UDelFile(tmp);
            URen(done, UplinkDir, tmp);
            URen(done, Path.Combine(PrevDir, "uplink"), UplinkDir);
            URen(done, tmp, Path.Combine(PrevDir, "uplink"));
            foreach (string k in new[] { "tnplus", "tnplus_coop" })
            {
                string cur = Path.Combine(k == "tnplus" ? TnpDir : TnpCoopDir, "TNPlus.exe"), prev = Path.Combine(PrevDir, k, "TNPlus.exe");
                string want; st.TryGetValue(k + "_sha", out want);
                if (File.Exists(prev))
                {
                    if (File.Exists(cur)) { URen(done, cur, tmp); URen(done, prev, cur); URen(done, tmp, prev); }
                    else { Directory.CreateDirectory(Path.GetDirectoryName(cur)); URen(done, prev, cur); }
                }
                else if (File.Exists(cur) && Cfg(k + "_sha") != (want ?? ""))
                {                                         // (built after the change: built again, at its own commit, when needed)
                    Directory.CreateDirectory(Path.Combine(PrevDir, k));
                    URen(done, cur, prev);
                }
            }
            if (swapLauncher) { URen(done, me, tmp); URen(done, pl, me); URen(done, tmp, pl); }
            foreach (KeyValuePair<string, string> kv in st) if (Array.IndexOf(STATE_KEYS, kv.Key) >= 0) Set(kv.Key, kv.Value);
            Set("upd_skip", now);
            SaveCfg();
            File.WriteAllText(Path.Combine(PrevDir, "state.ini"), sb.ToString());
            File.WriteAllText(Path.Combine(PrevDir, "for.txt"), now);
            done.Clear();
            UpdLast("rolledback " + back);
            bool restored = VerCmp(back, now) < 0 && SettingsRestore(back);
            UpdReleaseLock();
            UpdRestartWith("Back to Uplink " + VerFull(back) + "." + (restored ? " Your settings of that version are back." : "") +
                " Tools > Check for updates installs " + VerShort(now) + " again.");
        }
        catch (Exception e)
        {
            UUndo(done);
            UpdReleaseLock();
            throw new Exception("roll back not done, nothing was changed: " + e.Message);
        }
    }

    // ---- the settings of each version: kept when the version changes (components\settings\<version>), put back when
    // an older version comes back. Not the update's own keys (upd_*, beta_updates, the commits): those are of the folder
    static readonly string[] UPD_KEYS = { "uplink_sha", "tnplus_sha", "tnplus_coop_sha", "beta_updates" };
    static bool UpdKey(string k) { return k.StartsWith("upd_") || Array.IndexOf(UPD_KEYS, k) >= 0; }
    static string GodotUser()
    {
        string a = Environment.GetEnvironmentVariable("APPDATA");
        if (string.IsNullOrEmpty(a)) a = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
        return Path.Combine(a, "Godot", "app_userdata", "Terra Nova Uplink");
    }
    static string[][] SettingsFiles()
    {
        return new[] { new[] { "TerraNovaUplink.ini", Ini }, new[] { "tnplus.TNPlus.ini", Path.Combine(TnpDir, "TNPlus.ini") },
            new[] { "tnplus_coop.TNPlus.ini", Path.Combine(TnpCoopDir, "TNPlus.ini") }, new[] { "viewer.cfg", Path.Combine(GodotUser(), "viewer.cfg") } };
    }
    static void SettingsSave(string ver)
    {
        string d = Path.Combine(SetDir, USafe(ver));
        UDel(d);
        Directory.CreateDirectory(d);
        SaveCfg();
        foreach (string[] f in SettingsFiles()) if (File.Exists(f[1])) File.Copy(f[1], Path.Combine(d, f[0]), true);
        Log("settings of " + ver + " kept in " + d);
    }
    static bool SettingsRestore(string ver)
    {
        string d = Path.Combine(SetDir, USafe(ver));
        Dictionary<string, string> old = UReadIni(Path.Combine(d, "TerraNovaUplink.ini"));
        if (old == null) { Log("no settings kept for " + ver); return false; }
        foreach (string[] f in SettingsFiles())
        {
            string c = Path.Combine(d, f[0]);
            if (f[0] == "TerraNovaUplink.ini" || !File.Exists(c)) continue;
            try { Directory.CreateDirectory(Path.GetDirectoryName(f[1])); File.Copy(c, f[1], true); } catch (Exception e) { Log("settings " + f[0] + ": " + e.Message); }
        }
        lock (cfg)
        {
            Dictionary<string, string> keep = new Dictionary<string, string>();
            foreach (KeyValuePair<string, string> kv in cfg) if (UpdKey(kv.Key)) keep[kv.Key] = kv.Value;
            cfg.Clear();
            foreach (KeyValuePair<string, string> kv in old) if (!UpdKey(kv.Key)) cfg[kv.Key] = kv.Value;
            foreach (KeyValuePair<string, string> kv in keep) cfg[kv.Key] = kv.Value;
        }
        SaveCfg();
        Log("settings of " + ver + " put back");
        return true;
    }

    // a dependency downloaded by Install (Godot, Python, its wheels): checked against release.json when it gives a hash
    static void UpdVerifyDep(string name, string file)
    {
        string want = JStr(JGet(JGet(rel, "deps"), name), "sha256");
        if (want == null) return;
        if (Sha256File(file) == want) return;
        try { File.Delete(file); } catch { }
        throw new Exception(name + " as downloaded doesn't match its SHA-256 in release.json: nothing was installed. Try again later.");
    }

    // ---- at each start (CheckUpdates, in the background): the label, a finished restart's word, the invitation, the
    // question to a beta tester whose beta became final. false: no release.json yet (the host says as before)
    static bool UpdCheck()
    {
        if (NoUpdate) return false;
        string say = Cfg("upd_say");
        if (say != "") { Set("upd_say", ""); SaveCfg(); Status(say, CGreen); }
        if (!RelLoad())
        {
            UpdOffer(null);
            if (relCode == 404 && Cfg("upd_channel") == "") return false;
            UpdLabel("Couldn't check for updates (offline?)", CDim);
            return true;
        }
        if (Cfg("upd_resume") != "")
        {
            UpdOffer(null);
            Ui(delegate {
                Background(delegate {
                    Status("Finishing the update to Uplink " + VerShort(Cfg("upd_resume")) + "...", CAmber);
                    updAuto = true;
                    try { Install(Mode.Play); } finally { updAuto = false; }
                    UpdCheck();
                });
            });
            return true;
        }
        RelChan t = relTarget;
        string inst = Installed, chan = Cfg("upd_channel") == "beta" || (SemVer.Parse(inst) != null && SemVer.Parse(inst).IsPre) ? " (beta)" : "";
        if (t == null) UpdLabel("Uplink " + VerFull(inst) + chan, CDim);
        else if (Cfg("uplink_sha") == t.Uplink.Ref && (Cfg("upd_version") == t.Version || Cfg("upd_version") == "")) UpdLabel("Uplink " + VerFull(inst) + chan + ", up to date", CGreen);
        else if (Cfg("upd_skip") == t.Version) UpdLabel("Uplink " + VerFull(inst) + chan + " (" + t.V.Short + " skipped)", CDim);
        else UpdLabel("Uplink " + t.V.Full + " ready to install", CAmber);
        UpdOffer(t);
        UpdInviteCheck(true);
        UpdFinalCheck();
        return true;
    }

    // ---- the beta: invited when it is newer than stable and than what is installed, and betas are not taken yet.
    // Shown by itself once per line (2.8, 2.9...: upd_invite), then a badge at the foot of the side bar opens it again
    static bool InviteDue()
    {
        return relBeta != null && Cfg("beta_updates") != "1" && (relStable == null || relBeta.V.CompareTo(relStable.V) > 0) && VerCmp(relBeta.Version, Installed) > 0;
    }
    static List<Image> invitePics;
    static List<string> inviteCaps;
    static string inviteFor;
    static void UpdInviteCheck(bool auto)
    {
        bool due = InviteDue();
        RelChan b = relBeta;
        if (due && auto && (invitePics == null || inviteFor != b.Version)) UpdPictures(b);   // (in the background: the badge opens it with them too)
        Ui(delegate { UpdBadge(due ? b.V.Line + " beta" : null); });
        if (!due || !auto || Cfg("upd_invite") == b.V.Line) return;
        Set("upd_invite", b.V.Line);
        SaveCfg();
        Ui(delegate { UpdInviteShow(); });
    }
    static void UpdPictures(RelChan b)
    {
        List<Image> l = new List<Image>();
        List<string> caps = new List<string>();
        foreach (string[] im in b.Pictures)
        {
            if (l.Count == 6) break;                          // (the invitation's carousel: six at most)
            try
            {
                string f = Path.Combine(UpdDir, "cache", im[1] + ".img");
                if (!File.Exists(f) || Sha256File(f) != im[1])
                {
                    Directory.CreateDirectory(Path.GetDirectoryName(f));
                    UFetch(im[0], f, 15000, false, 8 << 20);
                    if (Sha256File(f) != im[1]) { UDelFile(f); Log("picture " + im[0] + ": its SHA-256 isn't release.json's, left out"); continue; }
                }
                using (MemoryStream ms = new MemoryStream(File.ReadAllBytes(f)))
                using (Image raw = Image.FromStream(ms)) l.Add(new Bitmap(raw));
                caps.Add(im[2]);
            }
            catch (Exception e) { Log("picture left out: " + e.Message); }
        }
        invitePics = l; inviteCaps = caps; inviteFor = b.Version;
    }
    static void UpdInviteShow()
    {
        RelChan b = relBeta;
        if (b == null || form == null) return;
        if (invitePics == null) { invitePics = new List<Image>(); inviteCaps = new List<string>(); }
        bool yes;
        using (BetaInvite d = new BetaInvite(b, invitePics, inviteCaps)) yes = d.ShowDialog(form) == DialogResult.OK;
        if (yes) UpdTryBeta();
    }
    static void UpdTryBeta()
    {
        Set("beta_updates", "1");
        SaveCfg();
        UpdToggle(true);
        UpdBadge(null);
        UpdSwitchNow("Switching to Uplink " + (relBeta != null ? relBeta.V.Full : "beta") + "...");
    }
    static void UpdSwitchNow(string what)
    {
        if (busy) { Status("Close the game first: the switch is made the next time you press PLAY.", CAmber); return; }
        Background(delegate {
            Status(what, CAmber);
            updAuto = true;
            try { Install(Mode.Play); } finally { updAuto = false; }
            UpdCheck();
        });
    }
    // Settings > Updates > Beta updates
    static void UpdBetaSwitched(bool on)
    {
        Set("beta_updates", on ? "1" : "0");
        SaveCfg();
        if (NoUpdate) { Status("Updates are off in this folder (no_update.txt).", CText); return; }
        if (on)
        {
            UpdBadge(null);
            if (relBeta != null && (relStable == null || relBeta.V.CompareTo(relStable.V) > 0) && VerCmp(relBeta.Version, Installed) > 0)
            {
                if (Ask("Install Uplink " + relBeta.V.Full + " now?\n\n(No: it is installed the next time you press PLAY.)")) UpdSwitchNow("Switching to Uplink " + relBeta.V.Full + "...");
                else Status("Beta updates on: Uplink " + relBeta.V.Short + " is installed the next time you press PLAY.", CGreen);
            }
            else Status("Beta updates on: you get the next beta as soon as there is one.", CGreen);
            UpdOfferRefresh();
            return;
        }
        if (SemVer.Parse(Installed) != null && SemVer.Parse(Installed).IsPre && relStable != null)
        {
            if (Ask("Go back to Uplink " + relStable.V.Full + " (stable) now?\n\n" + (Directory.Exists(Path.Combine(SetDir, USafe(relStable.Version))) ? "Your " + relStable.V.Short + " settings come back as you left them." : "Your settings are kept.") + "\n(No: at the next PLAY.)"))
                UpdSwitchNow("Going back to Uplink " + relStable.V.Full + "...");
            else Status("Beta updates off: back to Uplink " + relStable.V.Short + " the next time you press PLAY.", CGreen);
        }
        else Status("Beta updates off.", CGreen);
        UpdInviteCheck(false);
        UpdOfferRefresh();
    }
    // a beta tester whose beta became the stable version: once, keep getting betas or not
    static void UpdFinalCheck()
    {
        SemVer inst = SemVer.Parse(Installed);
        if (Cfg("beta_updates") != "1" || relStable == null || relTarget != relStable || inst == null || !inst.IsPre) return;
        if (relStable.V.CompareTo(inst) <= 0 || Cfg("upd_final_asked") == relStable.V.Line) return;
        Set("upd_final_asked", relStable.V.Line);
        SaveCfg();
        RelChan s = relStable;
        Ui(delegate {
            bool keep;
            using (FinalAsk d = new FinalAsk(s)) keep = d.ShowDialog(form) != DialogResult.No;
            Set("beta_updates", keep ? "1" : "0");
            SaveCfg();
            UpdToggle(keep);
            Status(keep ? "You keep getting betas. Uplink " + s.V.Short + " is installed the next time you press PLAY."
                : "Stable only from now on. Uplink " + s.V.Short + " is installed the next time you press PLAY.", CGreen);
            UpdOfferRefresh();
        });
    }
    // Tools: Check for updates now (a version rolled back from comes back), Roll back to previous version
    static void UpdCheckNow()
    {
        if (NoUpdate) { Status("Updates are off in this folder (no_update.txt): nothing was checked.", CText); return; }
        Set("upd_skip", "");
        SaveCfg();
        Background(delegate {
            updAuto = true;
            try { Install(Mode.Play); } finally { updAuto = false; }
            string l = Cfg("upd_last");
            if (l.StartsWith("ok ") || l.StartsWith("uptodate ") || l == "") Status("Up to date: Uplink " + VerFull(Installed) + ".", CGreen);
            CheckUpdates();
        });
    }
    // ---- Update now: an update that is ready shows a button at the foot of the side bar as soon as the window opens.
    // Its files are downloaded and checked in the background meanwhile (components\updates, as an install stages them:
    // nothing replaced), so that the click only builds and swaps. Nothing is installed without the click (or PLAY, as
    // before), never while something runs from components\ (the button waits greyed). PLAY during the download waits
    // for it and takes its files
    static RelChan updOffered;                                // what the button installs (null: no button)
    static Thread updPrep;                                    // the background download, while it runs
    [ThreadStatic] static bool updQuiet;                      // (on that thread: no toast, its progress on the button)
    static volatile int updPrepPct;
    static volatile bool updPrepWaited, updNowRunning;
    static volatile string updPrepState = "", updPrepFor = "", updInUseBy;   // state: "", downloading, ready, failed

    // what bringing this folder to t changes, as UpdApply decides it (with the TN+ builds that are here): the trees to download
    static bool UpdPending(RelChan t, out bool tree, List<RelPart> parts)
    {
        SemVer me = SemVer.Parse(VERSION), lv = SemVer.Parse(t.Launcher);
        bool game = !File.Exists(Path.Combine(UplinkDir, "project.godot")) || Cfg("uplink_sha") != t.Uplink.Ref;
        bool launcher = me == null || lv == null || lv.CompareTo(me) > 0 || (lv.CompareTo(me) < 0 && game);
        tree = game || launcher;
        foreach (string k in new[] { "tnplus", "tnplus_coop" })
        {
            RelPart p = k == "tnplus" ? t.Tnp : t.TnpCoop;
            if (p == null || string.IsNullOrEmpty(p.Tree) || !File.Exists(k == "tnplus" ? TnpExe : TnpCoopExe)) continue;
            if (Cfg(k + "_sha") != p.Ref) parts.Add(p);
        }
        return tree || parts.Count > 0;
    }
    // after each check: the button for t (null: none), and its download started
    static void UpdOffer(RelChan t)
    {
        bool tree = false;
        List<RelPart> parts = new List<RelPart>();
        if (t != null && (NoUpdate || form == null || !File.Exists(Path.Combine(UplinkDir, "project.godot")) || Cfg("upd_skip") == t.Version ||
            Cfg("upd_resume") != "" || !UpdPending(t, out tree, parts))) t = null;
        updOffered = t;
        if (t != null) Log("update ready: Uplink " + t.Version + " (" + t.Name + ")");
        UpdNowUi();
        if (t != null) UpdPrepStart(t, tree, parts);
    }
    // the button's target again (Beta updates switched, the final question answered), when nothing else is going on
    static void UpdOfferRefresh()
    {
        if (busy || NoUpdate) return;
        new Thread(delegate () { if (!busy && RelLoad()) UpdOffer(relTarget); }) { IsBackground = true }.Start();
    }
    // (once per version and run: a failed one is not tried again by itself, the click or PLAY downloads it in full view)
    static readonly ManualResetEvent updPrepDone = new ManualResetEvent(true);
    static void UpdPrepStart(RelChan t, bool tree, List<RelPart> parts)
    {
        if (!updPrepDone.WaitOne(0)) return;
        if (updPrepFor == t.Version && (updPrepState == "ready" || updPrepState == "failed")) return;
        updPrepDone.Reset();                                  // (from here an install pass waits for it: UpdPrepWait)
        updPrepFor = t.Version; updPrepState = "downloading"; updPrepPct = 0;
        Thread th = new Thread(delegate () {
            updQuiet = true;
            bool locked = false;
            try
            {
                locked = UpdTakeLock(0);
                if (!locked) { updPrepState = ""; Log("update download: another Uplink launcher is updating this folder"); return; }
                UpdCanWrite(200L << 20);
                // a download staged for another version is not kept
                HashSet<string> want = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                if (tree) want.Add("s-" + t.Uplink.Ref.Substring(0, 12));
                foreach (RelPart p in parts) want.Add("s-" + p.Ref.Substring(0, 12));
                foreach (string d in Directory.GetDirectories(UpdDir, "s-*"))
                    if (!want.Contains(Path.GetFileName(d))) try { UDel(d); Log("update download: " + Path.GetFileName(d) + " removed (not this version's)"); } catch (Exception e) { Log(e.Message); }
                Log("update download: Uplink " + t.Version + "...");
                if (tree) StageTree(t.Uplink, "Uplink " + VerShort(t.Version));
                foreach (RelPart p in parts) StageTree(p, "Terra Nova Plus");
                updPrepState = "ready";
                Log("update download: Uplink " + t.Version + " is ready to install");
            }
            catch (Exception e) { updPrepState = "failed"; Log("update download: " + e.Message); }
            finally { if (locked) UpdReleaseLock(); updPrepDone.Set(); UpdNowUi(); }
        }) { IsBackground = true, Name = "update download" };
        updPrep = th;
        UpdNowUi();
        try { th.Start(); } catch { updPrepState = ""; updPrepDone.Set(); }
    }
    // an install pass (PLAY, Check now, Update now...) while the background download runs: it waits for it
    static void UpdPrepWait()
    {
        if (updPrepDone.WaitOne(0) || updPrep == Thread.CurrentThread) return;
        updPrepWaited = true;
        Status("Downloading Uplink " + VerShort(updPrepFor) + "...", CAmber);
        Progress(Math.Max(1, updPrepPct));
        updPrepDone.WaitOne();
        updPrepWaited = false;
        Progress(0);
    }
    // the window closes during the background download: it stops (stopping) and takes its unfinished file away first
    static void UpdPrepStop() { updPrepDone.WaitOne(3000); }
    static void UpdOfferDone()
    {
        RelChan t = updOffered;
        bool tree;
        if (t != null && !UpdPending(t, out tree, new List<RelPart>())) { updOffered = null; UpdNowUi(); }
    }
    // the click: what is offered, installed now (the launcher restarts when it changes, as at PLAY)
    static void UpdNowClick()
    {
        RelChan t = updOffered;
        if (t == null) return;
        if (busy) { Status(running != null ? "Close the game first, then Update now." : "Wait a moment: the launcher is busy.", CAmber); return; }
        Background(delegate {
            string by = UpdInUse();
            updInUseBy = by;
            if (by != null) { Status("Close the game and Uplink first (" + by + " is running): nothing was installed.", CAmber); return; }
            updNowRunning = true;
            UpdNowUi();
            Status("Updating to Uplink " + t.V.Full + "...", CAmber);
            updAuto = true;
            try { Install(Mode.Maps); }                       // (Uplink, the launcher and the TN+ builds that are here)
            finally { updAuto = false; updNowRunning = false; }
            UpdCheck();
        });
    }
    // what runs from components\, looked at every few seconds while the button shows (in the background)
    static volatile bool updPolling;
    static void UpdPoll()
    {
        if (updOffered == null || busy || updPolling) return;
        updPolling = true;
        ThreadPool.QueueUserWorkItem(delegate {
            try { string by = UpdInUse(); if (by != updInUseBy) { updInUseBy = by; UpdNowUi(); } }
            finally { updPolling = false; }
        });
    }
    // the button: hidden, "2.8 beta 2  ·  42 %" while its files come, "· ready", greyed while the game runs
    static void UpdNowUi()
    {
        Ui(delegate {
            UNow b = nowBtn;
            if (b == null) return;
            RelChan t = updOffered;
            b.Visible = t != null;
            if (t == null) return;
            string v = t.V.Full, s = v;
            bool on = true;
            if (updNowRunning) { s = "installing..."; on = false; }
            else if (running != null || updInUseBy != null) { s = "close the game first"; on = false; }
            else if (busy) on = false;
            else if (updPrepFor == t.Version && updPrepState == "downloading") s = v + "  ·  " + updPrepPct + " %";
            else if (updPrepFor == t.Version && updPrepState == "ready") s = v + "  ·  ready";
            else if (updPrepFor == t.Version && updPrepState == "failed") s = "download failed";
            if (b.Sub != s || b.Enabled != on) { b.Sub = s; b.Enabled = on; b.Invalidate(); }
        });
    }

    static void UpdToolsItems(ContextMenuStrip m)
    {
        string back = PrevVersion();
        ToolStripItem it = m.Items.Add(back != null ? "Roll back to previous version (" + VerFull(back) + ")" : "Roll back to previous version", null, delegate { UpdRollback(); });
        it.Enabled = back != null && !NoUpdate;
    }

    // ---- co-op: two different versions. Uplink 2.8 and later say the friend's version ("friend is on Uplink 2.8
    // beta"); 2.7 only its co-op protocol ("host 4, you 3", "HELLO4"): told by this table
    static readonly string[][] COOP_PROTOCOLS = { new[] { "3", "2.7" }, new[] { "4", "2.8" } };
    static string coopTheirs, coopOurs;
    static string UpdCoopText(string t)
    {
        Match f = Regex.Match(t, @"friend is on (Uplink [^:;,()]+)");
        if (f.Success) return "Your friend is on " + f.Groups[1].Value.Trim() + ": both need the same version (Beta updates, in Settings).";
        string theirs = coopTheirs, ours = coopOurs;          // (one line may say the friend's, another ours)
        Match h = Regex.Match(t, @"host (\S+), you (\d+)");
        if (h.Success) { theirs = h.Groups[1].Value; ours = h.Groups[2].Value; }
        Match g = Regex.Match(t, @"HELLO(\d+)");
        if (g.Success) theirs = g.Groups[1].Value;
        Match y = Regex.Match(t, @"yours: (\d+)");
        if (y.Success) ours = y.Groups[1].Value;
        coopTheirs = theirs; coopOurs = ours;
        string name = null;
        foreach (string[] p in COOP_PROTOCOLS) if (p[0] == theirs) name = p[1];
        int a, b;
        if (theirs != null && ours != null && int.TryParse(theirs, out a) && int.TryParse(ours, out b) && a != b)
        {
            if (a > b) return "Your friend is on a newer Uplink (" + (name ?? "protocol " + theirs) + "): both need the same version. Switch on Beta updates " +
                "(in Settings) if it is a beta, or your friend goes back to stable.";
            return "Your friend is on an older Uplink (" + (name ?? "protocol " + theirs) + "): both need the same version. Your friend updates (PLAY " +
                "updates it), or you go back to stable (Beta updates, in Settings).";
        }
        if (theirs == "older") return "Your friend is on an older Uplink: both need the same version (your friend updates with PLAY).";
        return "Different versions: both of you need the same Uplink (Beta updates, in Settings).";
    }

    // ---- the invitation and the final question: dark, orange, Bahnschrift, drawn at the window's scale
    [DllImport("user32.dll", EntryPoint = "GetDC")] static extern IntPtr UGetDC(IntPtr h);
    [DllImport("user32.dll", EntryPoint = "ReleaseDC")] static extern int UReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll", EntryPoint = "GetDeviceCaps")] static extern int UGetDeviceCaps(IntPtr dc, int what);
    static int udpi;
    static int UDpi()
    {
        if (udpi != 0) return udpi;
        udpi = 96;
        try { IntPtr dc = UGetDC(IntPtr.Zero); if (dc != IntPtr.Zero) { int d = UGetDeviceCaps(dc, 88); UReleaseDC(IntPtr.Zero, dc); if (d >= 48 && d <= 960) udpi = d; } } catch { }
        return udpi;
    }
    static Font UFont(float px, bool bold)
    {
        float size = (float)Math.Round(px * UpdScale()) * 72f / UDpi();
        foreach (string n in bold ? new[] { "Bahnschrift SemiBold", "Segoe UI Semibold" } : new[] { "Bahnschrift", "Segoe UI" })
        {
            Font f = new Font(n, size, FontStyle.Regular, GraphicsUnit.Point);
            if (f.Name == n) return f;
            f.Dispose();
        }
        return new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Point);
    }
    static GraphicsPath URound(RectangleF r, float rad)
    {
        GraphicsPath p = new GraphicsPath();
        float d = Math.Min(rad * 2, Math.Min(r.Width, r.Height));
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }
    static Color UMix(Color a, Color b, float t) { return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t)); }

    class UButton : Control
    {
        public bool Primary;
        bool over;
        public UButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            Cursor = Cursors.Hand; TabStop = true;
        }
        protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnMouseDown(MouseEventArgs e) { Focus(); base.OnMouseDown(e); }
        protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e) { base.OnKeyDown(e); if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : CBack);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float z = UpdScale();
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            Color fill = Primary ? (over ? UMix(UOrange, Color.White, 0.18f) : UOrange) : (over ? UMix(CPanel, CText, 0.10f) : CPanel);
            using (GraphicsPath p = URound(r, 6 * z))
            {
                using (Brush b = new SolidBrush(fill)) g.FillPath(b, p);
                if (!Primary) using (Pen l = new Pen(UEdge)) g.DrawPath(l, p);
            }
            if (Focused && ShowFocusCues)
                using (GraphicsPath p = URound(RectangleF.Inflate(r, -3 * z, -3 * z), 4 * z))
                using (Pen l = new Pen(Primary ? UInk : CText)) { l.DashStyle = DashStyle.Dot; g.DrawPath(l, p); }
            TextRenderer.DrawText(g, Text, Font, ClientRectangle, Primary ? UInk : CText, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
        }
    }

    // The beta's invitation: the title, the beta's pictures one at a time (arrows, dots, the caption under each), the
    // changelog by sections in its own scrolling card beside them (never under them), the two buttons. Never larger than
    // the screen's working area (it shrinks on a small screen at a large scale); drawn at the window's scale.
    class BetaInvite : Form
    {
        RelChan b;
        float z;
        Font fTag, fTitle, fSub, fHead, fItem, fNote, fCap, fFoot;
        List<Image> pics; List<string> caps;
        int W, H, cur, scroll, contentH, sepY, hot = -99, dragY = -1, dragScroll;
        Rectangle pic, capBox, card, notes, bar, left, right;
        Rectangle[] dots = new Rectangle[0];
        int Z(float v) { return (int)Math.Round(v * z); }
        public BetaInvite(RelChan beta, List<Image> pictures, List<string> captions)
        {
            b = beta; pics = pictures ?? new List<Image>(); caps = captions ?? new List<string>(); z = UpdScale();
            Text = "Uplink " + b.V.Line + " beta";
            FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false; ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent; BackColor = CBack; ForeColor = CText; KeyPreview = true; DoubleBuffered = true;
            fTag = UFont(10, true); fTitle = UFont(25, true); fSub = UFont(14, false); fHead = UFont(11, true); fItem = UFont(13, false);
            fNote = UFont(12, false); fCap = UFont(13, false); fFoot = UFont(12, false);
            Font = UFont(14, true);
            // 920 x 580 at 100 % (640 x 520 without pictures), never more than the working area of the launcher's screen
            Rectangle wa = Screen.FromPoint(form != null ? new Point(form.Left + form.Width / 2, form.Top + form.Height / 2) : Cursor.Position).WorkingArea;
            Match tw = Regex.Match(Environment.GetEnvironmentVariable("TN_LAUNCHER_TEST_WORKAREA") ?? "", @"^(\d{3,5})x(\d{3,5})$");
            if (TestServer != null && tw.Success) wa = new Rectangle(0, 0, int.Parse(tw.Groups[1].Value), int.Parse(tw.Groups[2].Value));   // (checks: a smaller screen)
            int fw = SystemInformation.FixedFrameBorderSize.Width * 2 + Z(16), fh = SystemInformation.CaptionHeight + SystemInformation.FixedFrameBorderSize.Height * 2 + Z(16);
            W = Math.Max(600, Math.Min(pics.Count > 0 ? 920 : 640, (int)((wa.Width - fw) / z)));
            H = Math.Max(440, Math.Min(pics.Count > 0 ? 580 : 520, (int)((wa.Height - fh) / z)));
            ClientSize = new Size(Z(W), Z(H));
            UButton yes = new UButton { Primary = true, Text = "Try the beta", Name = "try_beta", Font = Font, Bounds = new Rectangle(Z(W - 28 - 160), Z(H - 58), Z(160), Z(40)) };
            UButton no = new UButton { Text = "Not now", Name = "not_now", Font = Font, Bounds = new Rectangle(Z(W - 28 - 160 - 12 - 116), Z(H - 58), Z(116), Z(40)) };
            yes.Click += delegate { DialogResult = DialogResult.OK; };
            no.Click += delegate { DialogResult = DialogResult.Cancel; };
            Controls.Add(no); Controls.Add(yes);
            Shown += delegate { yes.Focus(); };
            MouseWheel += delegate(object s, MouseEventArgs e) { ScrollBy(-e.Delta / 120 * Z(40)); };
            using (Graphics g = CreateGraphics()) Place(g);
            int k;                                                 // (checks only: the picture shown first)
            if (TestServer != null && int.TryParse(Environment.GetEnvironmentVariable("TN_INVITE_PICTURE"), out k) && k >= 0 && k < pics.Count) cur = k;
        }
        string Sub() { return b.Subtitle ?? "Try the next version before everyone else."; }
        // where everything goes: the header follows the subtitle's height, the picture takes 58 % of the width (16:9)
        void Place(Graphics g)
        {
            int cw = Z(W - 56), x = Z(28);
            Size ss = TextRenderer.MeasureText(g, Sub(), fSub, new Size(cw, 1000), TextFormatFlags.WordBreak | TextFormatFlags.NoPadding);
            sepY = Z(90) + ss.Height + Z(14);
            int top = sepY + Z(18), bottom = Z(H - 76 - 20);
            if (pics.Count > 0)
            {
                int capH = Z(50), pw = (int)(cw * 0.58f), ph = pw * 9 / 16;
                if (ph > bottom - top - capH) { ph = bottom - top - capH; pw = ph * 16 / 9; }
                pic = new Rectangle(x, top, pw, ph);
                int n = pics.Count > 1 ? pics.Count : 0, dw = n > 0 ? n * Z(8) + (n - 1) * Z(7) : 0;
                capBox = new Rectangle(x, pic.Bottom + Z(12), pw - (n > 0 ? dw + Z(20) : 0), capH - Z(12));
                dots = new Rectangle[n];
                for (int i = 0; i < n; i++) dots[i] = new Rectangle(pic.Right - dw + i * Z(15), pic.Bottom + Z(17), Z(8), Z(8));
                int a = Z(36);
                left = new Rectangle(pic.X + Z(12), pic.Y + (ph - a) / 2, a, a);
                right = new Rectangle(pic.Right - Z(12) - a, pic.Y + (ph - a) / 2, a, a);
                card = new Rectangle(pic.Right + Z(24), top, Z(W - 28) - pic.Right - Z(24), bottom - top);
            }
            else card = new Rectangle(x, top, cw, bottom - top);
            notes = new Rectangle(card.X + Z(18), card.Y + Z(16), card.Width - Z(18 + 22), card.Height - Z(16 + 16));
            bar = new Rectangle(card.Right - Z(12), card.Y + Z(16), Z(4), card.Height - Z(32));
            contentH = DrawNotes(g, false);
        }
        int MaxScroll() { return Math.Max(0, contentH - notes.Height); }
        void ScrollBy(int dy) { ScrollTo(scroll + dy); }
        void ScrollTo(int s) { s = Math.Max(0, Math.Min(MaxScroll(), s)); if (s != scroll) { scroll = s; Invalidate(card); } }
        void ShowPic(int i) { if (pics.Count == 0) return; cur = (i % pics.Count + pics.Count) % pics.Count; Invalidate(); }
        Rectangle Thumb()
        {
            if (contentH <= notes.Height) return Rectangle.Empty;
            int th = Math.Max(Z(28), (int)((long)bar.Height * notes.Height / contentH));
            return new Rectangle(bar.X, bar.Y + (int)((long)(bar.Height - th) * scroll / MaxScroll()), bar.Width, th);
        }
        protected override bool ProcessCmdKey(ref Message msg, Keys k)
        {
            if (k == Keys.Escape) { DialogResult = DialogResult.Cancel; return true; }
            if (k == Keys.Left || k == Keys.Right) { ShowPic(cur + (k == Keys.Right ? 1 : -1)); return true; }
            if (k == Keys.Down || k == Keys.PageDown) { ScrollBy(k == Keys.Down ? Z(40) : notes.Height - Z(24)); return true; }
            if (k == Keys.Up || k == Keys.PageUp) { ScrollBy(k == Keys.Up ? -Z(40) : -(notes.Height - Z(24))); return true; }
            if (k == Keys.Home || k == Keys.End) { ScrollTo(k == Keys.Home ? 0 : MaxScroll()); return true; }
            return base.ProcessCmdKey(ref msg, k);
        }
        // under the mouse: -1 left arrow, -2 right arrow, -3 the picture, -4 the scroll bar's thumb, -5 its track, 0.. a dot
        int Hit(Point p)
        {
            if (pics.Count > 1 && left.Contains(p)) return -1;
            if (pics.Count > 1 && right.Contains(p)) return -2;
            for (int i = 0; i < dots.Length; i++) if (Rectangle.Inflate(dots[i], Z(4), Z(6)).Contains(p)) return i;
            if (pics.Count > 1 && pic.Contains(p)) return -3;
            Rectangle t = Thumb();
            if (t != Rectangle.Empty && Rectangle.Inflate(t, Z(6), 0).Contains(p)) return -4;
            if (t != Rectangle.Empty && Rectangle.Inflate(bar, Z(6), 0).Contains(p)) return -5;
            return -99;
        }
        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (dragY >= 0)
            {
                int room = bar.Height - Thumb().Height;
                if (room > 0) ScrollTo(dragScroll + (int)((long)(e.Y - dragY) * MaxScroll() / room));
                return;
            }
            int h = Hit(e.Location);
            Cursor = h != -99 ? Cursors.Hand : Cursors.Default;
            if (h != hot) { hot = h; Invalidate(); }
        }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); if (hot != -99) { hot = -99; Invalidate(); } }
        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            int h = Hit(e.Location);
            if (h == -1) ShowPic(cur - 1);
            else if (h == -2 || h == -3) ShowPic(cur + 1);
            else if (h >= 0) ShowPic(h);
            else if (h == -4) { dragY = e.Y; dragScroll = scroll; Capture = true; Invalidate(card); }
            else if (h == -5) ScrollBy(e.Y < Thumb().Y ? -(notes.Height - Z(24)) : notes.Height - Z(24));
        }
        protected override void OnMouseUp(MouseEventArgs e) { base.OnMouseUp(e); if (dragY >= 0) { dragY = -1; Capture = false; Invalidate(card); } }
        // the changelog by sections; its height (drawn only when draw). A section with no name: a short note after a line
        int DrawNotes(Graphics g, bool draw)
        {
            int y = 0, w = notes.Width;
            TextFormatFlags wrap = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.TextBoxControl | TextFormatFlags.PreserveGraphicsClipping;
            List<KeyValuePair<string, List<string>>> secs = b.Changes.Count > 0 ? b.Changes :
                new List<KeyValuePair<string, List<string>>> { new KeyValuePair<string, List<string>>("What's new", new List<string> { "See What's new once it is installed." }) };
            for (int si = 0; si < secs.Count; si++)
            {
                KeyValuePair<string, List<string>> s = secs[si];
                if (si > 0) y += Z(14);
                if (s.Key.Trim() == "")
                {
                    if (draw) using (Pen l = new Pen(CLine)) g.DrawLine(l, notes.X, notes.Y + y - scroll, notes.Right, notes.Y + y - scroll);
                    y += Z(12);
                    foreach (string it in s.Value)
                    {
                        Size nz = TextRenderer.MeasureText(g, it, fNote, new Size(w, 10000), wrap);
                        if (draw) TextRenderer.DrawText(g, it, fNote, new Rectangle(notes.X, notes.Y + y - scroll, w, nz.Height), CDim, wrap);
                        y += nz.Height + Z(4);
                    }
                    continue;
                }
                if (draw) TextRenderer.DrawText(g, s.Key.ToUpperInvariant(), fHead, new Point(notes.X, notes.Y + y - scroll), UOrange, TextFormatFlags.NoPadding | TextFormatFlags.PreserveGraphicsClipping);
                y += Z(22);
                foreach (string it in s.Value)
                {
                    Size sz = TextRenderer.MeasureText(g, it, fItem, new Size(w - Z(16), 10000), wrap);
                    if (draw)
                    {
                        using (Brush br = new SolidBrush(UOrange)) g.FillRectangle(br, notes.X + Z(1), notes.Y + y - scroll + Z(7), Z(4), Z(4));
                        TextRenderer.DrawText(g, it, fItem, new Rectangle(notes.X + Z(16), notes.Y + y - scroll, w - Z(16), sz.Height), CText, wrap);
                    }
                    y += sz.Height + Z(7);
                }
            }
            return y;
        }
        static void Chevron(Graphics g, Rectangle r, bool toRight, Color c, float wpx)
        {
            float cx = r.X + r.Width / 2f + (toRight ? 1f : -1f) * r.Width * 0.03f, cy = r.Y + r.Height / 2f, s = r.Width * 0.17f, d = toRight ? 1f : -1f;
            using (Pen p = new Pen(c, wpx) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round })
                g.DrawLines(p, new[] { new PointF(cx - d * s * 0.55f, cy - s), new PointF(cx + d * s * 0.45f, cy), new PointF(cx - d * s * 0.55f, cy + s) });
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            int CW = ClientSize.Width, CH = ClientSize.Height;
            using (Brush top = new SolidBrush(UOrange)) g.FillRectangle(top, 0, 0, CW, Z(3));
            // BETA tag, the title, the subtitle
            string tag = b.V.Full.ToUpperInvariant();       // "2.8 BETA 1"
            Size ts = TextRenderer.MeasureText(g, tag, fTag, new Size(1000, 100), TextFormatFlags.NoPadding);
            RectangleF tr = new RectangleF(Z(28), Z(24), ts.Width + Z(18), Z(20));
            using (GraphicsPath p = URound(tr, Z(10))) using (Pen l = new Pen(UOrange, Math.Max(1f, z))) g.DrawPath(l, p);
            TextRenderer.DrawText(g, tag, fTag, Rectangle.Round(tr), UOrange, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            TextRenderer.DrawText(g, b.Title ?? "Uplink " + b.V.Line + " is in beta", fTitle, new Point(Z(26), Z(52)), CText, TextFormatFlags.NoPadding);
            TextRenderer.DrawText(g, Sub(), fSub, new Rectangle(Z(28), Z(90), CW - Z(56), sepY - Z(90)), CDim, TextFormatFlags.WordBreak | TextFormatFlags.NoPadding);
            using (Pen l = new Pen(CLine)) g.DrawLine(l, Z(28), sepY, CW - Z(28), sepY);
            // the pictures: one at a time, arrows on its sides, its caption and the dots under it
            if (pics.Count > 0)
            {
                Image im = pics[Math.Min(cur, pics.Count - 1)];
                float k = Math.Max((float)pic.Width / im.Width, (float)pic.Height / im.Height);
                RectangleF src = new RectangleF((im.Width - pic.Width / k) / 2, (im.Height - pic.Height / k) / 2, pic.Width / k, pic.Height / k);
                using (GraphicsPath p = URound(pic, Z(8)))
                {
                    GraphicsState s2 = g.Save();
                    g.SetClip(p);
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.DrawImage(im, pic, src, GraphicsUnit.Pixel);
                    g.Restore(s2);
                    using (Pen l = new Pen(UEdge)) g.DrawPath(l, p);
                }
                if (pics.Count > 1)
                    foreach (int side in new[] { -1, -2 })
                    {
                        Rectangle r = side == -1 ? left : right;
                        bool on = hot == side;
                        using (Brush br = new SolidBrush(Color.FromArgb(on ? 235 : 180, CBack))) g.FillEllipse(br, r);
                        using (Pen l = new Pen(on ? UOrange : Color.FromArgb(110, CText), Math.Max(1f, z))) g.DrawEllipse(l, r);
                        Chevron(g, r, side == -2, on ? UOrange : CText, Math.Max(1.5f, 2f * z));
                    }
                string cap = cur < caps.Count ? caps[cur] : "";
                TextRenderer.DrawText(g, cap, fCap, capBox, CText, TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.EndEllipsis | TextFormatFlags.TextBoxControl);
                for (int i = 0; i < dots.Length; i++)
                    using (Brush br = new SolidBrush(i == cur ? UOrange : hot == i ? CDim : UEdge)) g.FillEllipse(br, dots[i]);
            }
            // the changelog's card (scrolls with the wheel, the arrow keys, Page Up / Down, Home / End and its bar)
            using (GraphicsPath p = URound(card, Z(8)))
            {
                using (Brush br = new SolidBrush(CPanel)) g.FillPath(br, p);
                using (Pen l = new Pen(CLine)) g.DrawPath(l, p);
            }
            GraphicsState st = g.Save();
            g.SetClip(notes);
            DrawNotes(g, true);
            int fade = Z(28);
            if (scroll > 0)
                using (LinearGradientBrush lg = new LinearGradientBrush(new Rectangle(notes.X, notes.Y - 1, notes.Width, fade + 2), CPanel, Color.FromArgb(0, CPanel), LinearGradientMode.Vertical))
                    g.FillRectangle(lg, notes.X, notes.Y, notes.Width, fade);
            if (scroll < MaxScroll())
                using (LinearGradientBrush lg = new LinearGradientBrush(new Rectangle(notes.X, notes.Bottom - fade - 1, notes.Width, fade + 2), Color.FromArgb(0, CPanel), CPanel, LinearGradientMode.Vertical))
                    g.FillRectangle(lg, notes.X, notes.Bottom - fade, notes.Width, fade);
            g.Restore(st);
            Rectangle th = Thumb();
            if (th != Rectangle.Empty)
            {
                using (Brush sb = new SolidBrush(CLine)) g.FillRectangle(sb, bar);
                using (Brush sb = new SolidBrush(hot == -4 || dragY >= 0 ? UOrange : CDim)) g.FillRectangle(sb, th);
            }
            // the foot: how to go back, the two buttons (controls)
            using (Pen l = new Pen(CLine)) g.DrawLine(l, 0, CH - Z(76), CW, CH - Z(76));
            TextRenderer.DrawText(g, "Back to stable at any time:\nBeta updates, in Settings.", fFoot, new Rectangle(Z(28), CH - Z(58), Z(260), Z(40)), CDim,
                TextFormatFlags.NoPadding | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak);
        }
    }

    class FinalAsk : Form
    {
        float z;
        int Z(float v) { return (int)Math.Round(v * z); }
        RelChan s;
        Font fTitle, fBody;
        public FinalAsk(RelChan stable)
        {
            s = stable; z = UpdScale();
            Text = "Uplink " + s.V.Short;
            FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false; ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent; BackColor = CBack; ForeColor = CText; KeyPreview = true; DoubleBuffered = true;
            fTitle = UFont(23, true); fBody = UFont(14, false); Font = UFont(14, true);
            ClientSize = new Size(Z(540), Z(272));
            UButton keep = new UButton { Primary = true, Text = "Keep getting betas", Name = "keep_betas", Font = Font, Bounds = new Rectangle(Z(540 - 28 - 190), Z(272 - 58), Z(190), Z(40)) };
            UButton stab = new UButton { Text = "Stable only", Name = "stable_only", Font = Font, Bounds = new Rectangle(Z(540 - 28 - 190 - 12 - 140), Z(272 - 58), Z(140), Z(40)) };
            keep.Click += delegate { DialogResult = DialogResult.Yes; };
            stab.Click += delegate { DialogResult = DialogResult.No; };
            Controls.Add(stab); Controls.Add(keep);
            Shown += delegate { keep.Focus(); };
        }
        protected override bool ProcessCmdKey(ref Message msg, Keys k)
        {
            if (k == Keys.Escape) { DialogResult = DialogResult.Cancel; return true; }
            return base.ProcessCmdKey(ref msg, k);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            int W = ClientSize.Width, H = ClientSize.Height;
            using (Brush top = new SolidBrush(UOrange)) g.FillRectangle(top, 0, 0, W, Z(3));
            TextRenderer.DrawText(g, "Uplink " + s.V.Short + " is now final", fTitle, new Point(Z(26), Z(28)), CText, TextFormatFlags.NoPadding);
            TextRenderer.DrawText(g, "Thanks for trying the beta. " + s.V.Short + " is the stable version now: it is installed the next time you press PLAY.\n\n" +
                "Keep getting beta versions when there are new ones?", fBody, new Rectangle(Z(28), Z(74), W - Z(56), Z(110)), CDim, TextFormatFlags.WordBreak | TextFormatFlags.NoPadding);
            using (Pen l = new Pen(CLine)) g.DrawLine(l, 0, H - Z(76), W, H - Z(76));
        }
    }

    // the badge at the foot of the side bar ("2.8 beta"): opens the invitation again
    class UBadge : Control
    {
        bool over;
        public UBadge()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
            Cursor = Cursors.Hand; TabStop = true; Visible = false; Name = "beta_badge";
            Click += delegate { UpdInviteShow(); };
        }
        protected override void OnMouseEnter(EventArgs e) { over = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { over = false; Invalidate(); base.OnMouseLeave(e); }
        protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
        protected override void OnKeyDown(KeyEventArgs e) { base.OnKeyDown(e); if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) OnClick(EventArgs.Empty); }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Parent != null ? Parent.BackColor : CPanel);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float z = UpdScale();
            RectangleF r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            using (GraphicsPath p = URound(r, Height / 2f))
            {
                using (Brush b = new SolidBrush(over ? UMix(CPanel, UOrange, 0.22f) : UMix(CPanel, UOrange, 0.10f))) g.FillPath(b, p);
                using (Pen l = new Pen(UOrange, Math.Max(1f, z))) g.DrawPath(l, p);
            }
            float d = 6 * z;
            using (Brush b = new SolidBrush(UOrange)) g.FillEllipse(b, 10 * z, (Height - d) / 2f, d, d);
            using (Font f = UFont(12, true))
                TextRenderer.DrawText(g, Text, f, new Rectangle((int)(22 * z), 0, Width - (int)(26 * z), Height), UOrange, TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
            if (Focused && ShowFocusCues) using (Pen l = new Pen(CText)) { l.DashStyle = DashStyle.Dot; g.DrawRectangle(l, 2, 2, Width - 5, Height - 5); }
        }
    }
    static UBadge badge;
    static void UpdBadge(string text)
    {
        if (badge == null) return;
        badge.Text = text ?? "";
        badge.Visible = text != null;
        badge.Invalidate();
    }
}

// ====================================================================================================================
// RELEASE CHANNELS, host glue: where this launcher's window shows them (Settings > Updates, the side bar's foot)
// ====================================================================================================================
static partial class Uplink
{
    static Switch betaSwitch;
    static bool betaLoading;
    static float UpdScale() { return K; }
    static void UpdLabel(string s, Color c) { Ui(delegate { if (verLabel == null) return; verLabel.Text = s; verLabel.On = c; verLabel.Invalidate(); }); }
    static void UpdToggle(bool on) { Ui(delegate { if (betaSwitch == null) return; betaLoading = true; betaSwitch.Checked = on; betaLoading = false; }); }
    static void UpdSettingsRow(Control card, int x, int y, int w)
    {
        betaSwitch = new Switch { Text = "Beta updates", Em = "new versions early", Location = new Point(x, y), Size = new Size(w, 26), Name = "beta_updates" };
        betaSwitch.Checked = Cfg("beta_updates") == "1";
        betaSwitch.CheckedChanged += delegate { if (!betaLoading) UpdBetaSwitched(betaSwitch.Checked); };
        card.Controls.Add(betaSwitch);
    }
    static void UpdBadgeAt(Control bar, int x, int y)
    {
        badge = new UBadge { Location = new Point(x, y), Size = new Size(114, 26) };
        bar.Controls.Add(badge);
    }

    // Update now, on the side bar under the pages: the orange of PLAY, the version and how far its download is under it
    static UNow nowBtn;
    class UNow : Drawn
    {
        public string Sub = "";
        public UNow() : base(true) { F = F12s; Visible = false; Name = "update_now"; Text = "Update now"; }
        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = Begin(e);
            Color fill = Enabled ? (over ? Mix(COrange, Color.White, 0.12f) : COrange) : Color.FromArgb(19, 38, 34), ink = Enabled ? Color.FromArgb(30, 14, 0) : CDim;
            using (GraphicsPath p = Round(new RectangleF(0.5f, 0.5f, W - 1, H - 1), 5))
            {
                using (Brush b = new SolidBrush(fill)) g.FillPath(b, p);
                if (!Enabled) using (Pen l = new Pen(CButtonLine)) g.DrawPath(l, p);
                else if (Cue) using (Pen l = new Pen(Color.White, 1.5f)) g.DrawPath(l, p);
            }
            StrIn(g, Text, F, ink, new RectangleF(12, 4, W - 16, 17), TFLeft);
            StrIn(g, Sub, F10, Enabled ? Mix(Color.FromArgb(30, 14, 0), COrange, 0.3f) : CDim, new RectangleF(12, 20, W - 16, 14), TFLeft);
        }
    }
    static void UpdNowAt(Control bar, int x, int y)
    {
        nowBtn = new UNow { Location = new Point(x, y), Size = new Size(SB - 20, 38) };
        nowBtn.Click += delegate { UpdNowClick(); };
        bar.Controls.Add(nowBtn);
        System.Windows.Forms.Timer poll = new System.Windows.Forms.Timer { Interval = 4000 };
        poll.Tick += delegate { UpdPoll(); };
        poll.Start();
    }
}
