using System.Text.Json;

namespace ProjectUai.Bridge;

internal sealed record AgentClient(string Name, int ActiveCalls);
internal sealed record GameSummary(string? Name, string? Player, string? Status, bool Busy, string? Provider, string? Model,
    string? Conversation, int Conversations, int Helpers, int Approvals, int Questions, long Tokens);

// What the bridge says about the connected game, the browser and coding agents.
// Older bridges do not send it, so every value has an empty form.
internal sealed record SessionSummary(int Browsers, int Running, int Completed, int Failed, TimeSpan Elapsed,
    IReadOnlyList<AgentClient> Agents, GameSummary? Game)
{
    internal static readonly SessionSummary Empty = new(0, 0, 0, 0, TimeSpan.Zero, [], null);
    internal int Waiting => Game is { } game ? game.Approvals + game.Questions : 0;
    internal bool Working => Running > 0 || Game is { Busy: true };

    internal static SessionSummary Read(JsonElement value)
    {
        if (value.ValueKind != JsonValueKind.Object || Number(value, "schema") != 1) return Empty;
        var replies = value.TryGetProperty("replies", out var counts) && counts.ValueKind == JsonValueKind.Object ? counts : default;
        var agents = new List<AgentClient>();
        if (value.TryGetProperty("agents", out var clients) && clients.ValueKind == JsonValueKind.Array)
            foreach (var client in clients.EnumerateArray().Take(8))
                if (client.ValueKind == JsonValueKind.Object) agents.Add(new(Text(client, "name") ?? "Coding agent", Count(client, "activeCalls")));
        GameSummary? game = null;
        if (value.TryGetProperty("game", out var item) && item.ValueKind == JsonValueKind.Object)
            game = new(Text(item, "name"), Text(item, "player"), Text(item, "status"), item.TryGetProperty("busy", out var busy) && busy.ValueKind == JsonValueKind.True,
                Text(item, "provider"), Text(item, "model"), Text(item, "conversation"), Count(item, "conversations"), Count(item, "helpers"),
                Count(item, "approvals"), Count(item, "questions"), Number(item, "tokens"));
        return new(Count(value, "browsers"), Count(replies, "running"), Count(replies, "completed"), Count(replies, "failed"),
            TimeSpan.FromMilliseconds(Math.Clamp(Number(replies, "elapsedMs"), 0, 7L * 24 * 3600 * 1000)), agents, game);
    }

    private static long Number(JsonElement value, string name) => value.ValueKind == JsonValueKind.Object && value.TryGetProperty(name, out var item) &&
        item.ValueKind == JsonValueKind.Number && item.TryGetInt64(out long number) ? Math.Max(0, number) : 0;
    private static int Count(JsonElement value, string name) => (int)Math.Min(Number(value, name), 1_000_000);
    private static string? Text(JsonElement value, string name)
    {
        if (!value.TryGetProperty(name, out var item) || item.ValueKind != JsonValueKind.String) return null;
        string text = (item.GetString() ?? "").Trim();
        return text.Length == 0 ? null : text.Length <= 160 ? text : text[..160];
    }
}
