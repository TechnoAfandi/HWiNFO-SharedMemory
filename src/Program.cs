// Window and tray icon around HWiNFO-SharedMemory.ps1. Layout is in MainWindow.xaml; build with build.ps1.
// Both files are embedded in the exe. Status is read directly; every action is done by the script (see ScriptRunner).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.MemoryMappedFiles;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

[assembly: AssemblyTitle("HWiNFO Shared Memory")]
[assembly: AssemblyVersion("1.0.0.0")]

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        if (args.Length > 0 && args[0] == "--run") return ScriptRunner.Run(args.Skip(1).ToArray());
        bool first;
        using (var show = new EventWaitHandle(false, EventResetMode.AutoReset, "HWiNFO-SharedMemory-Show"))
        using (new Mutex(true, "HWiNFO-SharedMemory-Gui", out first))
        {
            if (!first) { show.Set(); return 0; }   // already running: bring that window up
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            var main = new MainView(app, show);
            if (!args.Contains("--tray")) main.ShowWindow();
            return app.Run();
        }
    }
}

// "--run <script arguments>": runs the embedded script as administrator.
static class ScriptRunner
{
    static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "HWiNFO-SharedMemory");

    public static ProcessStartInfo Elevated(string arguments)
    {
        return new ProcessStartInfo
        {
            FileName = Assembly.GetExecutingAssembly().Location,
            Arguments = "--run " + arguments,
            UseShellExecute = true,
            Verb = "runas"
        };
    }

    public static int Run(string[] args)
    {
        if (!args.All(a => Regex.IsMatch(a, "^-?[A-Za-z0-9]+$"))) return 2;
        string arguments = string.Join(" ", args);
        try
        {
            if (!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator))
                return Wait(Elevated(arguments));

            // Program Files, not a temp folder: other programs can't change the script there before it runs.
            Directory.CreateDirectory(Folder);
            string script = Path.Combine(Folder, "HWiNFO-SharedMemory.ps1");
            using (var source = Assembly.GetExecutingAssembly().GetManifestResourceStream("HWiNFO-SharedMemory.ps1"))
            using (var target = File.Create(script))
                source.CopyTo(target);
            return Wait(new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
                Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\" " + arguments,
                WorkingDirectory = Environment.SystemDirectory,
                UseShellExecute = false,
                CreateNoWindow = true
            });
        }
        catch (Exception) { return 1; }
    }

    static int Wait(ProcessStartInfo info)
    {
        using (var process = Process.Start(info))
        {
            process.WaitForExit();
            return process.ExitCode;
        }
    }
}

class TaskState
{
    public bool Installed;
    public DateTime NextRun;
    public int Hours;
}

static class Settings
{
    const string Name = "HWiNFO Shared Memory";
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    const string ApprovedKey = @"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run";
    const string AppKey = @"Software\HWiNFO-SharedMemory";
    static string Command { get { return "\"" + Assembly.GetExecutingAssembly().Location + "\" --tray"; } }

    // The per-user Run key, plus the on/off switch Task Manager keeps for it.
    public static bool StartWithWindows
    {
        get
        {
            using (var run = Registry.CurrentUser.OpenSubKey(RunKey))
            using (var approved = Registry.CurrentUser.OpenSubKey(ApprovedKey))
            {
                if (run == null || !Command.Equals(run.GetValue(Name) as string, StringComparison.OrdinalIgnoreCase)) return false;
                var flag = approved == null ? null : approved.GetValue(Name) as byte[];
                return flag == null || flag.Length == 0 || (flag[0] & 1) == 0;   // odd = disabled in Task Manager
            }
        }
        set
        {
            using (var run = Registry.CurrentUser.CreateSubKey(RunKey))
            using (var approved = Registry.CurrentUser.OpenSubKey(ApprovedKey, true))
            {
                if (value) run.SetValue(Name, Command); else run.DeleteValue(Name, false);
                if (approved != null) approved.DeleteValue(Name, false);
            }
        }
    }

    public static bool CloseToTray { get { return Read("CloseToTray", 1); } set { Write("CloseToTray", value); } }
    public static bool TrayHintShown { get { return Read("TrayHintShown", 0); } set { Write("TrayHintShown", value); } }

    static bool Read(string name, int fallback)
    {
        using (var key = Registry.CurrentUser.OpenSubKey(AppKey))
            return !0.Equals(key == null ? fallback : key.GetValue(name, fallback));
    }
    static void Write(string name, bool value)
    {
        using (var key = Registry.CurrentUser.CreateSubKey(AppKey)) key.SetValue(name, value ? 1 : 0, RegistryValueKind.DWord);
    }
}

// The free version's 12 hours as a ring: lit = time left, notch = next automatic renewal.
class Dial : FrameworkElement
{
    public double Left = 12;            // hours until HWiNFO switches sharing off
    public double? RenewalAt;           // hours after the last renewal
    public Brush Lit, Unlit, Notch;

    protected override void OnRender(DrawingContext dc)
    {
        const double gap = 0.055;       // hours, on each side of a segment
        double used = 12 - Left;
        for (int hour = 0; hour < 12; hour++)
        {
            double from = hour + gap, to = hour + 1 - gap;
            double split = Math.Max(from, Math.Min(to, used));
            Arc(dc, Unlit, from, split);
            Arc(dc, Lit, split, to);
        }
        if (RenewalAt.HasValue)
            dc.DrawLine(new Pen(Notch, 3) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round },
                At(RenewalAt.Value, Radius - 14), At(RenewalAt.Value, Radius + 8));
    }

    double Radius { get { return ActualWidth / 2 - 12; } }

    Point At(double hour, double radius)
    {
        double angle = hour / 12 * 2 * Math.PI;
        return new Point(ActualWidth / 2 + radius * Math.Sin(angle), ActualHeight / 2 - radius * Math.Cos(angle));
    }

    void Arc(DrawingContext dc, Brush brush, double from, double to)
    {
        if (to - from < 0.01) return;
        var figure = new PathFigure { StartPoint = At(from, Radius) };
        figure.Segments.Add(new ArcSegment(At(to, Radius), new Size(Radius, Radius), 0, false, SweepDirection.Clockwise, true));
        dc.DrawGeometry(null, new Pen(brush, 10), new PathGeometry(new[] { figure }));
    }
}

class MainView
{
    const string RenewTask = "HWiNFO Shared Memory Renew", UpdateTask = "HWiNFO Auto Update";
    static readonly string ProgramFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
    static readonly string LogPath = Path.Combine(ProgramFiles, "HWiNFO-SharedMemory", "renew.log");
    static readonly string HwExe = Path.Combine(ProgramFiles, "HWiNFO64", "HWiNFO64.EXE");
    static readonly CultureInfo Culture = CultureInfo.InvariantCulture;

    readonly Application app;
    readonly Window window;
    readonly TextBlock dialValue, dialCaption, headline, detail, message, hoursText;
    readonly Button renew, update, fewer, more;
    readonly CheckBox autoRenew, autoUpdate, startWithWindows, closeToTray;
    readonly StackPanel activity;
    readonly Dial dial = new Dial();
    readonly Brush cool, hot, text, muted;
    readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
    readonly DispatcherTimer applyHours = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1.5) };
    readonly Drawing.Icon onIcon = Ring(Drawing.Color.FromArgb(105, 201, 208)), offIcon = Ring(Drawing.Color.FromArgb(245, 138, 120));
    readonly Forms.NotifyIcon tray = new Forms.NotifyIcon();
    readonly Forms.MenuItem trayRenew;
    bool busy, exiting, hoursLoaded, syncing;
    int hours = 6;
    string shownLog;

    public MainView(Application application, WaitHandle showRequested)
    {
        app = application;
        using (var xaml = Assembly.GetExecutingAssembly().GetManifestResourceStream("MainWindow.xaml"))
            window = (Window)XamlReader.Load(xaml);
        dialValue = Get<TextBlock>("DialValue"); dialCaption = Get<TextBlock>("DialCaption");
        headline = Get<TextBlock>("Headline"); detail = Get<TextBlock>("Detail");
        message = Get<TextBlock>("Message"); hoursText = Get<TextBlock>("HoursText");
        renew = Get<Button>("Renew"); update = Get<Button>("Update"); fewer = Get<Button>("Fewer"); more = Get<Button>("More");
        autoRenew = Get<CheckBox>("AutoRenew"); autoUpdate = Get<CheckBox>("AutoUpdate");
        startWithWindows = Get<CheckBox>("StartWithWindows"); closeToTray = Get<CheckBox>("CloseToTray");
        activity = Get<StackPanel>("Activity");
        cool = Resource("Cool"); hot = Resource("Hot"); text = Resource("Text"); muted = Resource("Muted");
        dial.Unlit = Resource("Raised"); dial.Notch = text;
        Get<Decorator>("DialHost").Child = dial;

        renew.Click += delegate { Renew(); };
        update.Click += delegate { RunScript("-Update", "Checking for an update. If there is one, HWiNFO will restart."); };
        OnSwitch(autoRenew, () => { if (autoRenew.IsChecked == true) TurnOnRenew(); else RunScript("-StopRenew", "Turning off automatic renewal."); });
        OnSwitch(autoUpdate, () => RunScript("-AutoUpdate " + (autoUpdate.IsChecked == true ? "On" : "Off"), "Changing automatic updates."));
        OnSwitch(startWithWindows, () => Save(() => Settings.StartWithWindows = startWithWindows.IsChecked == true));
        OnSwitch(closeToTray, () => Save(() => Settings.CloseToTray = closeToTray.IsChecked == true));
        fewer.Click += delegate { ChangeHours(-1); };
        more.Click += delegate { ChangeHours(1); };
        // Wait until the clicking stops, then save the new interval.
        applyHours.Tick += delegate { if (busy) return; applyHours.Stop(); if (autoRenew.IsChecked == true) TurnOnRenew(); };

        trayRenew = new Forms.MenuItem("Renew now", delegate { Renew(); });
        var open = new Forms.MenuItem("Open", delegate { ShowWindow(); }) { DefaultItem = true };
        tray.ContextMenu = new Forms.ContextMenu(new[] { open, trayRenew, new Forms.MenuItem("-"),
            new Forms.MenuItem("Uninstall...", delegate { Uninstall(); }), new Forms.MenuItem("Exit", delegate { Exit(); }) });
        tray.MouseClick += (s, e) => { if (e.Button == Forms.MouseButtons.Left) ShowWindow(); };

        window.SourceInitialized += delegate { DarkTitleBar(); };
        window.StateChanged += delegate { if (window.WindowState == WindowState.Minimized) window.Hide(); };
        window.IsVisibleChanged += delegate { SetPace(); };
        window.Closing += (s, e) =>
        {
            if (exiting) return;
            e.Cancel = true;
            if (Settings.CloseToTray) HideToTray(); else window.Dispatcher.BeginInvoke((Action)Exit);
        };
        app.SessionEnding += delegate { exiting = true; };   // never hold up sign-out or shutdown
        app.Exit += delegate { tray.Visible = false; tray.Dispose(); };
        ThreadPool.RegisterWaitForSingleObject(showRequested,
            delegate { window.Dispatcher.BeginInvoke((Action)ShowWindow); }, null, -1, false);

        timer.Tick += delegate { Refresh(); };
        SetPace();
        Refresh();
        tray.Visible = true;
        timer.Start();
    }

    T Get<T>(string name) { return (T)window.FindName(name); }
    Brush Resource(string key) { return (Brush)window.Resources[key]; }
    // Checked/Unchecked rather than Click, so assistive tools can use the switches too.
    void OnSwitch(CheckBox box, Action changed)
    {
        RoutedEventHandler handler = delegate { if (!syncing) changed(); };
        box.Checked += handler;
        box.Unchecked += handler;
    }
    void SetPace() { timer.Interval = TimeSpan.FromSeconds(window.IsVisible ? 2 : 15); }

    public void ShowWindow()
    {
        Refresh();
        window.Show();
        window.WindowState = WindowState.Normal;
        window.Activate();
    }

    void HideToTray()
    {
        window.Hide();
        if (Settings.TrayHintShown) return;
        Settings.TrayHintShown = true;
        tray.ShowBalloonTip(5000, "Still running in the tray", "Right-click the ring icon to exit.", Forms.ToolTipIcon.None);
    }

    void Exit()
    {
        exiting = true;
        app.Shutdown();
    }

    void Uninstall()
    {
        if (busy) return;
        ShowWindow();
        if (MessageBox.Show(window, "Remove the scheduled renewals and updates, the start-up entry, the activity log and this app's settings?\n\n"
                + "The app will then close, and you can delete its file. HWiNFO itself stays installed.",
                "Uninstall", MessageBoxButton.OKCancel, MessageBoxImage.Question) == MessageBoxResult.OK)
            RunScript("-Uninstall", "Uninstalling.", Exit);
    }

    void Save(Action change)
    {
        try { change(); Say("Saved.", muted); }
        catch (Exception ex) { Say(ex.Message, hot); }
        Refresh();
    }

    void Renew() { RunScript("", "Renewing. HWiNFO's settings may flash up briefly."); }
    void TurnOnRenew() { RunScript("-Install -Hours " + hours, "Setting renewal to every " + Hours(hours) + "."); }

    void ChangeHours(int step)
    {
        hours = Math.Max(1, Math.Min(11, hours + step));
        ShowHours();
        applyHours.Stop();
        if (autoRenew.IsChecked == true) applyHours.Start();
    }

    static string Hours(int n) { return n == 1 ? "hour" : n + " hours"; }

    void ShowHours()
    {
        hoursText.Text = "Every " + Hours(hours);
        fewer.IsEnabled = hours > 1 && !busy;
        more.IsEnabled = hours < 11 && !busy;
    }

    void Refresh()
    {
        bool active = IsSharedMemoryActive();
        var processes = Process.GetProcessesByName("HWiNFO64");
        bool running = processes.Length > 0;
        foreach (var p in processes) p.Dispose();
        bool present = File.Exists(HwExe);
        string version = present ? " " + FileVersionInfo.GetVersionInfo(HwExe).FileVersion.Split('-')[0] : "";

        TaskState task = null, updates = null;
        string taskError = null;
        try { task = ReadTask(RenewTask); updates = ReadTask(UpdateTask); }
        catch (Exception ex) { taskError = ex.Message; }
        bool known = updates != null;
        var log = ReadLog();

        ShowDial(active, known && task.Installed ? task.NextRun : (DateTime?)null, LastRenewal(log));
        headline.Text = active ? "Shared memory is on" : "Shared memory is off";
        string state = !present ? "HWiNFO isn't installed." : "HWiNFO" + version + (running ? " is running." : " isn't running.");
        string plan = !known ? "Task Scheduler can't be read: " + taskError
            : !task.Installed ? "Automatic renewal is off."
            : "Next renewal " + Day(task.NextRun) + " at " + task.NextRun.ToString("HH:mm", Culture) + ".";
        detail.Text = state + "\n" + plan;

        var icon = active ? onIcon : offIcon;
        if (tray.Icon != icon)
        {
            tray.Icon = icon;
            window.Icon = Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
        }
        tray.Text = "HWiNFO shared memory is " + (active ? "on" : "off");

        syncing = true;
        if (!busy && known)   // while a change is running, keep showing what was clicked
        {
            autoRenew.IsChecked = task.Installed;
            autoUpdate.IsChecked = updates.Installed;
            if (!hoursLoaded && task.Hours >= 1 && task.Hours <= 11) hours = task.Hours;
            hoursLoaded = true;
        }
        startWithWindows.IsChecked = Settings.StartWithWindows;
        closeToTray.IsChecked = Settings.CloseToTray;
        syncing = false;
        ShowHours();
        renew.IsEnabled = trayRenew.Enabled = running && !busy;
        update.IsEnabled = present && !busy;
        autoRenew.IsEnabled = autoUpdate.IsEnabled = known && !busy;
        ShowActivity(log);
    }

    void ShowDial(bool active, DateTime? nextRun, DateTime? renewed)
    {
        var now = DateTime.Now;
        double used = renewed.HasValue ? (now - renewed.Value).TotalHours : -1;
        bool timed = active && used >= 0 && used < 12;
        dial.Lit = cool;
        dial.Left = !active ? 0 : timed ? 12 - used : 12;
        dial.RenewalAt = null;
        if (timed && nextRun > now && (nextRun.Value - renewed.Value).TotalHours < 12)
            dial.RenewalAt = (nextRun.Value - renewed.Value).TotalHours;
        dial.InvalidateVisual();

        dialValue.Foreground = active ? text : hot;
        if (!active) { dialValue.Text = "Off"; dialCaption.Text = "nothing is shared"; }
        else if (dial.RenewalAt.HasValue) { dialValue.Text = Span(nextRun.Value - now); dialCaption.Text = "until renewal"; }
        else if (timed) { dialValue.Text = Span(TimeSpan.FromHours(12 - used)); dialCaption.Text = "until HWiNFO stops it"; }
        else { dialValue.Text = "On"; dialCaption.Text = "time left unknown"; }
    }

    static string Span(TimeSpan t)
    {
        int minutes = (int)Math.Ceiling(t.TotalMinutes);
        return minutes >= 60 ? minutes / 60 + "h " + (minutes % 60).ToString("00") + "m" : minutes + " min";
    }

    static string Day(DateTime when)
    {
        int days = (when.Date - DateTime.Today).Days;
        return days == 0 ? "today" : days == 1 ? "tomorrow" : days == -1 ? "yesterday" : when.ToString("d MMM", Culture);
    }

    // Log lines look like "2026-12-29 18:13:06  OK: ...".
    static bool Parse(string line, out DateTime when, out string what)
    {
        what = line.Length > 21 ? line.Substring(21) : "";
        when = default(DateTime);
        return what != "" && DateTime.TryParseExact(line.Substring(0, 19), "yyyy-MM-dd HH:mm:ss", Culture, DateTimeStyles.None, out when);
    }

    static DateTime? LastRenewal(string[] log)
    {
        DateTime when; string what;
        foreach (var line in log.Reverse())
            if (Parse(line, out when, out what) && what.StartsWith("OK: shared memory")) return when;
        return null;
    }

    void ShowActivity(string[] log)
    {
        string all = DateTime.Today + string.Join("\n", log);
        if (all == shownLog) return;
        shownLog = all;
        activity.Children.Clear();
        DateTime when; string what;
        foreach (var line in log.Reverse().Take(40))
        {
            if (!Parse(line, out when, out what)) continue;
            bool bad = what.StartsWith("FAILED");
            if (what.StartsWith("OK: ") || what.StartsWith("FAILED: ") || what.StartsWith("SKIPPED: "))
                what = what.Substring(what.IndexOf(' ') + 1);
            what = char.ToUpper(what[0], Culture) + what.Substring(1);
            string day = Day(when);
            var row = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
            row.Children.Add(new TextBlock
            {
                Text = char.ToUpper(day[0], Culture) + day.Substring(1) + " " + when.ToString("HH:mm", Culture),
                Foreground = muted, Width = 118, FontSize = 13
            });
            row.Children.Add(new TextBlock { Text = (bad ? "Failed: " : "") + what, Foreground = bad ? hot : text, FontSize = 13, TextWrapping = TextWrapping.Wrap });
            activity.Children.Add(row);
        }
        if (activity.Children.Count == 0)
            activity.Children.Add(new TextBlock { Text = "Renewals and updates will be listed here.", Foreground = muted, FontSize = 13 });
    }

    void Say(string words, Brush color)
    {
        message.Text = words;
        message.Foreground = color;
    }

    static bool IsSharedMemoryActive()
    {
        try
        {
            using (var map = MemoryMappedFile.OpenExisting(@"Global\HWiNFO_SENS_SM2", MemoryMappedFileRights.Read))
            using (var view = map.CreateViewAccessor(0, 4, MemoryMappedFileAccess.Read))
                return view.ReadUInt32(0) == 0x53695748;   // "HWiS"
        }
        catch (IOException) { return false; }
        catch (UnauthorizedAccessException) { return false; }
    }

    static TaskState ReadTask(string name)
    {
        dynamic service = Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service"));
        service.Connect();
        var state = new TaskState();
        foreach (dynamic task in service.GetFolder("\\").GetTasks(0))
        {
            if ((string)task.Name != name) continue;
            state.Installed = true;
            state.NextRun = task.NextRunTime;
            foreach (dynamic trigger in task.Definition.Triggers)
            {
                string interval = trigger.Repetition.Interval;
                if (!string.IsNullOrEmpty(interval)) state.Hours = (int)System.Xml.XmlConvert.ToTimeSpan(interval).TotalHours;
            }
        }
        return state;
    }

    static string[] ReadLog()
    {
        try { return File.ReadAllLines(LogPath); }
        catch (IOException) { return new string[0]; }
        catch (UnauthorizedAccessException) { return new string[0]; }
    }

    void RunScript(string arguments, string status, Action succeeded = null)
    {
        if (busy) return;
        busy = true;
        Say(status, muted);
        Refresh();

        var process = new Process { EnableRaisingEvents = true, StartInfo = ScriptRunner.Elevated(arguments) };
        process.Exited += delegate { window.Dispatcher.BeginInvoke((Action)(() => Finished(process, succeeded))); };
        try { process.Start(); }
        catch (Exception ex)
        {
            busy = false;
            var denied = ex as System.ComponentModel.Win32Exception;
            Say(denied != null && denied.NativeErrorCode == 1223
                ? "Cancelled. Windows needs your permission to make this change." : ex.Message, hot);
            Refresh();
        }
    }

    void Finished(Process process, Action succeeded)
    {
        bool ok = process.ExitCode == 0;
        process.Dispose();
        busy = false;
        if (ok && succeeded != null) { succeeded(); return; }
        Say(ok ? "Done." : "That didn't work. The reason is under Recent activity.", ok ? cool : hot);
        if (!ok && !window.IsVisible)
            tray.ShowBalloonTip(5000, "That didn't work", "Open the app to see the reason.", Forms.ToolTipIcon.Warning);
        Refresh();
    }

    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);
    void DarkTitleBar()
    {
        var handle = new WindowInteropHelper(window).Handle;
        int dark = 1, slate = 0x33261F;   // caption colour, as BGR
        DwmSetWindowAttribute(handle, 20, ref dark, 4);
        DwmSetWindowAttribute(handle, 35, ref slate, 4);
    }

    static Drawing.Icon Ring(Drawing.Color color)
    {
        using (var bitmap = new Drawing.Bitmap(32, 32))
        using (var g = Drawing.Graphics.FromImage(bitmap))
        using (var pen = new Drawing.Pen(color, 7))
        {
            g.SmoothingMode = Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.DrawEllipse(pen, 5, 5, 22, 22);
            return Drawing.Icon.FromHandle(bitmap.GetHicon());   // two of these, kept until exit
        }
    }
}
