using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace ProjectUai.Bridge;

// The icon near the clock, shown only while "Keep running when closed" is on.
// Visible says whether Windows accepted it; the window never hides without it.
internal sealed class TrayIcon : IDisposable
{
    private const int CallbackMessage = 0x8000 + 41, Add = 0, Modify = 1, Delete = 2;
    private const int FlagMessage = 1, FlagIcon = 2, FlagTip = 4, FlagInfo = 16;
    private const int LeftUp = 0x0202, RightUp = 0x0205, BalloonClick = 0x0405;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct Data
    {
        public int Size; public nint Window; public int Id, Flags, Message; public nint Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
        public int State, StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
        public int Version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string InfoTitle;
        public int InfoFlags; public Guid Item; public nint BalloonIcon;
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "Shell_NotifyIconW")] private static extern bool Notify(int action, ref Data data);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "ExtractIconExW")] private static extern int ExtractIcon(string file, int index, out nint large, out nint small, int count);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "RegisterWindowMessageW")] private static extern int RegisterMessage(string name);
    [DllImport("user32.dll")] private static extern bool DestroyIcon(nint icon);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint window);

    private readonly nint window;
    private readonly HwndSource? source;
    private readonly int taskbarCreated = RegisterMessage("TaskbarCreated");
    private nint icon;
    private string tip = "UAI Bridge";
    internal bool Visible { get; private set; }
    internal event Action? Opened, MenuRequested, MessageOpened;

    internal TrayIcon(Window owner)
    {
        window = new WindowInteropHelper(owner).Handle;
        source = HwndSource.FromHwnd(window);
        source?.AddHook(OnMessage);
        if (Environment.ProcessPath is { } program && ExtractIcon(program, 0, out nint large, out nint small, 1) > 0)
        {
            icon = small != 0 ? small : large;
            if (small != 0 && large != 0) DestroyIcon(large);
        }
    }

    private Data New(int flags) => new() { Size = Marshal.SizeOf<Data>(), Window = window, Id = 1, Flags = flags, Message = CallbackMessage,
        Icon = icon, Tip = tip, Info = "", InfoTitle = "" };

    internal bool Show()
    {
        if (Visible || icon == 0) return Visible;
        var data = New(FlagMessage | FlagIcon | FlagTip);
        return Visible = Notify(Add, ref data);
    }

    internal void Hide()
    {
        if (!Visible) return;
        var data = New(0);
        Notify(Delete, ref data); Visible = false;
    }

    internal void SetTip(string text)
    {
        if (text.Length > 120) text = text[..120];
        if (tip == text) return;
        tip = text;
        if (!Visible) return;
        var data = New(FlagTip); Notify(Modify, ref data);
    }

    internal void Say(string title, string text)
    {
        if (!Visible) return;
        var data = New(FlagInfo);
        data.InfoTitle = title.Length > 60 ? title[..60] : title; data.Info = text.Length > 250 ? text[..250] : text; data.InfoFlags = 1;
        Notify(Modify, ref data);
    }

    // Windows closes the menu on an outside click only for the foreground window.
    internal void TakeFocus() => SetForegroundWindow(window);

    private nint OnMessage(nint handle, int message, nint id, nint value, ref bool handled)
    {
        if (message == taskbarCreated && Visible) { Visible = false; Show(); }
        if (message != CallbackMessage) return 0;
        handled = true;
        switch ((int)value)
        {
            case LeftUp: Opened?.Invoke(); break;
            case RightUp: MenuRequested?.Invoke(); break;
            case BalloonClick: MessageOpened?.Invoke(); break;
        }
        return 0;
    }

    public void Dispose()
    {
        Hide();
        source?.RemoveHook(OnMessage);
        if (icon != 0) { DestroyIcon(icon); icon = 0; }
    }
}
