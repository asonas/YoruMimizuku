using System.Net;
using System.Text.Json;
using YoruMimizuku.App.ViewModels;
using YoruMimizuku.Core;
using YoruMimizuku.Core.Tests;

namespace YoruMimizuku.App.Interop.Tests;

public sealed class ComposerTests
{
    private const string Did = "did:plc:me";
    private readonly DraftStore store = new(new InMemorySecureStorage());
    private readonly SavedDraft draft = new(Guid.NewGuid(), Did, new PostDraft("返信です"));

    [Fact]
    public void CannotOpenAnotherSendersDraftOrPendingRecord()
    {
        var account = new CoreAccountClient(new StubHttp("{}").Xrpc());
        var other = draft with { Did = "did:plc:other" };
        Assert.Throws<ArgumentException>(() => new ComposerViewModel(account, store, other));
        var pending = new PreparedPost(other.Did, "key", JsonSerializer.SerializeToElement(new { }));
        Assert.Throws<ArgumentException>(() => new ComposerViewModel(account, store, draft with { Pending = pending }));
    }

    [Fact]
    public async Task EditsPreserveTargetsAndPerImageAltWithoutReplacingAttachments()
    {
        var target = new StrongRef("at://did:plc:other/app.bsky.feed.post/1", "cid1");
        var reply = new ReplyTarget(new StrongRef("at://did:plc:root/app.bsky.feed.post/0", "cid0"), target);
        var vm = new ComposerViewModel(new CoreAccountClient(new StubHttp("{}").Xrpc()), store,
            draft with { Post = new PostDraft("", Reply: reply) });
        vm.Text = "か\u3099";
        Assert.Equal(299, vm.Post.Remaining);
        for (byte i = 0; i < 4; i++)
        {
            Assert.True(vm.AddImage(new DraftImage([i], "image/png", "")));
            vm.SetImageAlt(i, $"画像{i}");
        }
        var video = new DraftVideo([8], "video/mp4", "test.mp4", "", null, null);
        Assert.False(vm.AddImage(new DraftImage([7], "image/png", "")));
        Assert.False(vm.SetVideo(video));
        Assert.False(vm.IsSaved);
        Assert.True(await vm.SaveAsync());
        Assert.True(vm.IsSaved);
        var saved = await store.ReadAsync(Did, draft.Id);
        Assert.Equal(reply, saved.Post.Reply);
        Assert.Equal(new[] { "画像0", "画像1", "画像2", "画像3" }, saved.Post.Images!.Select(i => i.Alt));
        for (var i = 3; i >= 0; i--) vm.RemoveImage(i);
        Assert.True(vm.SetVideo(video));
        Assert.False(vm.AddImage(new DraftImage([1], "image/png", "")));
        Assert.False(vm.SetVideo(video with { Filename = "other.mp4" }));
        vm.SetVideoAlt("動画");
        Assert.Equal(video with { Alt = "動画" }, vm.Post.Video);
        Assert.False(vm.IsSaved);
    }

    [Fact]
    public async Task PublishesOnceAndDeletesOnlyThisDraftAfterConfirmedSuccess()
    {
        var other = await store.SaveAsync(draft with { Id = Guid.NewGuid() });
        var http = new StubHttp(Success);
        var vm = new ComposerViewModel(new CoreAccountClient(http.Xrpc()), store, draft);
        Assert.True(vm.CanSubmit);
        var sending = vm.SubmitAsync();
        Assert.False(await vm.SubmitAsync());
        Assert.True(await sending);
        Assert.False(vm.CanSubmit);
        Assert.Equal(Did, Assert.Single(http.Requests).Json.GetProperty("repo").GetString());
        Assert.Equal(other.Id, Assert.Single(await store.ListAsync(Did)).Id);
    }

    private static HttpResponseMessage Success(SentRequest request) =>
        StubHttp.Json(JsonSerializer.Serialize(new
        {
            uri = $"at://{Did}/app.bsky.feed.post/{request.Json.GetProperty("rkey").GetString()}",
            cid = "cid1"
        }));

    [Fact]
    public async Task LostResponseSurvivesRestartAndResolvesWithoutASecondWrite()
    {
        var http = new StubHttp(_ => throw new TaskCanceledException("timeout", new TimeoutException()));
        var vm = new ComposerViewModel(new CoreAccountClient(http.Xrpc()), store, draft);
        Assert.False(await vm.SubmitAsync());
        Assert.True(vm.HasPending);
        Assert.False(vm.CanEdit);
        Assert.Contains("結果", vm.ErrorMessage);
        var saved = await store.ReadAsync(Did, draft.Id);
        var pending = Assert.IsType<PreparedPost>(saved.Pending);
        var request = Assert.Single(http.Requests).Json;
        Assert.Equal(request.GetProperty("rkey").GetString(), pending.RecordKey);
        Assert.True(JsonElement.DeepEquals(request.GetProperty("record"), pending.Record));

        var lookup = new StubHttp(JsonSerializer.Serialize(new { uri = pending.Uri, cid = "cid1", value = pending.Record }));
        var restored = new ComposerViewModel(new CoreAccountClient(lookup.Xrpc()), store, saved);
        restored.Text = "変更しない";
        Assert.Equal(draft.Post.Text, restored.Text);
        Assert.False(await restored.SubmitAsync());
        Assert.Empty(lookup.Requests);
        Assert.True(await restored.CheckAsync());
        Assert.Equal(HttpMethod.Get, Assert.Single(lookup.Requests).Method);
        Assert.Equal(pending.RecordKey, lookup.Last.Query["rkey"]);
        Assert.Empty(await store.ListAsync(Did));
    }

    [Fact]
    public async Task OnlyAnExplicitRetryAfterRecordNotFoundCanWriteTheSameRecordAndKey()
    {
        var attempts = 0;
        var offline = true;
        var http = new StubHttp(request =>
        {
            if (request.Method == HttpMethod.Get)
                return offline
                    ? StubHttp.Json("{}", HttpStatusCode.NotFound)
                    : StubHttp.Json("""{"error":"RecordNotFound"}""", HttpStatusCode.BadRequest);
            if (++attempts == 1) throw new HttpRequestException(HttpRequestError.ResponseEnded);
            return Success(request);
        });
        var vm = new ComposerViewModel(new CoreAccountClient(http.Xrpc()), store, draft);
        Assert.False(await vm.SubmitAsync());
        Assert.False(await vm.ResendAsync());
        Assert.False(await vm.CheckAsync());
        Assert.False(vm.CanResend);
        Assert.Single(await store.ListAsync(Did));

        offline = false;
        Assert.False(await vm.CheckAsync());
        Assert.True(vm.CanResend);
        Assert.Equal(1, attempts);
        Assert.True(await vm.ResendAsync());
        Assert.Equal(new[] { "POST", "GET", "GET", "GET", "POST" }, http.Requests.Select(r => r.Method.Method));
        Assert.True(JsonElement.DeepEquals(http.Requests[0].Json, http.Last.Json));
        Assert.Empty(await store.ListAsync(Did));
    }

    [Fact]
    public async Task UnreachableServerLeavesAnEditableSavedQuoteAndDoesNotAutoPost()
    {
        var http = new StubHttp(_ => throw new HttpRequestException(HttpRequestError.NameResolutionError));
        var quote = new StrongRef("at://did:plc:other/app.bsky.feed.post/original", "q");
        var vm = new ComposerViewModel(new CoreAccountClient(http.Xrpc()), store,
            draft with { Post = draft.Post with { Quote = quote } });
        Assert.False(await vm.SubmitAsync());
        Assert.Contains("オフライン", vm.ErrorMessage);
        Assert.True(vm.CanEdit);
        Assert.True(vm.IsSaved);
        var saved = await store.ReadAsync(Did, draft.Id);
        Assert.Null(saved.Pending);
        Assert.Equal(quote, saved.Post.Quote);
        var online = new StubHttp(Success);
        var restored = new ComposerViewModel(new CoreAccountClient(online.Xrpc()), store, saved);
        Assert.True(restored.CanSubmit);
        Assert.Empty(online.Requests);
    }

    [Fact]
    public async Task ExpiredSessionOnlyResumesWithTheSameDidAndStillRequiresSubmit()
    {
        var expired = new InvalidOperationException("invalid_grant");
        var http = new StubHttp(_ => throw expired);
        var account = new CoreAccountClient(http.Xrpc(), error => error == expired);
        var vm = new ComposerViewModel(account, store, draft);
        Assert.False(await vm.SubmitAsync());
        Assert.True(vm.NeedsLogin);
        Assert.True(vm.IsSaved);
        Assert.False(vm.CanSubmit);
        Assert.Null((await store.ReadAsync(Did, draft.Id)).Pending);

        var fresh = new StubHttp(Success);
        var other = new CoreAccountClient(new XrpcClient("did:plc:other", new Uri("https://pds.example"), new HttpClient(fresh)));
        Assert.False(vm.Resume(other));
        Assert.False(await vm.SubmitAsync());
        Assert.True(vm.Resume(new CoreAccountClient(fresh.Xrpc())));
        Assert.Equal(draft.Post.Text, vm.Text);
        Assert.Empty(fresh.Requests);
        Assert.True(await vm.SubmitAsync());
        Assert.Equal(Did, Assert.Single(fresh.Requests).Json.GetProperty("repo").GetString());
    }

    [Fact]
    public async Task FailedSaveBlocksClosingAndPostingUntilTheDraftIsDurable()
    {
        var files = new UnreliableStorage { FailWrites = true };
        var drafts = new DraftStore(files);
        var http = new StubHttp(Success);
        var vm = new ComposerViewModel(new CoreAccountClient(http.Xrpc()), drafts, draft);
        Assert.False(await vm.SubmitAsync());
        Assert.False(vm.IsSaved);
        Assert.NotNull(vm.SaveError);
        Assert.False(await vm.SaveForCloseAsync());
        Assert.Equal(draft.Post.Text, vm.Text);
        Assert.Empty(http.Requests);

        files.FailWrites = false;
        Assert.True(await vm.SaveAsync());
        Assert.True(vm.IsSaved);
        files.FailWrites = true; // the second write, containing the record key, must also succeed
        Assert.False(await vm.SubmitAsync());
        Assert.False(vm.HasPending);
        Assert.NotNull(vm.SaveError);
        Assert.Empty(http.Requests);
        Assert.Equal(draft.Post.Text, (await drafts.ReadAsync(Did, draft.Id)).Post.Text);
        files.FailWrites = false;
        Assert.True(await vm.SaveForCloseAsync());
    }

    private sealed class UnreliableStorage : Core.Accounts.ISecureStorage
    {
        private readonly InMemorySecureStorage files = new();
        public bool FailWrites { get; set; }
        public bool FailLock { get; init; }
        public byte[]? Read(string key) => files.Read(key);
        public void Delete(string key) => files.Delete(key);
        public Task<IAsyncDisposable> LockAsync(string key, CancellationToken token) =>
            FailLock ? throw new UnauthorizedAccessException() : files.LockAsync(key, token);
        public void Write(string key, byte[] value)
        {
            if (FailWrites) throw new IOException();
            files.Write(key, value);
        }
    }

    [Fact]
    public async Task EnterDuringConversionNeverPostsAndOnlyFreshCtrlEnterCanSubmit()
    {
        var http = new StubHttp(Success);
        var vm = new ComposerViewModel(new CoreAccountClient(http.Xrpc()), store, draft) { IsComposing = true };
        Assert.False(vm.CanSubmitOnEnter(control: true, repeat: false));
        Assert.False(await vm.SubmitAsync());
        vm.IsComposing = false;
        Assert.False(vm.CanSubmitOnEnter(control: false, repeat: false));
        Assert.False(vm.CanSubmitOnEnter(control: true, repeat: true));
        Assert.True(vm.CanSubmitOnEnter(control: true, repeat: false));
        vm.Text = new string('あ', 301);
        Assert.False(vm.CanSubmitOnEnter(control: true, repeat: false));
        Assert.Empty(http.Requests);
    }

    [Fact]
    public async Task ExplicitDiscardCannotBeUndoneByAnOutstandingAutosave()
    {
        var vm = new ComposerViewModel(new CoreAccountClient(new StubHttp("{}").Xrpc()), store, draft);
        var saving = vm.SaveAsync();
        vm.Text = "途中の編集";
        Assert.True(await vm.DiscardAsync());
        await saving;
        Assert.False(vm.CanSubmit);
        Assert.Empty(await store.ListAsync(Did));
    }

    [Fact]
    public async Task UserCanDiscardANeverSavedDraftEvenIfTheDraftDirectoryIsInaccessible()
    {
        var drafts = new DraftStore(new UnreliableStorage { FailLock = true });
        var vm = new ComposerViewModel(new CoreAccountClient(new StubHttp("{}").Xrpc()), drafts, draft);
        Assert.False(await vm.SaveForCloseAsync());
        Assert.True(await vm.DiscardAsync());
        Assert.True(vm.IsClosed);
    }

    [Fact]
    public async Task ClearingAnUnstoredDraftLeavesNoBlankRowOrSaveRequirement()
    {
        var vm = new ComposerViewModel(new CoreAccountClient(new StubHttp("{}").Xrpc()), store, draft);
        vm.Text = "";
        Assert.False(vm.HasContent);
        Assert.True(await vm.SaveForCloseAsync());
        Assert.Empty(await store.ListAsync(Did));
    }
}
