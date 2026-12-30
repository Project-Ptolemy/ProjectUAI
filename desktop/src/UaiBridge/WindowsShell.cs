using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using Microsoft.Win32;

namespace ProjectUai.Bridge;

// Small Windows features the window uses directly. Each one is optional: if
// Windows refuses it, the app keeps working without it.
internal static class WindowsShell
{
    private const int WmGetMinMaxInfo = 0x0024;

    [StructLayout(LayoutKind.Sequential)] private struct NativePoint { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] private struct NativeRect { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] private struct MinMaxInfo { public NativePoint Reserved, MaxSize, MaxPosition, MinTrackSize, MaxTrackSize; }
    [StructLayout(LayoutKind.Sequential)] private struct MonitorInfo { public int Size; public NativeRect Monitor, Work; public int Flags; }
    [StructLayout(LayoutKind.Sequential)] private struct FlashInfo { public int Size; public nint Window; public int Flags, Count, Timeout; }

    [DllImport("user32.dll")] private static extern nint MonitorFromWindow(nint window, int flags);
    [DllImport("user32.dll", EntryPoint = "GetMonitorInfoW")] private static extern bool GetMonitorInfo(nint monitor, ref MonitorInfo info);
    [DllImport("user32.dll")] private static extern bool FlashWindowEx(ref FlashInfo info);
    [DllImport("dwmapi.dll")] private static extern int DwmSetWindowAttribute(nint window, int attribute, ref int value, int size);

    // The window draws its own title bar. Without this, Windows would maximize it
    // over the taskbar.
    internal static void Attach(Window window)
    {
        nint handle = new WindowInteropHelper(window).Handle;
        HwndSource.FromHwnd(handle)?.AddHook((nint source, int message, nint _, nint data, ref bool handled) =>
        {
            if (message == WmGetMinMaxInfo && LimitToWorkArea(window, source, data)) handled = true;
            return 0;
        });
        try
        {
            int round = 2;
            _ = DwmSetWindowAttribute(handle, 33, ref round, sizeof(int));
        }
        catch (Exception error) when (error is DllNotFoundException or EntryPointNotFoundException) { }
    }

    private static bool LimitToWorkArea(Window window, nint handle, nint data)
    {
        var monitor = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetMonitorInfo(MonitorFromWindow(handle, 2), ref monitor)) return false;
        var info = Marshal.PtrToStructure<MinMaxInfo>(data);
        var (work, area) = (monitor.Work, monitor.Monitor);
        info.MaxPosition = new() { X = work.Left - area.Left, Y = work.Top - area.Top };
        info.MaxSize = new() { X = work.Right - work.Left, Y = work.Bottom - work.Top };
        // A window that covers the whole screen keeps a hidden taskbar from sliding in.
        if (info.MaxSize.X == area.Right - area.Left && info.MaxSize.Y == area.Bottom - area.Top) info.MaxSize.Y--;
        var scale = HwndSource.FromHwnd(handle)?.CompositionTarget?.TransformToDevice ?? System.Windows.Media.Matrix.Identity;
        info.MinTrackSize = new() { X = (int)Math.Ceiling(window.MinWidth * scale.M11), Y = (int)Math.Ceiling(window.MinHeight * scale.M22) };
        Marshal.StructureToPtr(info, data, false);
        return true;
    }

    // Blinks the taskbar button until the window is opened.
    internal static void AskForAttention(Window window)
    {
        if (window.IsActive) return;
        var info = new FlashInfo { Size = Marshal.SizeOf<FlashInfo>(), Window = new WindowInteropHelper(window).Handle, Flags = 2 | 12, Count = 3 };
        FlashWindowEx(ref info);
    }
}

// The current user's own list of programs that open at sign-in. Nothing is
// written unless the person turns the setting on.
internal static class SignInStart
{
    // Without dashes, so an older download hands over to the installed update.
    internal const string Argument = "background";
    internal const string EnvironmentName = "UAI_DESKTOP_LAUNCH";
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run", ValueName = "UAI Bridge";

    private static bool Refused(Exception error) => error is IOException or UnauthorizedAccessException or System.Security.SecurityException or ObjectDisposedException;
    internal static string Command(string executable) => "\"" + executable + "\" " + Argument;

    internal static bool IsOn(string key = RunKey)
    {
        try { using var run = Registry.CurrentUser.OpenSubKey(key); return run?.GetValue(ValueName) is string { Length: > 0 }; }
        catch (Exception error) when (Refused(error)) { return false; }
    }

    internal static bool Set(bool on, string executable, string key = RunKey)
    {
        try
        {
            using var run = Registry.CurrentUser.CreateSubKey(key);
            if (on) run.SetValue(ValueName, Command(executable)); else run.DeleteValue(ValueName, false);
            return true;
        }
        catch (Exception error) when (Refused(error)) { return false; }
    }

    // The app may have been moved since the setting was turned on.
    internal static void Refresh(string executable)
    {
        if (!IsOn()) return;
        try
        {
            using var run = Registry.CurrentUser.OpenSubKey(RunKey);
            if (run?.GetValue(ValueName) as string == Command(executable)) return;
        }
        catch (Exception error) when (Refused(error)) { return; }
        Set(true, executable);
    }
}
