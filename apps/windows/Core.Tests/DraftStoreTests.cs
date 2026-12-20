namespace YoruMimizuku.Core.Tests;

public class DraftStoreTests
{
    [Fact]
    public async Task OpeningTheStoreAgainRecoversOnlyTheSelectedAccountsDraftsAndTargets()
    {
        var files = new InMemorySecureStorage();
        var store = new DraftStore(files);
        var reply = new ReplyTarget(new("at://did:plc:r/app.bsky.feed.post/r", "root"),
            new("at://did:plc:p/app.bsky.feed.post/p", "parent"));
        var draft = new SavedDraft(Guid.NewGuid(), "alice", new PostDraft("続き", Reply: reply), "@p に返信");
        await store.SaveAsync(draft);
        await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "bob", new PostDraft("別アカウント")));

        var reopened = new DraftStore(files);
        var entry = Assert.Single(await reopened.ListAsync("alice"));
        var restored = await reopened.ReadAsync("alice", entry.Id);
        Assert.Equal(draft.Id, restored.Id);
        Assert.Equal("続き", restored.Post.Text);
        Assert.Equal(reply, restored.Post.Reply);
        Assert.Equal("@p に返信", restored.TargetLabel);
        Assert.Empty(await reopened.ListAsync("other"));
    }

    [Fact]
    public async Task MediaSurvivesRestartAndAltEditsWithoutLoadingTheFilesInTheSidebar()
    {
        var files = new InMemorySecureStorage();
        var store = new DraftStore(files);
        var image = new DraftImage([1, 2], "image/jpeg", "写真");
        var quote = new StrongRef("at://did:plc:q/app.bsky.feed.post/q", "cid");
        var photo = await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "alice", new PostDraft("本文", [image], Quote: quote)));
        var clip = await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "alice",
            new PostDraft("動画", Video: new DraftVideo([3, 4], "video/mp4", "clip.mp4", "映像", 1280, 720))));
        await store.SaveAsync(photo with { Post = photo.Post with { Images = [image with { Alt = "朝の光" }] } });

        var reopened = new DraftStore(files);
        var entries = await reopened.ListAsync("alice");
        Assert.Empty(Assert.Single(entries[0].Post.Images!).Data);
        Assert.Empty(entries[1].Post.Video!.Data);
        var restored = await reopened.ReadAsync("alice", photo.Id);
        Assert.Equal(quote, restored.Post.Quote);
        var attachment = Assert.Single(restored.Post.Images!);
        Assert.Equal("朝の光", attachment.Alt);
        Assert.Equal([1, 2], attachment.Data);
        var video = (await reopened.ReadAsync("alice", clip.Id)).Post.Video!;
        Assert.Equal([3, 4], video.Data);
        Assert.Equal("映像", video.Alt);
    }

    [Fact]
    public async Task RemovingMediaAndDiscardingADraftReleaseOnlyTheirProtectedFiles()
    {
        if (!OperatingSystem.IsWindows()) return;
        var folder = Directory.CreateTempSubdirectory("ym-drafts-");
        try
        {
            var store = new DraftStore(new Accounts.DpapiFileStorage(folder.FullName));
            var first = await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "alice",
                new PostDraft("最初", [new DraftImage([1], "image/png", "写真")])));
            var second = await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "alice",
                new PostDraft("次", [new DraftImage([2], "image/png", "写真")])));

            await store.SaveAsync(first with { Post = first.Post with { Images = [] } });
            await store.DeleteAsync(second);
            Assert.Equal("最初", Assert.Single(await store.ListAsync("alice")).Post.Text);
            await store.DeleteAsync(Assert.Single(await store.ListAsync("alice")));
            Assert.Empty(folder.GetFiles("*.bin"));
        }
        finally { folder.Delete(recursive: true); }
    }

    [Fact]
    public async Task ASecondWindowCannotOverwriteOrDiscardANewerDraft()
    {
        var store = new DraftStore(new InMemorySecureStorage());
        var first = await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "alice", new PostDraft("original")));
        var otherWindow = await store.ReadAsync(first.Did, first.Id);
        await store.SaveAsync(first with { Post = new PostDraft("newer") });

        await Assert.ThrowsAsync<InvalidOperationException>(() => store.SaveAsync(otherWindow));
        await Assert.ThrowsAsync<InvalidOperationException>(() => store.DeleteAsync(otherWindow));
        Assert.Equal("newer", (await store.ReadAsync(first.Did, first.Id)).Post.Text);
    }

    [Fact]
    public async Task FailedReplacementPreservesTheLastSaveAndLeavesNoNewAttachmentOrTemporaryCopy()
    {
        if (!OperatingSystem.IsWindows()) return;
        var folder = Directory.CreateTempSubdirectory("ym-drafts-");
        try
        {
            var store = new DraftStore(new Accounts.DpapiFileStorage(folder.FullName));
            var draft = await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "alice", new PostDraft("直前の原稿")));
            var edited = draft with { Post = new PostDraft("変更後", [new DraftImage([1], "image/png", "写真")]) };
            using (var locked = Assert.Single(folder.GetFiles("*.bin")).OpenRead())
            {
                var error = await Record.ExceptionAsync(() => store.SaveAsync(edited));
                Assert.True(error is IOException or UnauthorizedAccessException);
            }

            Assert.Equal("直前の原稿", (await store.ReadAsync("alice", draft.Id)).Post.Text);
            Assert.Single(folder.GetFiles("*.bin"));
            Assert.Empty(folder.GetFiles("*.tmp"));
            Assert.Equal("変更後", (await store.SaveAsync(edited)).Post.Text);
        }
        finally { folder.Delete(recursive: true); }
    }

    [Fact]
    public async Task LockedOldAttachmentIsRetriedWithoutMakingTheSavedRevisionStale()
    {
        if (!OperatingSystem.IsWindows()) return;
        var folder = Directory.CreateTempSubdirectory("ym-drafts-");
        try
        {
            var store = new DraftStore(new Accounts.DpapiFileStorage(folder.FullName));
            var draft = await store.SaveAsync(new SavedDraft(Guid.NewGuid(), "alice", new PostDraft("本文")));
            var index = Assert.Single(folder.GetFiles("*.bin"));
            draft = await store.SaveAsync(draft with { Post = new PostDraft("本文", [new DraftImage([1], "image/png", "")]) });
            var media = folder.GetFiles("*.bin").Single(f => f.Name != index.Name);
            using (var locked = media.OpenRead())
                draft = await store.SaveAsync(draft with { Post = new PostDraft("取り外し後") });

            var reopened = new DraftStore(new Accounts.DpapiFileStorage(folder.FullName));
            Assert.Equal(draft.Revision, Assert.Single(await reopened.ListAsync("alice")).Revision);
            Assert.False(File.Exists(media.FullName));
            await reopened.SaveAsync(draft with { Post = new PostDraft("続き") });
        }
        finally { folder.Delete(recursive: true); }
    }
}
