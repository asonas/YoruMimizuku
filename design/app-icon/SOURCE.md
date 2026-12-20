# App Icon Source

`AppIcon-master.png` is the shared 1254 × 1254 RGB artwork for 夜ミミズク.
It was generated with OpenAI image generation and aligned to the visible
bounds of the moon and owl. The left and right insets are 154 px each.
The top of the moon and tip of the beak are 180 px from their respective edges.

Run `python3 design/app-icon/generate-appicon.py` with Python 3.9+ and
ImageMagick 7. It reads both asset catalogs' `Contents.json` files for sizes
and writes all three platforms' icons.

- macOS uses a transparent inset and rounded corners.
- iPadOS uses opaque square images. The login view clips the full-bleed
  1024 px image from `AppMark.imageset` to its own rounded rectangle.
- Windows embeds the 256 px macOS PNG in `AppIcon.ico`. On Windows,
  `scripts/windows/make-appicon.ps1` can rebuild just this file.

The previous design used [Owl (20398) from The Noun Project](https://commons.wikimedia.org/wiki/File:Owl_(20398)_-_The_Noun_Project.svg)
(CC0 1.0). Its source and generated SVGs are preserved in Git history.
