"""Verify critical bundle files in an image produced by hdiutil makehybrid."""
from pathlib import Path
from struct import unpack_from
import sys


def verify(image: Path, app: Path) -> None:
    contents = image.read_bytes()
    if contents[:2] != b"ER":
        raise ValueError("Missing Apple disk image header")
    entries = unpack_from(">I", contents, 516)[0]
    if not 1 <= entries <= 63:
        raise ValueError("Invalid partition map count")
    for index in range(1, entries + 1):
        offset = index * 512
        if contents[offset:offset + 2] != b"PM":
            raise ValueError("Invalid partition map entry")
        kind = contents[offset + 48:offset + 80].split(b"\0")[0]
        if kind == b"Apple_HFS":
            start, blocks = unpack_from(">II", contents, offset + 8)
            volume = contents[start * 512:(start + blocks) * 512]
            break
    else:
        raise ValueError("Missing HFS partition")
    if volume[1024:1026] not in (b"H+", b"HX"):
        raise ValueError("Missing HFS Plus volume header")

    for name in (app.name, "MacOS", "Info.plist", "Applications"):
        if name.encode("utf-16-be") not in volume:
            raise ValueError(f"Missing catalog entry {name}")
    for name in ("MacOS/PrismLauncher", "Info.plist", "_CodeSignature/CodeResources", "Resources/AppIcon.icns"):
        source = (app / "Contents" / name).read_bytes()
        if not source or source not in volume:
            raise ValueError(f"Missing or different file {name}")


if __name__ == "__main__":
    verify(Path(sys.argv[1]), Path(sys.argv[2]))
    print("HFS+ header, catalog names, executable, Info.plist, signature manifest, and icon verified.")
