# Web build

`export_presets.cfg` has a **Web** preset. It builds from Windows (unlike
iOS), and the result runs in a browser - including Safari on a phone, which
is the quickest way to play this on an iPhone with no signing involved.

```
godot --headless --path . --export-release "Web" build/web/index.html
```

Output is about 47 MB: a 37.7 MB `.wasm`, an 8.4 MB `.pck`, and a small
loader. Serve the folder over HTTP (opening `index.html` from disk will not
work - browsers refuse to fetch the wasm from `file://`).

## Two things the web build forced

**The renderer had to change.** The project was Forward+ when it was 3D, and
nothing it does now needs that - it is flat 2D polygons and lines. Web needs
**Compatibility** (WebGL 2), so the project is now Compatibility everywhere.
That is a gain, not a compromise: it also runs on older iPhones that the
Vulkan-based Mobile renderer drops.

**Touch detection was wrong, and would have made the web build unplayable on
a phone.** `Platform.touch` tested `OS.get_name()` for "iOS" or "Android" -
but a web build in Safari on an iPhone reports its OS as **"Web"**. So the
touch controls would never have appeared on the one device most likely to be
running this, and the game has no other way to push the rock. It now asks
`DisplayServer.is_touchscreen_available()`, which is the question actually
being asked.

## Known: the menus clip on narrow screens

The main menu, Saves and shop panels are laid out for a wide desktop
viewport, with fixed offsets - the menu column is pinned 110 units from the
left and the save-slot panel is a fixed 800 units wide. At 800x600 and below
the right-hand edge clips; on a phone it is worse.

**This is pre-existing and was not introduced by the 2D or mobile work** - it
was simply never visible on a 1600x900 desktop. The in-game HUD and the game
itself scale correctly; it is only the full-screen menu panels.

I attempted a fix during this session - centring the menu column and moving
to a portrait design size - and it made the desktop layout worse, so it was
reverted rather than left half-done. The right fix is to give those panels
proportional anchors and a max width, and to verify at several aspect ratios.
