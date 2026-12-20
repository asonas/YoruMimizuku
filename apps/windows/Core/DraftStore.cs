using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using YoruMimizuku.Core.Accounts;

namespace YoruMimizuku.Core;

public sealed record SavedDraft(Guid Id, string Did, PostDraft Post, string? TargetLabel = null, PreparedPost? Pending = null, long Revision = 0);

/// <summary>Device-local drafts, newest first. Use a dedicated DPAPI directory, separate from credentials.</summary>
public sealed class DraftStore(ISecureStorage files)
{
    public static string DefaultDirectory() => Path.Combine(LocalAppData.Directory(), "YoruMimizuku", "drafts");

    // Bound the key length even for a long did:web. DPAPI storage hex-encodes keys as file names.
    private static string Key(string did) => Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(did)));
    private static string MediaKey(SavedDraft draft, Guid id) => Key($"{draft.Did}\n{draft.Id:N}\n{id:N}");

    private static IEnumerable<(Guid Id, byte[] Data)> Media(PostDraft post)
    {
        foreach (var image in post.Images ?? []) yield return (image.AssetId, image.Data);
        if (post.Video is { } video) yield return (video.AssetId, video.Data);
    }

    private static PostDraft WithData(PostDraft post, Func<Guid, byte[]> data) => post with
    {
        Images = post.Images?.Select(image => image with { Data = data(image.AssetId) }).ToArray(),
        Video = post.Video is { } video ? video with { Data = data(video.AssetId) } : null,
    };

    private sealed record DraftIndex(List<SavedDraft> Drafts, HashSet<string> Removed);

    // The index and attachments share a per-DID lock, including sidebar reads.
    private DraftIndex ReadIndex(string did)
    {
        var key = Key(did);
        if (files.Read(key) is not { } data) return new([], []);
        var index = JsonSerializer.Deserialize<DraftIndex>(data) ?? throw new InvalidDataException();
        if (index.Drafts.Any(d => d.Did != did)) throw new InvalidDataException();
        ReleaseRemoved(key, index);
        return index;
    }

    private void WriteIndex(string key, DraftIndex index)
    {
        if (index.Drafts.Count == 0 && index.Removed.Count == 0) files.Delete(key);
        else files.Write(key, JsonSerializer.SerializeToUtf8Bytes(index));
    }

    private void ReleaseRemoved(string key, DraftIndex index)
    {
        if (index.Removed.Count == 0) return;
        try
        {
            foreach (var asset in index.Removed) files.Delete(asset);
            index.Removed.Clear();
            WriteIndex(key, index);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or CryptographicException)
        {
            // The new revision is already durable. A locked file stays on the encrypted
            // removal list for the next access, including after an application restart.
        }
    }

    public Task<IReadOnlyList<SavedDraft>> ListAsync(string did) =>
        Task.Run<IReadOnlyList<SavedDraft>>(async () =>
        {
            await using var lease = await files.LockAsync(Key(did), CancellationToken.None);
            return ReadIndex(did).Drafts;
        });

    public Task<SavedDraft> ReadAsync(string did, Guid id) => Task.Run(async () =>
    {
        await using var lease = await files.LockAsync(Key(did), CancellationToken.None);
        var draft = ReadIndex(did).Drafts.Single(d => d.Id == id);
        byte[] Load(Guid asset) => files.Read(MediaKey(draft, asset)) ?? throw new InvalidDataException("添付を復元できません。");
        return draft with { Post = WithData(draft.Post, Load) };
    });

    private static SavedDraft? Current(List<SavedDraft> index, SavedDraft draft)
    {
        var existing = index.FirstOrDefault(d => d.Id == draft.Id);
        if ((existing?.Revision ?? 0) != draft.Revision)
            throw new InvalidOperationException("別のウィンドウで下書きが変更されました。");
        return existing;
    }

    public Task<SavedDraft> SaveAsync(SavedDraft draft) => Task.Run(async () =>
    {
        var key = Key(draft.Did);
        await using var lease = await files.LockAsync(key, CancellationToken.None);
        var index = ReadIndex(draft.Did);
        var existing = Current(index.Drafts, draft);
        draft = draft with { Revision = draft.Revision + 1 };
        var previous = existing is null ? [] : Media(existing.Post).Select(m => m.Id).ToHashSet();
        var added = new List<Guid>();
        try
        {
            foreach (var (id, bytes) in Media(draft.Post))
            {
                if (previous.Remove(id)) continue;
                var asset = MediaKey(draft, id);
                index.Removed.Remove(asset);
                files.Write(asset, bytes);
                added.Add(id);
            }
            if (existing is not null) index.Drafts.Remove(existing);
            index.Drafts.Insert(0, draft with { Post = WithData(draft.Post, _ => []) });
            foreach (var id in previous) index.Removed.Add(MediaKey(draft, id));
            WriteIndex(key, index);
        }
        catch
        {
            foreach (var id in added) files.Delete(MediaKey(draft, id));
            throw;
        }
        // Only release the previous files once the new index is durable.
        ReleaseRemoved(key, index);
        return draft;
    });

    public Task DeleteAsync(SavedDraft draft) => Task.Run(async () =>
    {
        var key = Key(draft.Did);
        await using var lease = await files.LockAsync(key, CancellationToken.None);
        var index = ReadIndex(draft.Did);
        var existing = Current(index.Drafts, draft);
        if (existing is null) return;
        index.Drafts.Remove(existing);
        foreach (var (id, _) in Media(existing.Post)) index.Removed.Add(MediaKey(draft, id));
        WriteIndex(key, index);
        ReleaseRemoved(key, index);
    });
}
