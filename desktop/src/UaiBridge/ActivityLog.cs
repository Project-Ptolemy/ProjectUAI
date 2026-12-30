using System.Collections.ObjectModel;
using System.Globalization;

namespace ProjectUai.Bridge;

// Report is the wording used in a shared report. It leaves out game, player and
// conversation names, which Detail may show on this computer.
internal sealed record ActivityEntry(DateTime Time, string Title, string Detail, string Tone, string Report, int Replies = 0)
{
    public string Clock => Time.ToString("t", CultureInfo.CurrentCulture);
    public bool HasDetail => Detail.Length > 0;
}

// What happened since the app opened, newest first. It stays in memory only.
internal sealed class ActivityLog
{
    internal const int Limit = 120;
    public ObservableCollection<ActivityEntry> Entries { get; } = [];
    public bool IsEmpty => Entries.Count == 0;
    // The same list until something happens, so the page does not redraw it.
    public IReadOnlyList<ActivityEntry> Recent => recent ??= Entries.Take(4).ToArray();
    private ActivityEntry[]? recent;
    internal ActivityLog() => Entries.CollectionChanged += (_, _) => recent = null;

    internal void Add(string title, string detail = "", string tone = "quiet", string? report = null, DateTime? time = null)
    {
        Entries.Insert(0, new(time ?? DateTime.Now, title, detail, tone, report ?? title));
        while (Entries.Count > Limit) Entries.RemoveAt(Entries.Count - 1);
    }
    internal void Clear() => Entries.Clear();

    // One task can take many replies. A run of them stays one line that counts up.
    private void AddReplies(int count, string model)
    {
        if (Entries.Count > 0 && Entries[0] is { Replies: > 0 } last && last.Detail == model && DateTime.Now - last.Time < TimeSpan.FromMinutes(10))
        {
            count += last.Replies;
            Entries.RemoveAt(0);
        }
        string title = count == 1 ? "Reply delivered" : count + " replies delivered";
        Entries.Insert(0, new(DateTime.Now, title, model, "good", title, count));
        while (Entries.Count > Limit) Entries.RemoveAt(Entries.Count - 1);
    }

    // Turns two readings of the bridge into the events a person would care about.
    internal void Follow(SessionSummary before, SessionSummary after, bool wasConnected, bool connected)
    {
        if (connected && !wasConnected)
            Add("Roblox connected", after.Game?.Name ?? "", "good");
        else if (!connected && wasConnected)
            Add("Roblox disconnected", "Run Project UAI in your game to connect again.");
        else if (connected && before.Game?.Name is { } old && after.Game?.Name is { } next && old != next)
            Add("Game changed", next, "good");
        int delivered = after.Completed - before.Completed, failed = after.Failed - before.Failed;
        if (delivered > 0) AddReplies(delivered, after.Game?.Model ?? "");
        if (failed > 0) Add(failed == 1 ? "A reply failed" : failed + " replies failed", "The reason is in your chat.", "bad");
        foreach (var agent in after.Agents.Where(agent => before.Agents.Count(item => item.Name == agent.Name) < after.Agents.Count(item => item.Name == agent.Name)).DistinctBy(agent => agent.Name))
            Add(agent.Name + " connected", "It can use UAI tools in your game.", "good", "Coding agent connected");
        foreach (var agent in before.Agents.Where(agent => after.Agents.Count(item => item.Name == agent.Name) < before.Agents.Count(item => item.Name == agent.Name)).DistinctBy(agent => agent.Name))
            Add(agent.Name + " disconnected", report: "Coding agent disconnected");
        if (after.Waiting > before.Waiting) Add("UAI asked you something", "Answer it in Cowork or in Roblox.", "warn");
    }
}
