using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Threading;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using Forms = System.Windows.Forms;
using Point = System.Drawing.Point;

internal sealed class CatWindow : Window
{
    delegate IntPtr MouseProc(int code, IntPtr message, IntPtr data);
    [DllImport("user32")] static extern IntPtr SetWindowsHookEx(int type, MouseProc proc, IntPtr module, int thread);
    [DllImport("kernel32")] static extern IntPtr GetModuleHandle(string? name);
    [DllImport("user32")] static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32")] static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr message, IntPtr data);
    [DllImport("user32")] static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32")] static extern int SetWindowLong(IntPtr window, int index, int style);
    [DllImport("user32")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, int flags);
    [DllImport("user32")] static extern short GetAsyncKeyState(int key);

    static readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CatCursor");
    static readonly string settings = Path.Combine(folder, "preferences.txt");
    static string Signal(int pid) => @"Local\CatCursor.Active." + pid;
    readonly EventWaitHandle active = new(false, EventResetMode.ManualReset, Signal(Environment.ProcessId));
    readonly WebView2CompositionControl view = new() { DefaultBackgroundColor = Color.Transparent, IsHitTestVisible = false };
    readonly Forms.NotifyIcon tray = new();
    readonly Forms.ContextMenuStrip menu = new();
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(12) };
    readonly MouseProc callback;
    readonly bool test;
    IntPtr handle, hook;
    Rectangle bounds;
    Point? origin, previous;
    string coat = "black";
    int size = 78;
    bool paused, dragging, ready, drawn, closing;
    Process? guard;

    [STAThread]
    static int Main(string[] args)
    {
        if (args is ["--restore"]) return Laser.Restore() ? 0 : 1;
        if (args is ["--guard", var id])
        {
            int pid = int.Parse(id);
            try
            {
                using var signal = EventWaitHandle.OpenExisting(Signal(pid));
                using var parent = Process.GetProcessById(pid);
                using var started = EventWaitHandle.OpenExisting(Signal(pid) + ".Ready");
                started.Set();
                parent.WaitForExit();
                if (signal.WaitOne(0)) Laser.Restore();
                return 0;
            }
            catch { return 1; }
        }
        using var mutex = new Mutex(true, @"Local\CatCursor.Windows", out bool first);
        if (!first) return 2;
        Directory.CreateDirectory(folder);
        var app = new Application();
        var window = new CatWindow(args is ["--self-test"]);
        app.DispatcherUnhandledException += (_, e) => { e.Handled = true; window.Fail(e.Exception.ToString()); };
        try { return app.Run(window); }
        finally { window.Restore(); }
    }

    CatWindow(bool test)
    {
        this.test = test;
        callback = Mouse;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true;
        Background = System.Windows.Media.Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = ShowActivated = Focusable = false;
        Content = view;
        Width = Height = 300;
        SourceInitialized += (_, _) => {
            handle = new WindowInteropHelper(this).Handle;
            // WS_EX_TRANSPARENT | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW
            SetWindowLong(handle, -20, GetWindowLong(handle, -20) | 0x080000A0);
            Position(Forms.Cursor.Position);
        };
        Loaded += Start;
        timer.Tick += (_, _) => Move(Forms.Cursor.Position);
        Closing += (_, _) => {
            closing = true;
            timer.Stop();
            if (hook != IntPtr.Zero) UnhookWindowsHookEx(hook);
            Restore();
            tray.Dispose();
            menu.Dispose();
            view.Dispose();
        };
    }

    void Restore()
    {
        if (active.WaitOne(0) && Laser.Restore()) active.Reset();
    }

    void Fail(string error)
    {
        if (closing) return;
        Restore();
        if (test) File.WriteAllText(Path.Combine(folder, "test.log"), error);
        else MessageBox.Show(error, "猫猫光标");
        Application.Current.Shutdown(1);
    }

    static string Script(string name)
    {
        using var reader = new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream(name + ".js")!);
        return "<script>" + reader.ReadToEnd() + "</script>";
    }

    async void Start(object sender, RoutedEventArgs args)
    {
        if (File.Exists(settings))
        {
            var saved = File.ReadAllLines(settings);
            if (saved.Length == 2 && int.TryParse(saved[1], out int s) && s is 55 or 78 or 116)
                (coat, size) = (saved[0] is "orange" or "calico" ? saved[0] : "black", s);
        }
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!);
        tray.Text = "猫猫光标";
        tray.ContextMenuStrip = menu;
        tray.DoubleClick += (_, _) => Toggle();
        tray.Visible = true;
        BuildMenu();
        var env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(folder, "WebView2"));
        if (closing) return;
        await view.EnsureCoreWebView2Async(env);
        if (closing) return;
        var web = view.CoreWebView2;
        web.Settings.AreDevToolsEnabled = web.Settings.AreDefaultContextMenusEnabled = false;
        web.ProcessFailed += (_, e) => Fail("WebView2 运行异常 " + e.ProcessFailedKind);
        web.WebMessageReceived += (_, e) => Status(e.TryGetWebMessageAsString());
        web.NavigateToString("""
            <!doctype html><meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'">
            <style>body{margin:0;overflow:hidden}canvas{position:absolute;width:300px;height:300px;pointer-events:none}</style>
            <canvas></canvas>
            <script>
            window.webkit = {messageHandlers:{status:{postMessage: m => chrome.webview.postMessage(m)}}};
            window.addEventListener('resize', () => {stopCat(); chrome.webview.postMessage('resize')});
            window.chrome.webview.addEventListener('message', e => {
                if (e.data === 'stop') stopCat();
                else input(...e.data);
            });
            </script>
            """ + Script("cat") + Script("calico") + Script("yarn") + Script("desktop"));
    }

    void Status(string message)
    {
        if (closing) return;
        if (message == "ready")
        {
            ready = true;
            if (test) { Test(); return; }
            using var started = new EventWaitHandle(false, EventResetMode.ManualReset, Signal(Environment.ProcessId) + ".Ready");
            guard = Process.Start(Environment.ProcessPath!, "--guard " + Environment.ProcessId)!;
            guard.Exited += (_, _) => Dispatcher.BeginInvoke(() => Fail("指针恢复进程已退出"));
            guard.EnableRaisingEvents = true;
            if (!started.WaitOne(5000)) { Fail("指针恢复进程启动超时"); return; }
            hook = SetWindowsHookEx(14, callback, GetModuleHandle(null), 0);
            if (hook == IntPtr.Zero) { Fail("无法监听鼠标"); return; }
            if (!paused) { timer.Start(); Move(Forms.Cursor.Position); }
        }
        else if (message == "resize")
        {
            previous = null;
            if (ready && !test && !paused) Move(Forms.Cursor.Position);
        }
        else if (message == "drawn")
        {
            drawn = true;
            if (!test && !paused && !active.WaitOne(0)) Apply();
        }
        else if (message.StartsWith("fps ")) tray.Text = "猫猫光标 · " + message;
        else Fail(message);
    }

    void Apply()
    {
        if (guard == null || guard.HasExited) throw new Exception("指针恢复进程未就绪");
        active.Set();
        Laser.Apply(dragging);
    }

    void BuildMenu()
    {
        menu.Items.Clear();
        void Choice(string text, string c, int s, bool selected)
        {
            var item = new Forms.ToolStripMenuItem(text) { Checked = selected };
            item.Click += (_, _) => {
                coat = c;
                size = s;
                File.WriteAllLines(settings, new[] { coat, size.ToString() });
                previous = null;
                BuildMenu();
            };
            menu.Items.Add(item);
        }
        Choice("黑猫", "black", size, coat == "black");
        Choice("橘猫", "orange", size, coat == "orange");
        Choice("三花猫", "calico", size, coat == "calico");
        menu.Items.Add(new Forms.ToolStripSeparator());
        foreach (var (text, s) in new[] { ("小",55), ("中",78), ("大",116) })
            Choice(text, coat, s, size == s);
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(paused ? "恢复猫猫光标" : "暂停并恢复系统指针", null, (_, _) => Toggle());
        menu.Items.Add("退出", null, (_, _) => Close());
    }

    void Toggle()
    {
        if (test) return;
        paused = !paused;
        dragging = false;
        previous = origin = null;
        if (paused)
        {
            timer.Stop();
            Restore();
            if (ready) view.CoreWebView2.PostWebMessageAsString("stop");
            Hide();
        }
        else
        {
            Show();
            if (ready) { timer.Start(); Move(Forms.Cursor.Position); if (drawn) Apply(); }
        }
        BuildMenu();
    }

    IntPtr Mouse(int code, IntPtr msg, IntPtr data)
    {
        if (code >= 0 && !paused && !closing && (int)msg != 0x200)
        {
            var point = Marshal.PtrToStructure<Point>(data);
            int delta = Marshal.ReadInt32(data, 8) >> 16;
            int kind = (int)msg;
            Dispatcher.BeginInvoke(() => {
                if (paused || closing) return;
                switch (kind)
                {
                    case 0x201: origin = point; Send(point, "left"); break;
                    case 0x202: ReleaseBall(point); break;
                    case 0x204: Send(point, "right"); break;
                    case 0x207: Send(point, "both"); break;
                    case 0x20A: Send(point, "scroll", 0, -delta); break;
                    case 0x20E: Send(point, "scroll", delta, 0); break;
                }
            });
        }
        return CallNextHookEx(IntPtr.Zero, code, msg, data);
    }

    void ReleaseBall(Point p)
    {
        origin = null;
        if (!dragging) return;
        dragging = false;
        Apply();
        Send(p, "drop");
    }

    void Move(Point p)
    {
        if (origin is Point start)
        {
            if (GetAsyncKeyState(1) >= 0) ReleaseBall(p);
            else if (!dragging && Math.Pow(p.X-start.X,2) + Math.Pow(p.Y-start.Y,2) >= 9)
            {
                dragging = true;
                if (drawn) Apply();
                Send(p, "drag");
            }
        }
        if (previous != p) Send(p, "");
    }

    void Position(Point p)
    {
        var screen = Forms.Screen.FromPoint(p).Bounds;
        if (screen == bounds) return;
        bounds = screen;
        SetWindowPos(handle, new IntPtr(-1), bounds.X, bounds.Y, bounds.Width, bounds.Height, 0x10);
    }

    void Send(Point p, string action, int dx = 0, int dy = 0)
    {
        Position(p);
        previous = p;
        var dpi = System.Windows.Media.VisualTreeHelper.GetDpi(this);
        view.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new object[] {
            (p.X-bounds.X)/dpi.DpiScaleX, (p.Y-bounds.Y)/dpi.DpiScaleY,
            coat, size/100.0, action, dx, dy }));
    }

    async void Test()
    {
        var p = new Point(bounds.X + bounds.Width/2, bounds.Y + bounds.Height/2);
        foreach (string action in new[] { "", "left", "right", "both", "scroll", "drag", "", "drop" })
        {
            p.Offset(10, 5);
            Send(p, action, 0, 120);
            await System.Threading.Tasks.Task.Delay(180);
            if (closing) return;
            if (action == "drag" && await view.CoreWebView2.ExecuteScriptAsync("held && !!yarn") != "true")
                throw new Exception("drag failed");
        }
        var result = await view.CoreWebView2.ExecuteScriptAsync(
            "[innerWidth,innerHeight,devicePixelRatio,!held && !!yarn && ctx.getImageData(0,0,canvas.width,canvas.height).data.some(v=>v)]");
        if (!drawn || !result.EndsWith("true]")) throw new Exception(result);
        // Check the composited WPF layer, including its transparent background.
        var layer = new System.Windows.Media.Imaging.RenderTargetBitmap(
            (int)view.ActualWidth, (int)view.ActualHeight, 96, 96, System.Windows.Media.PixelFormats.Pbgra32);
        layer.Render(view);
        var pixels = new byte[layer.PixelWidth * layer.PixelHeight * 4];
        layer.CopyPixels(pixels, layer.PixelWidth * 4, 0);
        int visible = 0;
        for (int i = 3; i < pixels.Length; i += 4) if (pixels[i] > 0) visible++;
        if (visible < 10 || visible > 90000) throw new Exception("Unexpected visible pixels " + visible);
        if ((GetWindowLong(handle, -20) & 0x08000020) != 0x08000020)
            throw new Exception("Overlay accepts input");
        File.WriteAllText(Path.Combine(folder, "test.log"), result + " visible pixels " + visible);
        Close();
    }
}
