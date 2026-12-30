using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace ProjectUai.Bridge;

// Renders every page in fixed states to PNG files, in both color modes, for a
// person to inspect. Nothing starts, and no preference is read or saved.
internal static class DesktopPreview
{
    internal static bool IsMode(string argument) => argument is "--render-preview" or "--render-preview-compact" or "--render-preview-narrow";

    internal static void Render(MainWindow window, BridgeProcess bridge, string mode, string path)
    {
        Emblem.Still = true;
        window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = -30000; window.Top = -30000; window.ShowInTaskbar = false; window.ShowActivated = false;
        if (mode == "--render-preview-narrow") { window.Width = 640; window.Height = 600; }
        else if (mode == "--render-preview-compact") { window.Width = 870; window.Height = 650; }
        window.Loaded += async (_, _) =>
        {
            try
            {
                await window.Model.InitializeAsync();
                await RenderAsync(window, bridge, mode, Path.GetFullPath(path));
            }
            catch (Exception) { Environment.ExitCode = 1; }
            finally { bridge.ShowPreview("Stopped", "", SessionSummary.Empty); await window.RequestCloseAsync(); }
        };
    }

    private static async Task RenderAsync(MainWindow window, BridgeProcess bridge, string mode, string path)
    {
        var application = Application.Current;
        string directory = Path.GetDirectoryName(path)!, name = Path.GetFileNameWithoutExtension(path);
        async Task Page(string suffix, int page, bool bottom = false)
        {
            window.Model.SelectedPage = page;
            if (bottom) window.PageScroll.ScrollToBottom(); else window.PageScroll.ScrollToTop();
            await Task.Delay(60);
            Capture(window, Path.Combine(directory, name + suffix + ".png"));
        }
        SessionSummary Session(int running, int completed, int approvals = 0, string status = "Ready") => new(1, running, completed, 0, TimeSpan.Zero,
            [new("Claude Code", running)], new("Natural Disaster Survival", "Player", status, running > 0, "Kilo", "Kilo Auto Free", "Faster round timer", 4, running, approvals, 0, 48210));

        Appearance.Apply(application, Appearance.Dark);
        await Page("", BridgeViewModel.HomePage);
        if (mode == "--render-preview")
        {
            bridge.ShowPreview("Waiting for Roblox", "Run Project UAI in your game to connect.", new(1, 0, 0, 0, TimeSpan.Zero, [], null), TimeSpan.FromMinutes(3));
            await Page("-waiting", BridgeViewModel.HomePage);
        }
        bridge.ShowPreview("Connected to Roblox", "Your chat is open in Cowork and in the game.", Session(0, 0), TimeSpan.FromMinutes(18));
        bridge.ShowPreview("Connected to Roblox", "Your chat is open in Cowork and in the game.", Session(0, 6), TimeSpan.FromMinutes(134));
        await Page("-connected", BridgeViewModel.HomePage);
        window.Model.ClineEnabled = false;
        await Page("-connections", BridgeViewModel.ConnectionsPage);
        await Page("-connections-bottom", BridgeViewModel.ConnectionsPage, bottom: true);
        window.Model.ClineEnabled = true;
        bridge.ShowPreview("Connected to Roblox", "", Session(1, 7, status: "Reading 3 scripts"), TimeSpan.FromMinutes(135));
        if (mode == "--render-preview") await Page("-working", BridgeViewModel.HomePage);
        bridge.ShowPreview("Connected to Roblox", "", Session(1, 7, 1), TimeSpan.FromMinutes(136));
        if (mode == "--render-preview") await Page("-attention", BridgeViewModel.HomePage);
        await Page("-activity", BridgeViewModel.ActivityPage);
        await Page("-settings", BridgeViewModel.SettingsPage);
        await Page("-settings-bottom", BridgeViewModel.SettingsPage, bottom: true);
        Appearance.Apply(application, Appearance.Light);
        await Page("-light", BridgeViewModel.HomePage);
        if (mode != "--render-preview") return;
        await Page("-light-connections", BridgeViewModel.ConnectionsPage);
        await Page("-light-activity", BridgeViewModel.ActivityPage);
        await Page("-light-settings", BridgeViewModel.SettingsPage);
        bridge.ShowPreview("Could not start", "Port 28791 is used by another program. Close it, then try again.", SessionSummary.Empty);
        await Page("-light-problem", BridgeViewModel.HomePage);
    }

    private static void Capture(MainWindow window, string path)
    {
        window.UpdateLayout();
        var content = (FrameworkElement)window.Content;
        var bitmap = new RenderTargetBitmap((int)Math.Ceiling(content.RenderSize.Width), (int)Math.Ceiling(content.RenderSize.Height), 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(content);
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var file = File.Create(path); encoder.Save(file);
    }
}
