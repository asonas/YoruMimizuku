using System.Globalization;
using System.Text.Json.Nodes;

namespace YoruMimizuku.Core;

/// <summary>Writing records to the account's own repo (<c>com.atproto.repo.*</c>).</summary>
internal static class RepoRecords
{
    public static Task<StrongRef> CreateRecordAsync(
        this XrpcClient xrpc, string collection, JsonObject record, CancellationToken cancellationToken, string? recordKey = null)
    {
        var input = new JsonObject { ["repo"] = xrpc.Did, ["collection"] = collection, ["record"] = record };
        if (recordKey is not null) input["rkey"] = recordKey;
        return xrpc.ProcedureAsync(
            "com.atproto.repo.createRecord",
            XrpcClient.Json(input),
            json => new StrongRef(json.RequiredString("uri"), json.RequiredString("cid")),
            cancellationToken);
    }

    // https://atproto.com/specs/tid — 53 bits of monotonic microseconds and a
    // per-process 10-bit clock identifier, encoded most-significant digit first.
    private static readonly int ClockId = Random.Shared.Next(1024);
    private static readonly Lock ClockLock = new();
    private static long _lastMicros;

    public static string NextKey(TimeProvider? clock)
    {
        var micros = ((clock ?? TimeProvider.System).GetUtcNow() - DateTimeOffset.UnixEpoch).Ticks / 10;
        lock (ClockLock) _lastMicros = micros = Math.Max(micros, _lastMicros + 1);
        var value = (micros << 10) | (uint)ClockId;
        Span<char> digits = stackalloc char[13];
        for (int i = digits.Length - 1; i >= 0; --i, value >>= 5)
            digits[i] = "234567abcdefghijklmnopqrstuvwxyz"[(int)(value & 31)];
        return new string(digits);
    }

    public static Task DeleteRecordAsync(
        this XrpcClient xrpc, string collection, string recordUri, CancellationToken cancellationToken)
    {
        var address = AtUri.Parse(recordUri)
            ?? throw new ArgumentException($"Not a record URI: {recordUri}", nameof(recordUri));
        return xrpc.ProcedureAsync(
            "com.atproto.repo.deleteRecord",
            XrpcClient.Json(new JsonObject { ["repo"] = xrpc.Did, ["collection"] = collection, ["rkey"] = address.Rkey }),
            cancellationToken);
    }

    /// <summary>The current time as atproto records write it: UTC with milliseconds.</summary>
    public static string Timestamp(TimeProvider? clock) =>
        (clock ?? TimeProvider.System).GetUtcNow().UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);
}
