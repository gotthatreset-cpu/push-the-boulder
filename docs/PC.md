# PC (Windows)

The PC build is a **single self-contained `PushTheBoulder.exe`**, about
113 MB. There is no separate `.pck` to keep next to it and nothing to
install.

## Building it

```
godot --headless --path . --import
godot --headless --path . --export-release "Windows Desktop" build/windows/PushTheBoulder.exe
```

No Windows machine is required. The export only needs Godot's prebuilt
Windows export template, so it runs from Linux or macOS too — which is why
`.github/workflows/windows.yml` uses `ubuntu-latest` rather than paying for
Windows runner minutes.

Grab the artifact from the **Windows build** workflow run if you do not want
to build it yourself.

## What the preset actually sets, and why

| Option | Value | Reason |
|---|---|---|
| `binary_format/embed_pck` | `true` | One file to hand to someone. With it off, the exe quits immediately if the `.pck` is not beside it, which is an easy way to ship a broken download. |
| `application/icon` | `res://assets/icons/icon.ico` | Was empty, so the exe carried the stock Godot icon. |
| `application/file_description` | "A 2D incremental game…" | Said *first-person* until 2026-12-11. It stopped being first-person at the 2D port; the string was simply left behind. |
| `application/file_version` | `1.0.1.0` | Was empty, so Windows showed no version in the file properties. |
| `exclude_filter` | `…, *.ico` | The icon is read at export time; it does not need to ship inside the pack as well. |

The `.ico` is generated from the 1024 px master, not drawn separately:

```
python -c "from PIL import Image; Image.open('assets/icons/icon_1024.png').convert('RGBA').save('assets/icons/icon.ico', sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])"
```

Those six sizes are the ones Windows picks from: 16 in the title bar, 32 on
the taskbar, 48 in Explorer, 256 for extra-large icons.

## Verifying a build

`tools/check_windows_exe.py` checks the three things that have actually gone
wrong here, none of which a "the file exists" test would catch:

```
python tools/check_windows_exe.py build/windows/PushTheBoulder.exe assets/icons/icon.ico
```

It confirms the pack is embedded (by size), that **every** icon image is
present in the PE resource section (by searching for each image's bytes), and
that the version strings are right — including that the old first-person
description is *gone*. The CI job runs it, because the Linux runner exercises
Godot's PE resource writer on a host this was never checked on by hand.

It was tested against a stock Godot binary to confirm it fails when it
should, rather than being a check that always passes.

## Known, and not fixed

**The anti-aliasing settings do nothing.** Launching the build prints:

```
WARNING: 2D MSAA is not yet supported for GLES3.
WARNING: Screen-space AA is only available when using the Forward+ or Mobile renderer.
```

The game runs the Compatibility renderer everywhere, so
`anti_aliasing/quality/msaa_2d` in `project.godot` is inert, and the hill's
edges are still aliased despite a comment there claiming otherwise.

Worse, `apply_quality()` in `autoload/settings.gd` is still the 3D version:
it sets directional shadow resolution, `msaa_3d` and `screen_space_aa` on a
game that has no 3D content. **The Quality option in the menu therefore does
almost nothing**, and logs that warning every time it runs. Fixing it means
deciding what quality should mean for a 2D game — probably 2D MSAA via a
`SubViewport`, or simply removing the option.

Windows will show a SmartScreen warning the first time, because the exe is
unsigned. Signing it needs a code-signing certificate, which is a paid thing
and is not set up.
