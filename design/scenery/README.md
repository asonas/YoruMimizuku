# Sidebar scenery

The night ridge drawn at the foot of the macOS sidebar when 設定 → 表示 →
「サイドバーに夜景を表示」 is on and the list leaves at least 204pt free
(`SidebarScenery`). `ridge-light.svg` is the pale moonlit version for the light
appearance and `ridge-dark.svg` the night version for the dark appearance. Each is
236 × 204 and starts at the top with the sidebar color of its appearance, so the
picture fades into the sidebar.

Both come from the desktop design (`ridge-light.svg` and `ridge.svg` in the Elyx
project's `resources/assets`). The app bundle copies this folder as `scenery`.
