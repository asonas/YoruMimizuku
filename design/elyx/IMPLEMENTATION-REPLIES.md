# 実装引き継ぎ｜「フォロー中」の返信を時系列に戻す

## 次の実装セッションへの依頼

> macOS と Windows の中央「フォロー中」で、返信を親とまとめずフィードの取得順に表示してください。返信行だけに返信先を示し、親子の文脈は右の会話で読めるようにします。下記の再現ケースをテストにしてから変更し、両テーマの比較、実行したテスト、未検証の OS と残課題を報告してください。

設計決定・本体未実装。調査基準は Git `449cc56`。着手時にルートの `AGENTS.md`、[共通の実装手順](IMPLEMENTATION.md)、`docs/wiki/behaviors/timeline-streaming.md` と最新の差分を確認する。本体パスはリポジトリルート基準。

- [ライト／ダークの見本](blocks/feed.elyx)：2行目は他者宛て、4行目は自己返信。[投稿部品](blocks/post.elyx) の `entry.replyContext` と[操作仕様](screens/desktop.md) を参照。値は例示。
- 対象外：検索、保存フィルター、リスト、カスタムフィード、ユーザータイムライン、通知、iPadOS。共有のスレッド整列処理そのものは削除しない。右の会話では[縦線の既存仕様](IMPLEMENTATION-GAPS.md)を維持する。

## 最初に固定する再現ケース

取得順が `R（36秒前、Pへの自己返信） → A（6分前） → B（11分前） → P（2時間前）` のとき、表示も **R → A → B → P**。`P → R → A → B` にはしない。P が未取得なら挿入しない。次ページで P を受信しても R を移動しない。R を選ぶと右に P と R が表示され、R が見える。中央の選択と読書位置は変えない。

## 表示と操作

| 条件 | 行の文脈表示（名前の行の上） |
|---|---|
| 通常投稿・返信の根拠なし | なし。余白も増やさない |
| 返信者と直接の親の著者 DID が一致 | 自分の投稿への返信 |
| 別の著者で親の有効な handle が表示可能 | @handle への返信 |
| 返信と確認できるが、親が削除・ブロック・制限・未取得、または宛先を確認できない | 返信 |

「自分」は返信を書いた本人。ログイン中のアカウントとの比較ではない。ルートや直前の行から宛先を推定しない。DID の欠損同士を一致としない。閲覧不可の親を古いキャッシュで補わない。

- [corner-up-left](resources/assets/corner-up-left.svg) 14px、間隔6px、ラベル12px・通常ウェイト。両方とも時刻と同じセカンダリ色。名前の行の上の「文脈表示」の位置に置く。文字は投稿者名・本文の左端に揃え、矢印はその左（アバターの列の右端寄り）にはみ出させる。名前の列には名前の行だけを並べ、アバターの上端は名前の行に揃える。標準時は高さ16px＋下4px。長いハンドルは末尾の「への返信」を残して省略。拡大時は文字を切らない。
- 文脈表示は返信とリポストで共通の位置とする。「〜がリポスト」も同じ形（`repeat-2` を矢印と同じ位置、文字を名前の左端）。リポストされた返信はリポスト表示、返信表示の順に同じ位置へ2行で置く。
- 2026-12-22 改訂：一時、返信表示を名前の行の下に移したが、文脈表示の位置を固定して返信とリポストをそろえる方針に戻した。矢印をアバターの列に出すことで、文字が名前の左端に並んでも名前の2段目には見えにくくなる。
- 親の顔・本文・画像・縦線は中央に追加しない。ラベルは操作ではなく行の読み上げに含め、矢印は装飾扱い。吹き出しは従来どおり返信入力。本文選択は返信自身の URI で会話を開く。親が読めなくても返信を表示し、入力中の宛先を変更しない。

## 実装の順序

### 1. 取得順を表示順にする

認証済み `app.bsky.feed.getTimeline` の結果を既存のミュート・重複除去・新着保留処理に通し、残った行の順序を維持する。`createdAt` で再ソートしない。リポストの行識別子と反応同期用の投稿 URI を混同しない。表示元を呼び出し側から明示し、画面タイトルでは判定しない。

- **macOS**：`apps/macos/Views/FeedView.swift` の `FeedThreading.arrange` 呼び出しを全件確認。フォロー中だけ取得順の行列を使い、両接続フラグを false にする。描画、先頭フォーカス、j/k、スクロール復元で同じ順序を参照する。`TimelineRowView.swift` → `PostRowView.swift` の `showReplyMarker`、`replyMarker` と行の等価比較を確認する。
- **Windows**：`apps/windows/App/ViewModels/TimelineViewModel.cs` の `ApplyThreadingAsync` でフォロー中だけ `FeedArrangeAsync` と `Posts.Move` を通さない。再利用行の `SetThreadConnectors(false, false)` を保証。初期表示、追加取得、新着反映、ミュート後に並びが戻らないこと。`PostItem.cs` の `IsReply`、`ReplyMarkerText`、`ReplyVisibility` と `Views/FeedView.xaml` の既存表示を更新し、ラベルを二重に作らない。

### 2. 親が読めない返信を通常投稿と区別する

`app.bsky.feed.defs#feedViewPost.reply` の `parent` は `postView` のほか `notFoundPost`、`blockedPost` 等を取り得る。両 OS とも親を復元できないと表示モデルの親参照が空になり、通常投稿と区別できなくなる。親オブジェクトと独立して返信の有無を保持する。`feedViewPost.reply` の存在、または `app.bsky.feed.post` の `record.reply` が根拠。後者が未マッピングならデコードを追加する。`replyCount` は根拠にしない。ラベルのために行ごとの追加通信は行わない。

- **Swift**：`core/Sources/BlueskyCore/Models/Timeline.swift` の `ReplyRef.parent` → `core/Sources/YoruMimizukuKit/PostDisplay+Mapping.swift` → `PostDisplay.swift`。親は `replyParent?.post`、比較は `authorDID`、表示は `authorHandle`。既存の初期化・サンプルと共有利用先も確認。
- **C#**：`apps/windows/Core/Timeline.cs` の `ReplyRef.Parent` → `Core/PostDisplay.cs` の `From(FeedViewPost)` → `Interop/CoreDtos.cs`・`Interop/Dtos.cs` → `App/ViewModels/PostItem.cs`（すべて `apps/windows/` 配下）。`ReplyParentDto.AuthorDid` は `[JsonIgnore]`。実際の受け渡し経路で欠落しないか検証し、必要なら Core 側で自己返信判定を行い、判定結果を DTO に渡す。

### 3. 右の会話を確認する

`apps/macos/Views/ConversationView.swift` と `apps/windows/App/Views/ConversationView.xaml`・`ViewModels/ThreadViewModel.cs` を確認。既存の `app.bsky.feed.getPostThread` の閲覧可能な祖先だけを表示する。深い会話や遅延読込でも選んだ返信を画面内に保ち、選択を切り替えた後に古い応答で上書きしない。

## 完了条件

- [ ] 再現ケースを両 OS のフォロー中の表示順テストに追加。初回、ページ境界、新着反映、再読込で同じ結果。既存の `FeedThreadingTests` は他の表示元用に維持。
- [ ] 別人宛て、自己返信、親なし、ブロック、DID 欠損、ルートと直接の親が異なる返信、返信のリポストをデコードから表示まで検証。通常投稿の高さは不変。
- [ ] 新着保留中に読書位置が飛ばない。反映後の位置復元、j/k、会話の開閉、下書き保持、リポストの重複除去と反応同期を確認。
- [ ] ライト／ダーク、狭い幅、文字拡大、VoiceOver／Narrator で確認。個人情報を含まない比較画像と、実機未確認の項目を記録する。
