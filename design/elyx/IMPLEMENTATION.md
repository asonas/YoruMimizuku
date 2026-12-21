# YoruMimizuku デスクトップ実装引き継ぎ

**「フォロー中」の返信表示を実装する場合は、[専用の引き継ぎ](IMPLEMENTATION-REPLIES.md) を優先する。** 以下の A から始める依頼とは別の作業単位。

## 次のセッションへの依頼文

> リポジトリ直下の AGENTS.md、docs/wiki/index.md、Elyx プロジェクトの IMPLEMENTATION.md と screens/desktop.md を読み、現行の macOS / Windows クライアントと設計案の差分を確認してください。最初の作業単位は下記 A（外観とウィンドウ構成）。既存機能を残し、実装後に両テーマの比較、実行した検証、未確認の OS と残課題を報告してください。B 以降の挙動変更は見た目の変更と分けてください。

## 資料と優先順位

- 対象は macOS（SwiftUI）と Windows（WinUI 3）だけ。Web 化、モバイルへの展開、アプリアイコンの再生成は対象外。これは設計の引き継ぎであって、以下の機能が実装済みという意味ではない。
- 差分の判断は [2.5.0-dev.6 の決定事項](IMPLEMENTATION-GAPS.md) を優先する。差分確認時の本体は Git `e779d53`。作業開始時には現在のブランチ・差分・各 OS の実装を読み直す。本体のパスはリポジトリルート基準、以下の相対リンクはこのファイル基準。設計フォルダは本体ルート内の `design/elyx/`。別 worktree に未追跡の設計ファイルは引き継がれないため、作業前に元の設計フォルダを参照できるか確認する。
- [デスクトップ比較](screens/desktop.elyx)：左2列は macOS、Windows の順。右2列はユーザーアイコン選択後の `macOSProfile` / `windowsProfile`（下段は末尾 `Dark`）。右端ペインは [author.elyx](blocks/author.elyx)。`apps/macos/Views/AuthorView.swift`、`apps/windows/App/Views/AuthorView.xaml` を参照し、中央と独立した閲覧を維持する。上段 `macOS` / `windows` はライト、下段 `macOSDark` / `windowsDark` はダーク。返信中と引用送信失敗は**どちらの OS にも必要な状態**であって OS 固有の仕様ではない。
- [サイドバー比較](screens/sidebar.elyx)：表示・非表示・項目多数。[操作仕様](screens/desktop.md)：入力、状態遷移、復旧。部品は [ナビゲーション](blocks/sidebar.elyx)、[タイムライン](blocks/feed.elyx)、[投稿](blocks/post.elyx)、[会話と入力欄](blocks/thread.elyx)。Elyx は静的な見本で、操作や永続化を実装するコードではない。
- **明示された要件**：両テーマを同等に扱う。ウィンドウ内にアプリ名の見出しやアプリロゴを置かない。更新済みの月とミミズクは本体のアセットを正とし、Dock / タスクバー等に残す。アカウントの顔・操作アイコンは残す。夜景は任意で一覧を隠さない。既存機能は廃止しない。
- **設計提案**：新着の保留、ペイン内投稿、永続下書き、送信結果の照合など。現行の不具合と断定しない。本体の挙動はコード、意図と OS 差は wiki / ADR で確認する。モックにない操作を削除したり、例示の数字やアカウントを固定したりしない。

## UI を追加する前のデータ確認

各表示項目について Lexicon の型、取得 API、認証・閲覧条件、両 OS のモデルへのマッピングを確認する。API で返ることと、アプリが現在デコードしていることを区別する。端末内の下書きや新着件数はローカルな状態として扱い、サーバーの集計値と混同しない。

- プロフィールは `app.bsky.actor.getProfile` → `app.bsky.actor.defs#profileViewDetailed`。必須は `did` と `handle`。`displayName`、`avatar`、`description`、`followersCount`、`followsCount`、`postsCount` は任意。欠損時は名前をハンドルで代替、画像をプレースホルダーにし、自己紹介は省略。件数の未取得を 0 としない。表示できない値はコピー不可。
- 2.5.0-dev.6 の `apps/macos/Timeline/LiveAuthorProfileLoader.swift` は `description` と3種の件数をマッピング済み。Windows 側も Core → Interop → App の各段を確認する。ユーザー投稿の取得は `app.bsky.feed.getAuthorFeed`。ページ内の件数から投稿総数を推定しない。
- 副次操作は絵記号とアクセシブルな操作名を組み合わせる。プロフィールのコピーは [操作仕様](screens/desktop.md) と `blocks/author.elyx` の `copyPreview` / `copyPreviewDark` を参照。

## 着手前に読む本体資料

`docs/wiki/design-system.md`、`docs/wiki/behaviors/{app-shell,timeline-streaming,timeline-media-layout,compose-post}.md`、`docs/wiki/platforms/{macos,windows}.md`。ルートの手順に従って worktree で作業し、テストは一つずつ追加する。Swift と C# は別実装。共通の仕様を同じケースで検証する。共有 Swift 部品を変える場合は対象外の iPadOS に波及させない。

| 領域 | macOS：`apps/macos/` 以下 | Windows：`apps/windows/App/` 以下 |
|---|---|---|
| 外観・設定 | `Theme.swift`、`DisplaySettings.swift`、`Views/SettingsView.swift` | `Services/ThemeService.cs`、`Services/AppSettings.cs`、`Views/SettingsView.xaml` |
| ウィンドウ・移動 | `Views/MainWindowView.swift`、`SidebarView.swift`、`WorkspaceCommands.swift`（後二つも Views 配下） | `MainWindow.xaml` と `.xaml.cs`、`ViewModels/WorkspaceViewModel.cs` |
| タイムライン | `Views/FeedView.swift`、`Views/PostRowView.swift`、`Views/TimelineRowView.swift` | `Views/FeedView.xaml`、`Views/PostBody.cs`、`ViewModels/TimelineViewModel.cs`、`ViewModels/PostItem.cs` |
| 詳細・入力 | `Views/DetailPaneView.swift`、`Views/ConversationView.swift`、`Views/ComposerView.swift`、`Views/ComposerTextView.swift` | `Views/ConversationView.xaml`、`Views/ComposerDialog.xaml`、`ViewModels/ThreadViewModel.cs`、`ViewModels/ComposerViewModel.cs` |

## A. 外観・ナビゲーション（最初の作業単位）

1. 変更前にフォロー中、会話、投稿、設定を確認。可能ならテストアカウントまたはカタログで比較画像を残す。実ユーザーの投稿・通知・認証情報は資料に含めない。
2. `core/Sources/YoruMimizukuKit/DesignTokens.swift`、`DesignMetrics.swift` と各 OS のテーマ解決処理を利用する。色を View ごとに直書きしない。既存の randoma11y、文字サイズ、密度、高コントラスト設定を壊さない。システム追従を初期値とし、ライト／ダークの固定も可能にする案。外観変更で ViewModel や入力内容を初期化しない。
3. 基準は 1264 × 900 の論理サイズ。左 236、中央 600、右 428、サイドバー下のアカウント欄 78。ログイン中の ID は左下だけに表示し、中央と右の上部に独立したタイトル行や空白を残さない。macOS の信号ボタンは左上、Windows のウィンドウ操作は右ペイン見出し右端の予約領域に収め、ドラッグ領域と操作領域を分ける。絶対座標で固定せず、ネイティブのタイトルバー、分割幅変更、折りたたみを優先。中央は常にタイムライン1本。狭い場合は左を縮小し、必要なら詳細を重ね、閉じると元の投稿へ戻す。タイトルバーのウィンドウ操作ボタンは OS 標準のものを使う。読み上げ用ウィンドウ名は保持する。
4. 投稿行の参考値は左右 24、顔 42、顔と本文の間 14、画像角丸 12。本文は既存のシステムフォントと利用者設定を尊重。長い日本語、URL、拡大文字で折り返す。写真はテーマによる色補正をしない。通常文字は各背景上で 4.5:1 以上を確認。色以外に形・選択状態・読み上げ名も使う。
5. 夜景は [明色用](resources/assets/ridge-light.svg) / [暗色用](resources/assets/ridge.svg)。固定領域を除いた一覧の可視高から、装飾を除く全項目の自然高を引く。**設定オンかつ余白 ≥ 204** のときだけ下端に表示。203 以下なら隠し、設定値は保持。可視行数だけで判断しない。非表示時に空の領域を予約しない。装飾はフォーカス・ヒットテスト・読み上げの対象外。項目過多ならフィード〜フィルターだけスクロール。夜景は初期オフ。既存ユーザーの選択は維持し、設計例はオンの状態。
6. 既存のピン留めフィード・リストは読み取り専用。モックの「＋」を根拠に書き込み API を追加しない。作成手段のない箇所には無効なボタンを出さない。フィルターの作成・編集・削除、検索から保存、アカウント切替、再認証、設定、既存のキー操作を維持。下書きは Windows で表示。macOS は作業単位 C で復元・破棄まで実装するまでは非表示。

配色の参照先はライトが [colors.elyx](tokens/colors.elyx) の **`night`**（名前に注意）、ダークが [dark.elyx](tokens/dark.elyx) の `dark`。次は標準テーマでの対応。

| 役割 | ライト | ダーク |
|---|---|---|
| 本文面 / 左右 / 入力面 | `#FFFFFF` / `#F5F7FC` / `#FFFFFF` | `#111521` / `#181D2C` / `#22293E` |
| 見出し / 本文 / 補助 | `#121E36` / `#243149` / `#53647D` | `#F2F4FF` / `#DCE1F0` / `#9DAAC2` |
| 境界 / 選択投稿 / 選択メニュー | `#DDE3EE` / `#ECF3FF` / `#DEE8FF` | `#30374A` / `#1A2339` / `#2B3856` |
| 主ボタン背景 / 前景 | `#345DCE` / `#FFFFFF` | `#98B5FF` / `#111521` |
| リンク / リポスト / いいね | `#274FB3` / `#08735D` / `#C02756` | `#A1B9FF` / `#6DDABF` / `#FF819E` |
| エラー面 / 見出し | `#FFF0EB` / `#9C3523` | `#392A31` / `#FFBAAB` |

### 設定画面

[設定の比較](screens/settings.elyx) は左下の歯車から開く。上段は macOS のライト、下段は Windows のダークを例示。外観は両 OS ともシステム・ライト・ダークに対応。表示、文字と配色、通知と更新の3区分。会話密度・フォントのプレビューはサンプル投稿で即時に更新。フォントファミリと Dock バッジは macOS のみ。randoma11y の適用と初期化、更新チャンネル切替の注意表示は現行の挙動を維持する。バージョンは本体から取得。夜景オフ時は設定画面の風景も隠す。

## B. 読む・反応する（挙動変更を独立して検証）

- 新着受信と表示への反映を分離。既存のページング・重複除去を維持する。中央の「フォロー中」では自己返信も含めて親子をまとめず取得順を保つ。他の表示元のスレッド整列は変えない。先頭の可視行とその相対位置をアカウント・タブごとに保持。アンカー削除時は近傍の残存行へ。自動更新、手動更新、タブ往復、メディア読込後に検証。
- 本文、顔、画像、返信、リポスト／引用、いいね、リンク、その他のクリックを分離。子ボタン操作で本文を同時に開かない。URI が同じ投稿は一覧・会話で反応状態を同期し、失敗時は件数も戻す。投稿者の識別は表示名でなく DID。キーボードの移動は表示順に従い、入力欄にフォーカスがあるときは文字入力を奪わない。

## C. 投稿と復旧（保存・再送の契約を先に決める）

- 既存の投稿モデルを再利用し、右ペインへ移しても送信元 DID、返信 root / parent、引用先 URI / CID をセッションに固定。別行・別アカウント・別ウィンドウへ切替後に誤送信しない。IME 変換中の Enter は送信しない。画像と動画の排他、ALT、文字数とバイト制限を本体の検証に通す。
- 保存先・添付の保持と削除・ログアウト時の扱いを決めてから永続化する。保存に成功するまで「保存しました」と表示しない。下書き未実装時は既存の破棄確認を維持。オフラインと送信結果不明を区別し、後者は同じレコードキーの照合可否を API 層で先に確認。照合できない場合に自動再送しない。成功確認前に原稿を消さない。

## 検収と報告

各作業単位に該当する項目を macOS / Windows 別に記録する。実行していないものは「未確認」とする。

- [ ] A：ライト・ダークと OS 追従、通常幅・狭幅、文字拡大、ロゴなし、設定再起動後の復元。夜景オフ／オン、余白 203・204、長い一覧とリサイズ。アカウント欄と一覧が重ならない。
- [ ] A：フォロー中・通知・検索・フィード・リスト・フィルター・プロフィール・会話・レコード・投稿へ到達可能。ショートカット、VoiceOver / Narrator の順序と名前を確認。
- [ ] B：新着・更新・戻る・タブ切替で読書位置を維持。連打、失敗、別表示の同一投稿、既存リポストの取り消しを確認。
- [ ] C：日本語変換・絵文字・添付競合・別アカウント・保存失敗・認証切れ・タイムアウト・再起動を偽サービスで再現。実アカウントにテスト投稿しない。

本体ルートから実行する検証例：

```sh
# macOS（Xcode / XcodeGen）
mise run generate
mise run test:core
xcodebuild test -scheme YoruMimizuku -project YoruMimizuku.xcodeproj -destination 'platform=macOS'
```

```powershell
# Windows（.NET 10 / WinUI 3）
.\scripts\windows\ci.ps1
```

macOS は DEBUG の「ヘルプ → デザインカタログ」と `-YMAppearance light` / `-YMAppearance dark` を活用。スナップショットは差分を目視してから意図したものだけ更新。挙動変更時は本体 AGENTS.md に沿って wiki と OS 差分を更新し、`mise run wiki:lint` を実行。報告には変更した範囲、比較画像、検証結果、意図した差と未検証項目を残す。
