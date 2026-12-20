#!/usr/bin/env python3
"""Export the shared YoruMimizuku artwork with ImageMagick 7."""

import json
from pathlib import Path
import shutil
import struct
import subprocess

HERE = Path(__file__).resolve().parent
MASTER = HERE / "AppIcon-master.png"
APPS = HERE.parents[1] / "apps"


def export_catalog(platform):
    catalog = APPS / platform / "Assets.xcassets" / "AppIcon.appiconset"
    images = json.loads((catalog / "Contents.json").read_text())["images"]
    for image in images:
        points = float(image["size"].split("x")[0])
        pixels = int(points * int(image["scale"].removesuffix("x")))
        output = catalog / image["filename"]
        args = ["magick", str(MASTER)]
        if platform == "macos":
            # Apply the existing 100px inset and 185px corner radius at 1024px
            # before downsampling so the small icons keep antialiased edges.
            args += [
                "-resize", "824x824", "-background", "none", "-gravity", "center",
                "-extent", "1024x1024",
                "(", "-size", "1024x1024", "xc:black", "-fill", "white",
                "-draw", "roundrectangle 100,100 923,923 185,185", ")",
                "-alpha", "off", "-compose", "CopyOpacity", "-composite",
            ]
            fmt = "PNG32"
        else:
            # iPadOS masks the full-bleed image. Even the marketing PNG must be RGB.
            fmt = "PNG24"
        subprocess.run(
            [*args, "-resize", f"{pixels}x{pixels}", "-strip", f"{fmt}:{output}"],
            check=True,
        )
        if image["idiom"] == "ios-marketing":
            shutil.copyfile(output, catalog.parent / "AppMark.imageset" / "AppMark.png")


def export_windows():
    # Match scripts/windows/make-appicon.ps1 (one 256px PNG at offset 22).
    png = (APPS / "macos/Assets.xcassets/AppIcon.appiconset/icon_256x256.png").read_bytes()
    header = struct.pack("<HHHBBBBHHII", 0, 1, 1, 0, 0, 0, 0, 1, 32, len(png), 22)
    (APPS / "windows/App/Assets/AppIcon.ico").write_bytes(header + png)


if __name__ == "__main__":
    export_catalog("macos")
    export_catalog("ipados")
    export_windows()
