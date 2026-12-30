using System.ComponentModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Input;
using System.Windows.Threading;

namespace ProjectUai.Bridge;

// The window declares presentation. This model owns application operations and
// preferences; BridgeProcess and DesktopUpdater retain their process/cache logic.
// BridgeViewModel.Display.cs holds the words and tones the pages show.
internal sealed partial class BridgeViewModel : INotifyPropertyChanged, IDisposable
{
    internal const int PageCount = 4, HomePage = 0, ConnectionsPage = 1, ActivityPage = 2, SettingsPage = 3;
    private static readonly TimeSpan ActiveInterval = TimeSpan.FromMilliseconds(1500), HiddenInterval = TimeSpan.FromSeconds(5);
    private readonly BridgeProcess bridge;
    private readonly DesktopUpdater updater;
    private readonly Dispatcher dispatcher;
    private readonly bool offline;
    private readonly CancellationTokenSource lifetime = new();
    private readonly DispatcherTimer timer;
    private readonly List<AsyncDesktopCommand> asyncCommands = [];
    private readonly List<DesktopCommand> commands = [];
    private DesktopPreferences preferences;
    private NodeInstallation? runtime;
    private TunnelInstallations tunnelInstallations = TunnelInstallations.Unknown("Checking installed apps.");
    private Task? initialization;
    private DateTime nextUpdateCheck = DateTime.MinValue;
    private DateTime? lastUpdateCheck;
    internal const string ResumeEnvironment = "UAI_DESKTOP_RESUME";
    private bool busy, installing, detecting, setupFailed, checkingInstallations, checkingUpdates, refreshing, checkingBridge, exiting, disposed, compact;
    private int selectedPage, setupProgress = -1;
    private string nodeState = "Checking Node.js", nodeDetail = "Looking for Node.js on your computer.", notice = "";
    // The last reading the activity log has seen.
    private SessionSummary seenSession = SessionSummary.Empty;
    private string seenState = "Stopped", seenBridgeVersion = "";
    private bool seenConnected, seenReady;
    private int delivered, failures;

    internal BridgeViewModel(BridgeProcess bridge, DesktopUpdater updater, bool offline, Dispatcher dispatcher,
        Func<bool, Task> requestClose)
    {
        this.bridge = bridge; this.updater = updater; this.offline = offline; this.dispatcher = dispatcher;
        preferences = offline ? new() : DesktopPreferences.Load();
        seenReady = updater.ReadyToRestart;
        StartCommand = Async(PrimaryAsync, () => CanStart || CanInstall);
        StopCommand = Async(StopAsync, () => CanStop);
        RestartCommand = Async(RestartAsync, () => CanRestart);
        InstallNodeCommand = Async(InstallNodeAsync, () => CanInstall);
        RecheckNodeCommand = Async(FindNodeAsync, () => CanRecheck);
        RefreshInstallationsCommand = Async(RefreshTunnelInstallationsAsync, () => CanRefreshInstallations);
        UpdateCommand = Async(() => IsUpdateReady ? requestClose(true) : CheckUpdatesAsync(true), () => CanUpdate);
        CheckBridgeCommand = Async(CheckBridgeUpdatesAsync, () => CanCheckBridge);
        CopyClientCommand = Async(() => Copy(Loader, "Script copied. Paste it into your executor in Roblox and run it."), () => !IsExiting);
        CopyFullClientCommand = Async(CopyFullClientAsync, () => !IsExiting);
        CopyReportCommand = Async(() => Copy(BuildReport(), "Report copied. It holds states and versions only, no chat, names or keys."), () => !IsExiting);
        ClearActivityCommand = Command(_ => { Activity.Clear(); Refresh(); }, () => HasActivity);
        McpSetupCommand = Command(_ => OpenExternal(bridge.BrowserUrl + "&panel=mcp"), () => IsRunning && bridge.McpEnabled && !IsExiting);
        OpenCodeWebsiteCommand = Command(_ => OpenExternal("https://opencode.ai"));
        ClineWebsiteCommand = Command(_ => OpenExternal("https://docs.cline.bot/cline-cli/overview"));
        CopyClineSignInCommand = Async(() => Copy(ClineSignInText, "Command copied. Run it in PowerShell, then restart the bridge."), () => !IsExiting);
        NodeWebsiteCommand = Command(_ => OpenExternal(NodeRuntime.DownloadPage));
        OpenRobloxCommand = Command(_ => OpenExternal("roblox://", "Windows could not open Roblox. Install it, or open your game from the Roblox website."));
        HelpCommand = Command(_ => OpenExternal(BridgeProcess.Discord));
        ProjectCommand = Command(_ => OpenExternal("https://github.com/Project-Ptolemy/ProjectUAI"));
        ReleaseNotesCommand = Command(_ => OpenExternal("https://github.com/Project-Ptolemy/ProjectUAI/releases/tag/v" + (updater.AvailableVersion ?? Version)));
        DismissNoticeCommand = Command(_ => SetNotice(""));
        NavigateCommand = Command(value => { if (int.TryParse(value?.ToString(), out int page)) SelectedPage = page; });
        timer = new DispatcherTimer(ActiveInterval, DispatcherPriority.Background, OnTick, dispatcher);
        timer.Stop();
        bridge.Changed += OnChanged; updater.Changed += OnChanged;
    }

    public event PropertyChangedEventHandler? PropertyChanged;
    // Raised once when a new approval or question starts waiting.
    internal event Action? AttentionNeeded;
    public string Version => DesktopUpdater.CurrentVersion;
    public int SelectedPage
    {
        get => selectedPage;
        set
        {
            if (value is < 0 or >= PageCount || selectedPage == value) return;
            selectedPage = value;
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(SelectedPage)));
            Refresh();
        }
    }
    public bool IsCompact { get => compact; set { if (compact == value) return; compact = value; Refresh(); } }
    public bool IsRunning => bridge.BrowserUrl is not null;
    public bool IsConnected => bridge.State == "Connected to Roblox";
    public bool IsBusy => busy || exiting;
    public bool IsInstalling => installing;
    public bool IsExiting => exiting;
    public bool IsUpdateReady => updater.ReadyToRestart;
    public bool HasNotice => notice.Length > 0;
    public string Notice => notice;
    public bool CanStart => !IsBusy && !installing && !detecting && (runtime is not null || IsRunning);
    public bool CanStop => IsRunning && !IsBusy;
    public bool CanRestart => NeedsRestart && !IsBusy && !Session.Working;
    public bool CanInstall => !installing && !detecting && !IsBusy && runtime is null;
    public bool CanRecheck => !installing && !detecting && !IsBusy;
    public bool CanRefreshInstallations => !checkingInstallations && !detecting && !installing && !exiting;
    // An update closes the bridge too, so it waits for a reply in progress.
    public bool CanUpdate => !IsBusy && !installing && !detecting && !checkingUpdates && (!IsUpdateReady || !Session.Working);
    public bool CanCheckBridge => IsRunning && !IsBusy && !checkingBridge;
    // Switches can change while the bridge runs. They apply after a restart.
    public bool CanConfigure => !IsBusy;
    public bool OpenCodeEnabled { get => preferences.OpenCodeEnabled; set { if (CanConfigure) Save(preferences with { OpenCodeEnabled = value }); } }
    public bool McpEnabled { get => preferences.McpEnabled; set { if (CanConfigure) Save(preferences with { McpEnabled = value }); } }
    public bool KiloEnabled { get => preferences.KiloEnabled; set { if (CanConfigure) Save(preferences with { KiloEnabled = value }); } }
    public bool ClineEnabled { get => preferences.ClineEnabled; set { if (CanConfigure) Save(preferences with { ClineEnabled = value }); } }
    public bool OpenBrowserOnStart { get => preferences.OpenBrowser; set => Save(preferences with { OpenBrowser = value }); }
    public bool AutomaticAppUpdates { get => preferences.AutomaticAppUpdates; set => Save(preferences with { AutomaticAppUpdates = value }); }
    public bool StartOnLaunch { get => preferences.StartOnLaunch; set => Save(preferences with { StartOnLaunch = value }); }
    public bool KeepRunning { get => preferences.KeepRunning; set => Save(preferences with { KeepRunning = value }); }
    // Windows keeps this one, so the switch always shows what Windows will do.
    public bool OpenAtSignIn
    {
        get => !offline && SignInStart.IsOn();
        set
        {
            if (!offline && !SignInStart.Set(value, DesktopUpdater.InstallationExecutable)) SetNotice("Windows did not save this setting. Try again.");
            Refresh();
        }
    }
    internal string AppearanceChoice => Appearance.Normalize(preferences.Appearance);
    private void SetAppearance(string choice)
    {
        Save(preferences with { Appearance = choice });
        if (System.Windows.Application.Current is { } application) Appearance.Apply(application, choice);
    }
    public ICommand StartCommand { get; }
    public ICommand StopCommand { get; }
    public ICommand RestartCommand { get; }
    public ICommand InstallNodeCommand { get; }
    public ICommand RecheckNodeCommand { get; }
    public ICommand RefreshInstallationsCommand { get; }
    public ICommand UpdateCommand { get; }
    public ICommand CheckBridgeCommand { get; }
    public ICommand CopyClientCommand { get; }
    public ICommand CopyFullClientCommand { get; }
    public ICommand CopyReportCommand { get; }
    public ICommand ClearActivityCommand { get; }
    public ICommand McpSetupCommand { get; }
    public ICommand OpenCodeWebsiteCommand { get; }
    public ICommand ClineWebsiteCommand { get; }
    public ICommand CopyClineSignInCommand { get; }
    public ICommand NodeWebsiteCommand { get; }
    public ICommand OpenRobloxCommand { get; }
    public ICommand HelpCommand { get; }
    public ICommand ProjectCommand { get; }
    public ICommand ReleaseNotesCommand { get; }
    public ICommand NavigateCommand { get; }
    public ICommand DismissNoticeCommand { get; }

    private AsyncDesktopCommand Async(Func<Task> action, Func<bool> canExecute)
    {
        var command = new AsyncDesktopCommand(action, canExecute, _ => SetNotice("The action could not finish. Please try again."));
        asyncCommands.Add(command); return command;
    }
    private DesktopCommand Command(Action<object?> action, Func<bool>? canExecute = null)
    {
        var command = new DesktopCommand(action, canExecute); commands.Add(command); return command;
    }
    private void Save(DesktopPreferences next)
    {
        if (preferences == next) return;
        bool updatesEnabled = !preferences.AutomaticAppUpdates && next.AutomaticAppUpdates;
        preferences = next;
        if (!offline)
        {
            try { preferences.Save(); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            { SetNotice("This setting works now, but Windows did not save it for next time."); }
        }
        if (updatesEnabled) nextUpdateCheck = DateTime.MinValue;
        Refresh();
    }
    internal void SetNotice(string message, bool brief = false)
    {
        if (disposed) return;
        notice = message; noticeUntil = brief ? DateTime.UtcNow.AddSeconds(7) : null; Refresh();
    }
    private DateTime? noticeUntil;
    private void OnChanged()
    {
        if (disposed || dispatcher.HasShutdownStarted) return;
        if (dispatcher.CheckAccess()) Follow();
        else dispatcher.BeginInvoke(DispatcherPriority.DataBind, new Action(Follow));
    }
    // Compares the new reading with the last one, notes what happened, then redraws.
    private void Follow()
    {
        if (disposed) return;
        string state = bridge.State;
        var session = bridge.Session;
        if (state != seenState)
        {
            if (IsRunning && seenState is "Starting") Activity.Add("Bridge started", "", "good");
            else if (state == "Stopped" && seenState is not ("Stopped" or "Starting")) Activity.Add("Bridge stopped");
            else if (state is "Could not start" or "Could not connect") Activity.Add(state == "Could not start" ? "The bridge could not start" : "The bridge stopped by itself", bridge.Detail, "bad");
        }
        // A short gap in the readings is not a disconnect.
        if (!IsRunning) { seenSession = SessionSummary.Empty; seenConnected = false; seenBridgeVersion = ""; }
        else if (state != "Reconnecting")
        {
            Activity.Follow(seenSession, session, seenConnected, IsConnected);
            delivered += Math.Max(0, session.Completed - seenSession.Completed); failures += Math.Max(0, session.Failed - seenSession.Failed);
            if (session.Waiting > seenSession.Waiting) AttentionNeeded?.Invoke();
            if (seenBridgeVersion.Length > 0 && bridge.BridgeVersion != seenBridgeVersion) Activity.Add("Bridge updated to " + bridge.BridgeVersion, "", "good");
            seenSession = session; seenConnected = IsConnected; seenBridgeVersion = bridge.BridgeVersion;
        }
        seenState = state;
        if (updater.ReadyToRestart && !seenReady) Activity.Add("Version " + updater.AvailableVersion + " is ready to install", "", "busy");
        seenReady = updater.ReadyToRestart;
        Refresh();
    }
    private void Refresh()
    {
        if (disposed) return;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(string.Empty));
        foreach (var command in asyncCommands) command.Refresh();
        foreach (var command in commands) command.Refresh();
    }
    public Task InitializeAsync() => initialization ??= InitializeCoreAsync();
    private async Task InitializeCoreAsync()
    {
        await FindNodeAsync();
        if (disposed || exiting) return;
        if (offline) return;
        timer.Start();
        SignInStart.Refresh(DesktopUpdater.InstallationExecutable);
        if ((StartOnLaunch || LaunchedAtSignIn || Resuming) && runtime is not null) await StartAsync(openBrowser: !LaunchedAtSignIn && !Resuming);
        await CheckUpdatesAsync();
    }
    // Set by Program: opened by Windows at sign-in, or reopened by an update while the bridge was on.
    internal bool LaunchedAtSignIn { get; init; }
    internal bool Resuming { get; init; }
    // A hidden or minimized window needs fewer readings and no redraws.
    internal void SetOnScreen(bool visible)
    {
        if (disposed || onScreen == visible) return;
        onScreen = visible; timer.Interval = visible ? ActiveInterval : HiddenInterval;
        if (visible) Refresh();
    }
    private bool onScreen = true;
    private async void OnTick(object? sender, EventArgs args)
    {
        if (noticeUntil is { } until && DateTime.UtcNow >= until) SetNotice("");
        if (refreshing || busy || disposed || exiting) return;
        refreshing = true;
        try
        {
            await bridge.RefreshAsync();
            // Running times move on even when nothing else changed.
            if (IsRunning && onScreen) Refresh();
            if (!exiting && DateTime.UtcNow >= nextUpdateCheck) await CheckUpdatesAsync();
        }
        catch (Exception) { SetNotice("The connection could not be checked. Stop the bridge and start it again."); }
        finally { refreshing = false; }
    }
    private async Task FindNodeAsync()
    {
        if (installing || detecting || exiting) return;
        detecting = true; nodeState = "Checking Node.js"; Refresh();
        try
        {
            runtime = await NodeRuntime.FindAsync(lifetime.Token);
            if (exiting) return;
            nodeState = runtime is null ? "Node.js is missing" : "Node.js " + runtime.Version;
            nodeDetail = runtime is null ? "The bridge runs on it. The app can install it for your account."
                : runtime.Managed ? "Installed by this app for your account." : "Installed on your computer.";
            if (runtime is not null) setupFailed = false;
        }
        catch (OperationCanceledException) { }
        catch (Exception) { nodeState = "Could not check Node.js"; nodeDetail = "Check again, or install it from its official website."; }
        finally { detecting = false; Refresh(); }
        if (!exiting && !disposed) await RefreshTunnelInstallationsAsync();
    }
    internal async Task RefreshTunnelInstallationsAsync()
    {
        if (!CanRefreshInstallations) return;
        checkingInstallations = true; Refresh();
        try
        {
            var found = await TunnelInstallations.FindAsync(runtime, lifetime.Token);
            if (!exiting && !disposed) tunnelInstallations = found;
        }
        catch (OperationCanceledException) { }
        catch (Exception) { tunnelInstallations = TunnelInstallations.Unknown("Could not check installed apps. Refresh to try again."); }
        finally { checkingInstallations = false; Refresh(); }
    }
    private async Task InstallNodeAsync()
    {
        if (!CanInstall || offline) return;
        installing = true; setupFailed = false; setupProgress = -1; nodeState = "Setting up Node.js"; Refresh();
        try
        {
            runtime = await NodeRuntime.InstallAsync(new Progress<string>(message =>
            {
                if (exiting || disposed) return;
                nodeDetail = message; setupProgress = Percent(message); Refresh();
            }), lifetime.Token);
            if (!exiting) { nodeState = "Node.js " + runtime.Version; nodeDetail = "Installed by this app for your account."; Activity.Add("Node.js " + runtime.Version + " installed", "", "good"); }
        }
        catch (OperationCanceledException) { }
        catch (Exception error) { nodeState = "Node.js was not installed"; nodeDetail = error.Message; setupFailed = true; }
        finally { installing = false; Refresh(); }
        if (!exiting && !disposed) await RefreshTunnelInstallationsAsync();
    }
    internal async Task CheckUpdatesAsync(bool manual = false)
    {
        if (checkingUpdates || offline || exiting || (!manual && !AutomaticAppUpdates)) return;
        checkingUpdates = true; nextUpdateCheck = DateTime.UtcNow.AddMinutes(15); Refresh();
        try
        {
            await updater.CheckAsync(lifetime.Token, retryFailed: manual);
            if (updater.State is "Current" or "Ready") lastUpdateCheck = DateTime.Now;
        }
        catch (OperationCanceledException) { }
        catch (Exception) { SetNotice("The update check did not finish. You can keep using this version."); }
        finally { checkingUpdates = false; Refresh(); }
    }
    private async Task CheckBridgeUpdatesAsync()
    {
        if (!CanCheckBridge) return;
        checkingBridge = true; Refresh();
        try { await bridge.CheckUpdatesAsync(); }
        catch (IOException) { SetNotice("The bridge update check did not finish. It is tried again automatically."); }
        finally { checkingBridge = false; Refresh(); }
    }
    // One button takes a new computer from nothing to a running bridge.
    private async Task PrimaryAsync()
    {
        if (IsRunning) { OpenExternal(bridge.BrowserUrl!); return; }
        if (runtime is null) await InstallNodeAsync();
        await StartAsync();
    }
    public async Task StartAsync(bool openBrowser = true)
    {
        if (!CanStart || IsRunning) return;
        busy = true; SetNotice(""); Refresh();
        try
        {
            await bridge.StartAsync(preferences.BridgeOptions, lifetime.Token);
            if (!exiting && openBrowser && preferences.OpenBrowser) OpenExternal(bridge.BrowserUrl!);
        }
        catch (OperationCanceledException) { }
        catch (IOException) { /* BridgeProcess supplies the actionable status. */ }
        finally { busy = false; Refresh(); }
    }
    public async Task StopAsync()
    {
        if (!CanStop) return;
        busy = true; Refresh();
        try { await bridge.StopAsync(); }
        catch (Exception) { SetNotice("The bridge did not stop. Closing the app ends it."); }
        finally { busy = false; Refresh(); }
    }
    private async Task RestartAsync()
    {
        // The pairing changes with a restart, so an open Cowork tab is opened again.
        bool wasOpen = Session.Browsers > 0;
        await StopAsync();
        await StartAsync(openBrowser: false);
        if (wasOpen && bridge.BrowserUrl is { } url) OpenExternal(url);
    }
    private Task Copy(string text, string done)
    {
        // Another program can hold the clipboard for a moment.
        try { Clipboard.SetDataObject(text, true); SetNotice(done, brief: true); }
        catch (System.Runtime.InteropServices.ExternalException) { SetNotice("Another program is using the clipboard. Try again."); }
        return Task.CompletedTask;
    }
    private static int Percent(string message)
    {
        int end = message.EndsWith('%') ? message.Length - 1 : -1, start = end;
        while (start > 0 && char.IsAsciiDigit(message[start - 1])) start--;
        return end > start && int.TryParse(message.AsSpan(start, end - start), out int value) ? value : -1;
    }
    private async Task CopyFullClientAsync()
    {
        try
        {
            string root = await Task.Run(EmbeddedPayload.Prepare, lifetime.Token);
            string script = await File.ReadAllTextAsync(Path.Combine(root, "client", "uai.lua"), lifetime.Token);
            if (exiting || disposed) return;
            await Copy(script, "Full script copied. It is large, so pasting it can take a moment.");
        }
        catch (OperationCanceledException) { }
        catch (Exception) { SetNotice("The full script could not be copied. Try again, or use Copy script."); }
    }
    private void OpenExternal(string url, string failure = "Windows could not open the link. Set a default browser and try again.")
    {
        if (offline || exiting || disposed) return;
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (Exception error) when (error is Win32Exception or InvalidOperationException)
        { SetNotice(failure); }
    }
    internal async Task<bool> PrepareCloseAsync(bool applyUpdate)
    {
        if (exiting || (applyUpdate && (!CanUpdate || !IsUpdateReady))) return false;
        // The updated app starts from this environment and turns the bridge on again.
        Environment.SetEnvironmentVariable(ResumeEnvironment, applyUpdate && IsRunning ? "1" : null);
        exiting = true; timer.Stop(); if (!applyUpdate) lifetime.Cancel(); Refresh();
        try { await bridge.StopAsync(); }
        catch (Exception)
        {
            if (applyUpdate)
            {
                exiting = false; Environment.SetEnvironmentVariable(ResumeEnvironment, null);
                if (!offline) timer.Start();
                SetNotice("The bridge did not stop. Close and reopen the app to update.");
                return false;
            }
            // Program disposes the controller once the ordinary close settles.
        }
        if (applyUpdate && !await updater.ApplyOnExitAsync())
        {
            exiting = false; Environment.SetEnvironmentVariable(ResumeEnvironment, null);
            if (!offline) timer.Start();
            SetNotice("The update could not start. It is still downloaded, so you can try again.");
            return false;
        }
        lifetime.Cancel();
        return true;
    }
    public void Dispose()
    {
        if (disposed) return;
        disposed = true; lifetime.Cancel(); timer.Stop(); timer.Tick -= OnTick;
        bridge.Changed -= OnChanged; updater.Changed -= OnChanged; lifetime.Dispose();
    }
}
