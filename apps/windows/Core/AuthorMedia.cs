namespace YoruMimizuku.Core;

/// <summary>One tile per post by the requested DID, including covered media, in feed order.</summary>
public static class AuthorMedia
{
    public static IEnumerable<PostDisplay> Posts(IEnumerable<PostDisplay> posts, string authorDid) =>
        posts.Where(post => post.AuthorDid.Length > 0 && post.AuthorDid == authorDid &&
            (post.Images.Count > 0 || post.Video is not null)).DistinctBy(post => post.Id);
}
