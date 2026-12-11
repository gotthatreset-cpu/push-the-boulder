#!/usr/bin/env python3
"""Check an exported Windows exe is actually complete.

Three things have gone wrong in this project that a "the file exists" check
would have passed:

  * the pack was shipped as a separate .pck, so the exe died on its own,
  * the exe carried the stock Godot icon because application/icon was empty,
  * the version metadata described the game as first-person, which it has
    not been since the 2D port.

The icon check matters most in CI. Godot writes Windows icon and version
resources with its own PE code, and the CI job exports from a Linux runner,
which is not where this was verified by hand. If that path ever differs, the
build would silently ship with Godot's icon.

Usage: check_windows_exe.py <exe> <ico>
Exit status is 0 only if every check passes.
"""

import os
import struct
import sys


def icon_images(ico: bytes):
    """Yield (w, h, payload) for each image in an .ico."""
    count = struct.unpack_from("<H", ico, 4)[0]
    for i in range(count):
        off = 6 + i * 16
        w = ico[off] or 256
        h = ico[off + 1] or 256
        size, data_off = struct.unpack_from("<II", ico, off + 8)
        yield w, h, ico[data_off : data_off + size]


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    exe_path, ico_path = sys.argv[1], sys.argv[2]

    exe = open(exe_path, "rb").read()
    ico = open(ico_path, "rb").read()
    failures = []

    size = os.path.getsize(exe_path)
    print("exe: %s (%.1f MB)" % (exe_path, size / 1048576))

    # 1. The pack is inside. The engine alone is ~105 MB, the pack ~8.5 MB.
    if size < 110_000_000:
        failures.append("exe is too small to contain the embedded game pack")

    # 2. Every icon image made it into the resource section. Compare a slice
    #    from the middle of each payload: the leading DIB header is similar
    #    across sizes and would give false matches.
    embedded = 0
    for w, h, payload in icon_images(ico):
        probe = payload[40:140] if len(payload) > 200 else payload
        ok = probe in exe
        embedded += ok
        print("  icon %3dx%-3d %7d bytes  %s" % (w, h, len(payload), "ok" if ok else "MISSING"))
    if embedded == 0:
        failures.append("no icon images found in the exe; it has Godot's icon")
    elif embedded < len(list(icon_images(ico))):
        failures.append("only %d icon images embedded" % embedded)

    # 3. Version metadata, stored UTF-16LE in VS_VERSION_INFO.
    for text, want in [
        ("Push the Boulder", True),
        ("A 2D incremental game about pushing a boulder", True),
        ("A first-person incremental game", False),
    ]:
        present = text.encode("utf-16-le") in exe
        print("  %-46s %s" % (text[:44], "present" if present else "absent"))
        if present != want:
            failures.append(
                "%r should be %s" % (text, "present" if want else "gone")
            )

    if failures:
        print("\nFAILED:")
        for f in failures:
            print("  - " + f)
        return 1
    print("\nall checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
