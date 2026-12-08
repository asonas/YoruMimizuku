namespace YoruMimizuku.Core;

/// <summary>Fills in the post that a like or repost row is about.</summary>
public static class NotificationSubjects
{
    private const int MaxUrisPerRequest = 25;

    /// <summary>
    /// Fetches the subject post of every like and repost row, each URI once and at most 25
    /// per request, in order, and attaches its text and first image thumbnail. Rows whose
    /// post is not returned, and all other rows, come back unchanged. A failed request
    /// throws; whether to show the rows without snippets is the caller's choice.
    /// </summary>
    public static async Task<IReadOnlyList<NotificationGroup>> HydrateAsync(
        IReadOnlyList<NotificationGroup> groups,
        IPostsService posts,
        CancellationToken cancellationToken = default)
    {
        var uris = groups
            .Where(g => g.Reason is NotificationReason.Like or NotificationReason.Repost)
            .Select(g => g.SubjectUri)
            .OfType<string>()
            .Distinct()
            .ToList();

        var subjects = new Dictionary<string, PostView>();
        foreach (var batch in uris.Chunk(MaxUrisPerRequest))
        {
            var response = await posts.GetPostsAsync(batch, cancellationToken);
            foreach (var post in response.Posts) subjects[post.Uri] = post;
        }

        return groups
            .Select(g => g.SubjectUri is { } uri && subjects.TryGetValue(uri, out var post) ? WithSubject(g, post) : g)
            .ToList();
    }

    /// <summary>
    /// Attaches the post's text and first image thumbnail. A post labeled sensitive gets
    /// no thumbnail; when it has no text either, the snippet says so in words so the
    /// row still leads to it.
    /// </summary>
    private static NotificationGroup WithSubject(NotificationGroup group, PostView post)
    {
        var thumbnail = DisplayUrl.Parse(post.Embed?.Images.FirstOrDefault()?.Thumb);
        if (PostDisplay.WarningFor(post.Labels) is null)
        {
            return group with { SubjectText = post.Record.Text, SubjectImageUrl = thumbnail };
        }
        var text = post.Record.Text.Length == 0 && post.Embed?.Images.Count > 0 ? "閲覧注意の画像" : post.Record.Text;
        return group with { SubjectText = text, SubjectImageUrl = null };
    }
}
