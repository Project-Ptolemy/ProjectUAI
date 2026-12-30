using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

namespace ProjectUai.Bridge;

// Everything the pages read. Words and tones are decided here, so the pages only
// place them. A tone is good, busy, warn, bad or quiet.
internal sealed partial class BridgeViewModel
{
    internal const string Loader = "loadstring(game:HttpGet(\"https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai.lua\"))()";
    public string LoaderText => Loader;
    private SessionSummary Session => bridge.Session;
    private GameSummary? Game => IsConnected ? Session.Game : null;
    private static string Number(long value) => value.ToString("N0", CultureInfo.CurrentCulture);
    private static string Many(int count, string one, string many) => count == 1 ? "1 " + one : Number(count) + " " + many;
    internal static string Span(TimeSpan time) => time.TotalMinutes < 1 ? "just now" : time.TotalHours < 1 ? (int)time.TotalMinutes + " min"
        : time.TotalDays < 1 ? (int)time.TotalHours + " h " + time.Minutes + " min" : (int)time.TotalDays + " d " + time.Hours + " h";

    // Status ----------------------------------------------------------------
    public Mood Mood => IsBusy || installing ? Mood.Busy : bridge.State switch
    {
        "Starting" or "Stopping" => Mood.Busy,
        "Could not start" or "Could not connect" => Mood.Failed,
        "Waiting for Roblox" or "Reconnecting" => Mood.Waiting,
        "Connected to Roblox" => Session.Waiting > 0 ? Mood.Attention : Session.Working ? Mood.Working : Mood.Connected,
        _ => setupFailed ? Mood.Failed : Mood.Off
    };
    public string Headline => exiting ? "Closing" : installing ? "Setting up Node.js" : bridge.State == "Stopped" ? setupFailed ? "Setup did not finish" : "Ready to start" : Mood switch
    {
        Mood.Attention => "UAI needs your answer",
        Mood.Working => "UAI is working",
        Mood.Connected => "Connected to Roblox",
        _ => bridge.State
    };
    public string Summary => exiting ? "Stopping the bridge and everything it started." : installing || setupFailed && bridge.State == "Stopped" ? nodeDetail : bridge.State == "Stopped"
        ? runtime is null && !detecting ? "The first start downloads Node.js for your account. You need no administrator access."
            : "Start it, then run Project UAI in Roblox. Your chat opens in the browser."
        : Mood switch
        {
            Mood.Attention => Waiting() + " Answer in Cowork or in the game.",
            Mood.Working => Game?.Status is { } status && !status.Equals("Ready", StringComparison.OrdinalIgnoreCase) ? status : "You can keep playing. The answer appears in your chat.",
            _ => bridge.Detail
        };
    private string Waiting()
    {
        int approvals = Session.Game?.Approvals ?? 0, questions = Session.Game?.Questions ?? 0;
        return approvals > 0 && questions > 0 ? Many(approvals, "approval", "approvals") + " and " + Many(questions, "question", "questions") + " are waiting."
            : approvals > 0 ? approvals == 1 ? "1 approval is waiting." : approvals + " approvals are waiting."
            : questions == 1 ? "1 question is waiting." : questions + " questions are waiting.";
    }
    public string StartLabel => busy && bridge.State != "Stopping" ? "Starting..." : installing ? "Setting up..." : IsRunning ? "Open Cowork"
        : runtime is null && !detecting ? "Set up and start" : Mood == Mood.Failed ? "Try again" : "Start";
    public bool ShowRoblox => IsRunning && !IsConnected;
    public string ActivityLabel => exiting ? "Closing" : installing ? "Setting up" : busy ? bridge.State == "Stopping" ? "Stopping" : "Starting" : Mood switch
    { Mood.Attention => "Needs you", Mood.Working => "Working", Mood.Connected => "Connected", Mood.Waiting => bridge.State == "Reconnecting" ? "Reconnecting" : "Waiting for Roblox", Mood.Failed => "Problem", _ => "Off" };
    public string ActivityTone => Mood switch { Mood.Connected => "good", Mood.Working or Mood.Busy => "busy", Mood.Attention or Mood.Waiting => "warn", Mood.Failed => "bad", _ => "quiet" };
    public int SetupProgress => setupProgress;
    public bool HasSetupProgress => installing && setupProgress >= 0;

    // The way a message travels: browser, bridge, game.
    public string BrowserText => !IsRunning ? "Closed" : Session.Browsers == 0 ? "Not open" : Session.Browsers == 1 ? "Open" : "Open in " + Session.Browsers + " tabs";
    public string BrowserTone => IsRunning && Session.Browsers > 0 ? "good" : "quiet";
    public string BridgeText => IsRunning ? bridge.StartedAt is { } started && DateTime.UtcNow - started >= TimeSpan.FromMinutes(1) ? "On for " + Span(DateTime.UtcNow - started) : "On" : Mood == Mood.Failed ? "Not started" : "Off";
    public string BridgeTone => IsRunning ? "good" : Mood == Mood.Failed ? "bad" : "quiet";
    public string GameText => !IsRunning ? "Not connected" : IsConnected ? Game?.Name ?? "Connected" : "Waiting";
    public string GameTone => IsConnected ? Session.Working ? "busy" : "good" : IsRunning ? "warn" : "quiet";
    public string BrowserLink => BrowserTone;
    public string GameLink => IsConnected ? GameTone : "quiet";

    // The connected conversation.
    public bool HasGame => Game is not null;
    public string Conversation => Game?.Conversation ?? "New conversation";
    public string ModelLine => Game is not { } game ? "" : (game.Model, game.Provider) switch
    { ({ } model, { } provider) => model + " · " + provider, ({ } model, null) => model, (null, { } provider) => provider, _ => "No provider chosen yet" };
    public string GameLine => Game is not { } game ? "" : string.Join(" · ", new[] { game.Player, game.Name }.Where(text => text is not null));
    public string TokensText => Number(Game?.Tokens ?? 0);
    public string ConversationsText => Number(Game?.Conversations ?? 0);
    public string HelpersText => Number(Game?.Helpers ?? 0);

    // First steps ------------------------------------------------------------
    public bool StepNodeDone => runtime is not null;
    public bool StepStartDone => IsRunning;
    public string StepNodeText => runtime is null ? nodeDetail : nodeState + " is ready.";
    public string StepStartText => IsRunning ? "It is on. Keep this app open while you play." : "Choose Start above.";
    public bool ShowSteps => !IsConnected;

    // Connections --------------------------------------------------------------
    public bool NeedsRestart => IsRunning && bridge.ActiveOptions is { } active && active != preferences.BridgeOptions;
    public string RestartText => Session.Working ? "A reply is in progress. Restart when it is finished." : "The bridge restarts and Roblox connects again by itself.";
    private string Pending(bool enabled, bool? active) => !enabled ? active == true && IsRunning ? "Off after restart" : "Off" : !IsRunning ? "On" : "On after restart";
    private bool Current(bool enabled, bool? active) => enabled && IsRunning && active == true;
    public string McpStatus => !Current(McpEnabled, bridge.ActiveOptions?.McpEnabled) ? Pending(McpEnabled, bridge.ActiveOptions?.McpEnabled)
        : Session.Agents.Count == 0 ? "Ready" : Many(Session.Agents.Count, "agent connected", "agents connected");
    public string McpTone => Current(McpEnabled, bridge.ActiveOptions?.McpEnabled) ? "good" : "quiet";
    public string McpDetail => Session.Agents.Count == 0 ? "" : string.Join(", ", Session.Agents.Select(agent => agent.ActiveCalls > 0 ? agent.Name + " (working)" : agent.Name));

    public bool HasAgents => Session.Agents.Count > 0;

    private (string Status, string Tone) Tunnel(bool enabled, bool? active, bool? installed, string state) =>
        !Current(enabled, active) ? enabled && !IsRunning && installed == false ? ("Not installed", "warn") : (Pending(enabled, active), "quiet") : state switch
        {
            "ready" => ("Ready", "good"), "standby" => ("Ready when needed", "good"), "starting" => ("Starting", "busy"), "downloading" => ("Downloading", "busy"),
            "rotating" => ("Changing connection", "busy"), "auth-required" => ("Sign in needed", "warn"), "missing" => ("Not installed", "warn"),
            "limited" => ("Limit reached", "warn"), "failed" => ("Needs attention", "bad"), "disabled" => ("Off", "quiet"), _ => ("Checking", "quiet")
        };
    private (string Status, string Tone) OpenCode => Tunnel(OpenCodeEnabled, bridge.ActiveOptions?.OpenCodeEnabled, tunnelInstallations.OpenCode, bridge.OpenCodeState);
    private (string Status, string Tone) Cline => Tunnel(ClineEnabled, bridge.ActiveOptions?.ClineEnabled, tunnelInstallations.Cline, bridge.ClineState);
    private (string Status, string Tone) Kilo => Tunnel(KiloEnabled, bridge.ActiveOptions?.KiloEnabled, true, bridge.KiloState);
    public string OpenCodeStatus => OpenCode.Status;
    public string OpenCodeTone => OpenCode.Tone;
    public string ClineStatus => Cline.Status;
    public string ClineTone => Cline.Tone;
    public string KiloStatus => Kilo.Status;
    public string KiloTone => Kilo.Tone;
    public string OpenCodeDetail => Current(OpenCodeEnabled, bridge.ActiveOptions?.OpenCodeEnabled) ? bridge.OpenCodeDetail : Installation(tunnelInstallations.OpenCode, "OpenCode");
    public string ClineDetail => Current(ClineEnabled, bridge.ActiveOptions?.ClineEnabled) ? bridge.ClineDetail : Installation(tunnelInstallations.Cline, "Cline");
    public string KiloDetail => Current(KiloEnabled, bridge.ActiveOptions?.KiloEnabled) ? bridge.KiloDetail : "";
    public bool HasKiloDetail => KiloDetail.Length > 0;
    private string Installation(bool? installed, string name) => checkingInstallations ? "Looking for " + name + " on this computer." : installed switch
    { true => name + " is installed on this computer.", false => name + " was not found on this computer.", _ => tunnelInstallations.Detail };
    public bool OfferOpenCode => Current(OpenCodeEnabled, bridge.ActiveOptions?.OpenCodeEnabled) ? bridge.OpenCodeState == "missing" : tunnelInstallations.OpenCode == false;
    public bool OfferCline => Current(ClineEnabled, bridge.ActiveOptions?.ClineEnabled) ? bridge.ClineState == "missing" : tunnelInstallations.Cline == false;
    // Signing in happens in a terminal, so the command shows only when it helps.
    public bool OfferClineSignIn => ClineEnabled && !OfferCline && (IsRunning ? bridge.ClineState == "auth-required" : tunnelInstallations.Cline == true);
    public string ClineSignInText => "cline auth cline";
    public string RefreshInstallationsLabel => checkingInstallations ? "Checking..." : "Check again";

    // Activity -------------------------------------------------------------------
    public ActivityLog Activity { get; } = new();
    public IReadOnlyList<ActivityEntry> RecentActivity => Activity.Recent;
    public bool HasActivity => !Activity.IsEmpty;
    public bool NoActivity => Activity.IsEmpty;
    public string DeliveredText => Number(delivered);
    public string FailedText => Number(failures);
    public string AgentsText => Number(Session.Agents.Count);
    public string RunningText => bridge.StartedAt is { } started ? DateTime.UtcNow - started is { TotalMinutes: >= 1 } time ? Span(time) : "Under 1 min" : "Off";

    // Settings -------------------------------------------------------------------
    public string UpdateTitle => updater.State switch
    {
        "Ready" => "Version " + updater.AvailableVersion + " is ready", "Checking" => "Checking for updates", "Downloading" => "Downloading version " + updater.AvailableVersion,
        _ => "UAI Bridge " + Version
    };
    public string UpdateDetail => IsUpdateReady ? Session.Working ? "Install it when the reply in progress is finished." : "The app closes, updates and opens again."
        : updater.State is "Checking" or "Downloading" ? updater.State == "Downloading" ? "You can keep using the app." : "Looking at the official releases."
        : updater.State == "Unavailable" ? updater.Detail
        : lastUpdateCheck is { } time ? "You have the latest version. Checked " + time.ToString("t", CultureInfo.CurrentCulture) + "." : AutomaticAppUpdates ? "Updates are checked automatically." : "Automatic updates are off.";
    public string UpdateActionLabel => IsUpdateReady ? "Restart and update" : checkingUpdates ? "Checking..." : "Check for updates";
    public string UpdateBadge => IsUpdateReady ? "Version " + updater.AvailableVersion + " is ready" : "";
    public int UpdateProgress => Math.Max(0, updater.Progress);
    public bool HasUpdateProgress => updater.Progress >= 0;
    public string BridgeUpdateDetail => !IsRunning ? "The bridge and the Cowork page update by themselves while the bridge is on." : bridge.UpdateState switch
    {
        "checking" => "Checking for a bridge update.",
        "staged" => "Bridge " + bridge.AvailableVersion + " starts when no reply is in progress.", "restarting" => "The bridge is updating. Your browser connects again by itself.",
        "error" => "The last check did not finish. It is tried again automatically.", _ => "Version " + bridge.BridgeVersion + ". They update by themselves."
    };
    public string CheckBridgeLabel => checkingBridge ? "Checking..." : "Check now";
    public string NodeTitle => runtime is null ? "Node.js" : nodeState;
    public string NodeDetail => nodeDetail;
    public bool OfferNode => runtime is null && !detecting;
    public string InstallLabel => installing ? "Installing..." : "Get Node.js";
    public bool FollowsWindows { get => AppearanceChoice == Appearance.System; set { if (value) SetAppearance(Appearance.System); } }
    public bool IsLight { get => AppearanceChoice == Appearance.Light; set { if (value) SetAppearance(Appearance.Light); } }
    public bool IsDark { get => AppearanceChoice == Appearance.Dark; set { if (value) SetAppearance(Appearance.Dark); } }

    // A report to paste into a help channel. It holds states and versions only: no
    // game, player, conversation, address, token or account.
    internal string BuildReport()
    {
        var report = new StringBuilder("UAI Bridge report\n");
        void Line(string name, string value) => report.Append(name).Append(": ").Append(value.ReplaceLineEndings(" ")).Append('\n');
        Line("App", Version + (IsUpdateReady ? " (" + updater.AvailableVersion + " ready)" : "") + ", updates " + updater.State.ToLowerInvariant());
        Line("Windows", Environment.OSVersion.Version + " " + RuntimeInformation.OSArchitecture);
        Line("Node.js", runtime is null ? "not found" : runtime.Version + (runtime.Managed ? " (installed by the app)" : ""));
        Line("Bridge", bridge.State + (IsRunning ? ", version " + bridge.BridgeVersion + ", on for " + RunningText : ""));
        Line("Roblox", IsConnected ? "connected" + (Session.Working ? ", working" : "") : "not connected");
        Line("Browser", BrowserText.ToLowerInvariant());
        Line("Replies", delivered + " delivered, " + failures + " failed");
        Line("Coding agents", McpStatus + ", " + Session.Agents.Count + " connected");
        Line("OpenCode", OpenCodeStatus); Line("Cline", ClineStatus); Line("Kilo", KiloStatus);
        report.Append("\nRecent\n");
        foreach (var entry in Activity.Entries.Take(30)) report.Append(entry.Time.ToString("HH:mm:ss", CultureInfo.InvariantCulture)).Append("  ").Append(entry.Report).Append('\n');
        if (Activity.IsEmpty) report.Append("Nothing yet\n");
        return report.ToString();
    }
}
