import AppKit
import SwiftUI
import YoruMimizukuKit

struct DraftsPopover: View {
    @ObservedObject var drafts: AccountDrafts
    var now: Date = Date()
    var onOpen: (UUID) -> Void
    var onFailure: (String) -> Void
    @EnvironmentObject private var theme: ThemeStore
    @State private var discarding: DraftSummary?

    var body: some View {
        VStack(spacing: 0) {
            Text("下書き")
                .font(.appSize(14, weight: .bold))
                .foregroundStyle(theme.bodyText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                contents
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 392)
        .background(theme.surfaceElevated)
        .alert("下書きを破棄しますか？", isPresented: Binding(
            get: { discarding != nil }, set: { if !$0 { discarding = nil } }
        ), presenting: discarding) { summary in
            Button("編集を続ける", role: .cancel) { discarding = nil }
                .keyboardShortcut(.defaultAction)
            Button("破棄する", role: .destructive) {
                discarding = nil
                Task {
                    do {
                        if try await !drafts.discard(summary) {
                            onFailure("別のウィンドウで変わったため、破棄しませんでした")
                        }
                    }
                    catch { onFailure("下書きを破棄できませんでした") }
                }
            }
        } message: { _ in
            Text("本文と添付を、この Mac から削除します。")
        }
    }

    private var contents: some View {
        VStack(spacing: 0) {
            if drafts.isListUnavailable {
                VStack(spacing: 8) {
                    Text("下書きを読めませんでした")
                    Button("もう一度読む") { Task { await drafts.reload() } }
                }
                .font(.appSize(13)).foregroundStyle(theme.secondaryText)
                .frame(maxWidth: .infinity).padding(16)
            } else if drafts.listing.drafts.isEmpty && drafts.listing.unreadable.isEmpty {
                Text("下書きはありません")
                    .font(.appSize(13)).foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity).frame(height: 72)
            } else {
                ForEach(Array(drafts.listing.drafts.enumerated()), id: \.element.id) { index, summary in
                    DraftPopoverRow(summary: summary, now: now, isOpen: drafts.openIDs.contains(summary.id),
                                    onOpen: { onOpen(summary.id) }, onDiscard: { discarding = summary })
                    if index < drafts.listing.drafts.count - 1 {
                        Rectangle().fill(theme.hairline).frame(height: 1)
                    }
                }
            }
            if !drafts.listing.unreadable.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("読めない下書きが \(drafts.listing.unreadable.count) 件あります。ファイルは消していません。")
                    Button("Finder で表示") {
                        NSWorkspace.shared.activateFileViewerSelecting(drafts.listing.unreadable)
                    }
                }
                .font(.appSize(12)).foregroundStyle(theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
        }
    }
}

private struct DraftPopoverRow: View {
    let summary: DraftSummary
    let now: Date
    let isOpen: Bool
    let onOpen: () -> Void
    let onDiscard: () -> Void
    @EnvironmentObject private var theme: ThemeStore
    @State private var hovered = false

    private var icon: AppIcon {
        switch summary.kind {
        case .reply: .cornerUpLeft
        case .quote: .quote
        case .post: .squarePen
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Icon(icon, size: 14)
                            Text(summary.kindLabel).font(.appSize(12)).lineLimit(1)
                        }.foregroundStyle(theme.link)
                        Text(summary.preview ?? "本文なし")
                            .font(.appSize(14))
                            .foregroundStyle(summary.preview == nil ? theme.secondaryText : theme.bodyText)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Text(isOpen ? "別のウィンドウで編集中" : summary.detail(now: now))
                            .font(.appSize(12)).foregroundStyle(isOpen ? theme.bodyText : theme.secondaryText).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if summary.thumbnailURL != nil || summary.hasVideo {
                        thumbnail.frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(summary.kindLabel)、\(summary.preview ?? "本文なし")、\(isOpen ? "別のウィンドウで編集中" : summary.detail(now: now))")
            Button(action: onDiscard) {
                Icon(.trash, size: 16).foregroundStyle(theme.secondaryText)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("下書きを破棄").accessibilityLabel("下書きを破棄")
            // The click area is larger than the icon, which keeps the row's margins.
            .padding(.horizontal, -6)
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
        .background(hovered && !isOpen ? theme.rowHover : .clear)
        .onHover { hovered = $0 }
        .disabled(isOpen)
    }

    @ViewBuilder private var thumbnail: some View {
        if let url = summary.thumbnailURL {
            RemoteImage(url: url, maxPointSize: 44) { phase in
                if case let .success(image) = phase { image.resizable().scaledToFill() }
                else { theme.navSelection }
            }
        } else {
            ZStack {
                theme.navSelection
                Icon(.circlePlay, size: 20).foregroundStyle(theme.secondaryText)
            }
        }
    }
}
