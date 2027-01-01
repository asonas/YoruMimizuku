import SwiftUI
import UniformTypeIdentifiers
import YoruMimizukuKit

/// The composer sheet: a multiline editor with a grapheme budget, up to four image
/// thumbnails with alt-text fields, and a Post button gated on `canSubmit`.
struct ComposerView: View {
    @ObservedObject var draft: ComposerDraft
    @ObservedObject var model: ComposerViewModel
    @EnvironmentObject private var theme: ThemeStore
    /// The posting account's avatar, shown beside the editor.
    var authorAvatarURL: URL? = nil
    var onClose: () -> Void

    @State private var importing = false
    @State private var importingVideo = false
    @State private var videoPoster: NSImage?
    @State private var isDropTargeted = false
    @State private var confirmingDiscard = false
    @State private var closeFailed = false
    @State private var discardError: String?

    init(draft: ComposerDraft, authorAvatarURL: URL? = nil, onClose: @escaping () -> Void) {
        self.draft = draft
        self.model = draft.composer
        self.authorAvatarURL = authorAvatarURL
        self.onClose = onClose
    }

    private var header: (icon: AppIcon, title: String) {
        if model.quotedPost != nil { return (.quote, "引用して投稿") }
        if let parent = model.replyParent { return (.reply, "@\(parent.authorHandle) に返信") }
        if model.replyParentURI != nil { return (.reply, "返信") }
        return (.pencil, "新規投稿")
    }

    private var submitTitle: String {
        model.replyParentURI == nil ? "投稿" : "返信"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Icon(header.icon, size: 16)
                Text(header.title)
                    .font(.app(.callout))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if draft.canDiscard {
                    Button { confirmingDiscard = true } label: {
                        Icon(.trash, size: 16).foregroundStyle(theme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                    .help("下書きを破棄").accessibilityLabel("下書きを破棄")
                    .disabled(model.isSubmitting || draft.isClosing)
                }
                Button(action: close) {
                    Icon(.x, size: 16)
                        .foregroundStyle(theme.tertiaryText)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("閉じる")
                .help("閉じる")
                .disabled(model.isSubmitting || draft.isClosing)
            }
            .foregroundStyle(theme.link)
            HStack(alignment: .top, spacing: 10) {
                authorAvatar
                // A custom NSTextView wrapper rather than TextEditor so image pastes
                // (Cmd+V) and Finder drops over the editor become attachments instead
                // of inserted file-path text — TextEditor's NSTextView would consume
                // those itself and paste the path. Uses the app font family (Hiragino
                // Sans) at a slightly larger size than the system default.
                ComposerTextView(
                    text: $model.text,
                    isDropTargeted: $isDropTargeted,
                    font: Self.editorFont(size: 15 * AppTypography.sizeRatio),
                    onAttachImages: attach,
                    onCancel: close
                )
                .frame(minHeight: 120)
            }
            if let parent = model.replyParent {
                replyPreview(parent)
            }
            if let quoted = model.quotedPost {
                quotePreview(quoted)
            }
            if !model.images.isEmpty {
                imageStrip
            }
            if model.video != nil {
                videoStrip
            }
            composerFooter
            if draft.hasSentEarlierVersion {
                Text("投稿しました。送信中に変えた内容は、ここに残っています。")
                    .font(.appSize(12)).foregroundStyle(theme.secondaryText)
            }
            if draft.missingAttachments > 0 {
                Text("読めない添付 \(draft.missingAttachments) 件を除いて開きました。")
                    .font(.appSize(12)).foregroundStyle(theme.secondaryText)
            }
            if model.isSubmitting, let label = phaseLabel {
                Text(label).font(.caption).foregroundStyle(theme.tertiaryText)
            }
            if let error = model.errorMessage {
                Text(error).font(.caption).foregroundStyle(theme.error)
            }
            if let discardError {
                Text(discardError).font(.caption).foregroundStyle(theme.error)
            }
        }
        .padding(16)
        .frame(width: 460)
        .background(theme.surfaceElevated)
        .interactiveDismissDisabled(true)
        .onExitCommand(perform: close)
        .onDisappear { Task { await draft.leave() } }
        .task { if let url = draft.videoURL { videoPoster = await VideoAttachment.poster(url: url) } }
        .onChange(of: draft.status) { _, status in
            if status == .failed {
                AccessibilityNotification.Announcement("下書きを保存できませんでした").post()
            }
        }
        .alert("下書きを破棄しますか？", isPresented: $confirmingDiscard) {
            Button("編集を続ける", role: .cancel) {}.keyboardShortcut(.defaultAction)
            Button("破棄する", role: .destructive) {
                Task {
                    if await draft.discard() { onClose() }
                    else { discardError = "下書きを破棄できませんでした" }
                }
            }
        } message: { Text("本文と添付を、この Mac から削除します。") }
        .alert("下書きを保存できませんでした", isPresented: $closeFailed) {
            Button("編集を続ける", role: .cancel) {}.keyboardShortcut(.defaultAction)
            Button("保存せずに閉じる", role: .destructive) { draft.abandon(); onClose() }
        } message: {
            Text(draft.hasSavedVersion ? "閉じると、最後に保存した後の変更は残りません。" : "閉じると、書きかけの投稿は残りません。")
        }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.png, .jpeg, .gif, .webP, .heic],
                      allowsMultipleSelection: true) { result in
            handleImport(result)
        }
        .fileImporter(isPresented: $importingVideo,
                      allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
                      allowsMultipleSelection: false) { result in
            handleVideoImport(result)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.image, .fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .background { submitShortcuts }
    }

    private var composerFooter: some View {
        HStack(spacing: 16) {
            Button { importing = true } label: { Icon(.imagePlus, size: 20) }
                .buttonStyle(ComposerToolStyle())
                .accessibilityLabel("画像を添付")
                .disabled(!model.canAddImage)
                .help("クリック、または画像をドラッグ&ドロップで添付")
            Button { importingVideo = true } label: { Icon(.videoPlus, size: 20) }
                .buttonStyle(ComposerToolStyle())
                .accessibilityLabel("動画を添付")
                .disabled(!model.canAddVideo)
                .help("動画を1本添付（画像とは併用できません）")
            Text(draft.status == .saved ? "下書きを保存しました" : draft.status == .failed ? "下書きを保存できませんでした" : "")
                .font(.appSize(12))
                .foregroundStyle(draft.status == .failed ? theme.error : theme.secondaryText)
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(model.remaining)")
                .font(.app(.callout)).monospacedDigit()
                .foregroundStyle(model.remaining < 0 ? theme.error : theme.tertiaryText)
                .fixedSize()
            Button { submitIfPossible() } label: {
                if model.isSubmitting {
                    ProgressView().controlSize(.small)
                        .frame(minWidth: 44)
                } else {
                    HStack(spacing: 8) {
                        Text(submitTitle)
                        Text("⌘↵").accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(ComposerSendStyle())
            .fixedSize()
            .disabled(!model.canSubmit || draft.isClosing)
        }
    }

    private func replyPreview(_ post: PostDisplay) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RemoteImage(url: post.avatarURL, maxPointSize: 28) { phase in
                if case let .success(image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    theme.avatarPlaceholder
                }
            }
            .frame(width: 28, height: 28)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    let name = post.authorDisplayName.isEmpty ? post.authorHandle : post.authorDisplayName
                    Text(name)
                        .font(.app(.caption, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    if let handle = handleCaption(name: name, handle: post.authorHandle) {
                        Text(handle)
                            .font(.app(.caption2))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                    }
                }
                Text(post.body)
                    .font(.app(.caption))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(2)
            }
        }
        .allowsHitTesting(false)
        .padding(8)
        .background(theme.surface.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.hairline, lineWidth: 1))
    }

    /// Read-only preview of the post being quoted, shown inside the composer so the
    /// author sees what they are quoting. Hit testing is disabled so it cannot steal
    /// taps from the editor.
    private func quotePreview(_ post: PostDisplay) -> some View {
        PostRowView(post: post, density: .compact, now: Date(), showReplyMarker: false)
            .allowsHitTesting(false)
            .padding(8)
            .overlay(
                RoundedRectangle(cornerRadius: 10).strokeBorder(theme.hairline, lineWidth: 1)
            )
    }

    private var submitShortcuts: some View {
        ZStack {
            Button("") { submitIfPossible() }
                .keyboardShortcut(.return, modifiers: [.command])
            Button("") { submitIfPossible() }
                .keyboardShortcut(.return, modifiers: [.control])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func submitIfPossible() {
        guard model.canSubmit, !draft.isClosing else { return }
        Task { await draft.submit() }
    }

    private func close() {
        guard !model.isSubmitting, !draft.isClosing else { return }
        Task {
            if await draft.close() { onClose() }
            else { closeFailed = true }
        }
    }

    private var imageStrip: some View {
        VStack(spacing: 8) {
            ForEach($model.images) { $image in
                HStack(alignment: .top, spacing: 8) {
                    if let nsImage = NSImage(data: image.data) {
                        Image(nsImage: nsImage).resizable().scaledToFill()
                            .frame(width: 56, height: 56).clipped().cornerRadius(6)
                    }
                    AltTextField(text: $image.alt, font: Self.editorFont(size: AppTypography.pointSize(.body)), onCancel: close)
                    Button { model.images.removeAll { $0.id == image.id } } label: {
                        Image.icon(.circleX)
                    }
                    .accessibilityLabel("画像を外す")
                }
            }
        }
    }

    /// The single attached video: a poster thumbnail with a play badge, an alt-text
    /// field, and a remove button. A video is exclusive with images.
    private var videoStrip: some View {
        HStack(alignment: .top, spacing: 8) {
            ZStack {
                if let videoPoster {
                    Image(nsImage: videoPoster).resizable().scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 6).fill(theme.surface)
                }
                Image.icon(.circlePlay)
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
            }
            .frame(width: 72, height: 56).clipped().cornerRadius(6)
            AltTextField(text: videoAltBinding, font: Self.editorFont(size: AppTypography.pointSize(.body)), onCancel: close)
            Button { model.video = nil; videoPoster = nil } label: {
                Image.icon(.circleX)
            }
            .accessibilityLabel("動画を外す")
        }
    }

    /// Binds the alt-text field to the optional video's `alt`.
    private var videoAltBinding: Binding<String> {
        Binding(get: { model.video?.alt ?? "" }, set: { model.video?.alt = $0 })
    }

    /// Status line shown while a video post is in flight (the upload + processing
    /// can take a while, unlike an image post).
    private var phaseLabel: String? {
        switch model.submitPhase {
        case .uploadingVideo: return "動画をアップロード中…"
        case .processingVideo: return "動画を変換中…"
        case .posting, .idle: return nil
        }
    }

    /// Resolve the current app family at the caller's already-scaled size.
    private static func editorFont(size: CGFloat) -> NSFont {
        NSFont(name: AppTypography.family, size: size)
            ?? .systemFont(ofSize: size)
    }

    /// Append already-encoded attachments while there is still room. Shared by the
    /// file importer, the editor paste/drop intake, and would-be future sources.
    private func appendEncoded(_ items: [(data: Data, mimeType: String)]) {
        for item in items where model.canAddImage {
            model.images.append(ComposeImage(data: item.data, mimeType: item.mimeType))
        }
    }

    /// Attach images pasted or dropped onto the editor (intercepted by
    /// `AttachingTextView`). The snapshot's bytes are encoded for upload here.
    private func attach(_ snapshot: PasteboardImageSnapshot) {
        appendEncoded(ComposerMediaIntake.attachments(from: snapshot))
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else { return }
        var encoded: [(data: Data, mimeType: String)] = []
        for url in urls {
            guard url.startAccessingSecurityScopedResource() else { continue }
            defer { url.stopAccessingSecurityScopedResource() }
            if let item = ImageEncoder.encodeForUpload(url: url) { encoded.append(item) }
        }
        appendEncoded(encoded)
    }

    private func handleVideoImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result, let url = urls.first, model.canAddVideo else { return }
        Task {
            guard let loaded = await VideoAttachment.load(url: url) else { return }
            guard model.images.isEmpty, model.video == nil else { return }
            model.video = loaded.video
            videoPoster = loaded.poster
        }
    }

    /// Accept images dropped onto the sheet. Finder files arrive as file URLs (kept
    /// as-is when small); images dragged from a browser or other app arrive as raw
    /// data. Each provider's bytes are encoded off the main actor, then appended on
    /// the main actor while there is still room (`canAddImage`).
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let model = self.model
        @Sendable func append(_ encoded: (data: Data, mimeType: String)?) {
            guard let encoded else { return }
            Task { @MainActor in
                guard model.canAddImage else { return }
                model.images.append(ComposeImage(data: encoded.data, mimeType: encoded.mimeType))
            }
        }

        var accepted = false
        for provider in providers {
            // Finder image files conform to file-url (and also to image); browser drags
            // expose a web url plus raw image data. Check file-url specifically so a web
            // url doesn't shadow the image-data path below.
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    append(ImageEncoder.encodeForUpload(url: url))
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    append(ImageEncoder.encodeForUpload(data: data))
                }
            }
        }
        return accepted
    }

    private var authorAvatar: some View {
        RemoteImage(url: authorAvatarURL, maxPointSize: 29) { phase in
            if case let .success(image) = phase {
                image.resizable().scaledToFill()
            } else {
                theme.avatarPlaceholder
            }
        }
        .frame(width: 29, height: 29)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// An attachment button in the composer footer: the bare icon in the link color,
/// dimmed when it cannot be used.
private struct ComposerToolStyle: ButtonStyle {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(theme.link)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
            .contentShape(Rectangle())
    }
}

/// The composer's send button: a capsule in the accent color.
private struct ComposerSendStyle: ButtonStyle {
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(.body, weight: .bold))
            .foregroundStyle(theme.accentForeground)
            .padding(.vertical, 9)
            .padding(.horizontal, 18)
            .background(Capsule().fill(theme.accent))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}
