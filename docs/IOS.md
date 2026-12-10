# iOS

## The build itself needs a Mac. That is not a limitation of this project.

Godot's own documentation is explicit:

> You must export for iOS from a computer running macOS with Xcode installed.

The export does not produce a finished app either way — it produces an
**Xcode project**, which you then build and sign in Xcode. Signing uses
Apple's `codesign`, which only exists on macOS.

I confirmed this on this machine rather than taking it on trust:

| | |
|---|---|
| iOS export template installed | yes, `ios.zip`, 203 MB |
| `--export-pack "iOS"` | **succeeds** — 8.8 MB, so every resource and script in the project is iOS-compatible |
| `--export-release "iOS"` | refused, with an empty error list |
| `--export-debug "iOS"` | refused the same way |

The pack succeeding and the binary failing is the whole story: the game is
ready, the host cannot sign it.

**So the port is done and untested on a device.** Everything below is written,
compiles, and is covered by tests that assert behaviour rather than looks. None
of it has run on an iPhone.

## Building it without a Mac: GitHub Actions

`.github/workflows/ios.yml` runs the build on GitHub's `macos-14` runner,
which has Xcode. Push, or run the workflow by hand, and it produces an
**unsigned IPA** as a downloadable artifact.

What it does:

1. Installs Godot 4.7.2 and the matching export templates (cached between
   runs).
2. Imports the project as a separate pass, so an import error does not hide
   behind an export failure.
3. **Runs the validate suite and fails the build if it does not pass** -
   there is no point producing an IPA of a broken game.
4. Exports the Xcode project.
5. Builds with `CODE_SIGNING_ALLOWED=NO`, which is what makes this possible
   without an Apple Developer account.
6. Packages the `.app` into `Payload/` and zips it into a `.ipa`.

### The runner label matters: `macos-14` is retired

The first runs of this workflow were **cancelled before their first step** -
no logs, no error, just a cancelled job. That looks like a billing or quota
problem and it is not one.

I guessed wrong first. A test with one Ubuntu job and one `macos-14` job
showed Ubuntu succeeding and macOS cancelled, which pointed at macOS minutes
billing at 10x on a private repo. Making the repository public changed
nothing - still cancelled. The actual test that settled it ran four jobs,
one per label:

| label | result |
|---|---|
| `macos-latest` | success |
| `macos-26` | success |
| `macos-15` | success |
| `macos-14` | **cancelled, 0 steps** |

GitHub retires runner images, and a workflow asking for a retired label is
cancelled silently rather than failing with "no such runner". The workflow
now uses `macos-latest`.

### Where it actually stops: the export needs Apple signing material

After the runner label was fixed, CI gets a long way: Godot installs, the
project imports, **all 354 validate checks pass on macOS**, and then the
export is refused with a configuration error whose message is empty.

These were ruled out by direct test, not by guessing:

| suspect | test | verdict |
|---|---|---|
| runner label | four labels, one job each | **real** - `macos-14` retired |
| private-repo macOS billing | made the repo public | not it |
| export templates | listed the runner's template dir | present, 203 MB |
| icons | supplied all 12 slots | not it |
| renderer | tried gl_compatibility and Metal | not it |
| Team ID / min iOS | blanked each in turn | both report **named** errors, so the message mechanism works |
| export method | App Store vs Development | not it |

The discriminating test: `--export-pack` for the same iOS preset
**succeeds** and writes an 8.4 MB pack, while `--export-release` is refused.
The pack path uses the preset and every project resource but skips the
platform binary and signing; the full export does not. So the preset and the
project are fine, and what is missing is **Apple signing material** - a
certificate and provisioning profile - which neither a Windows machine nor a
bare CI runner has.

To finish this in CI you need, from an Apple Developer account:

1. A signing certificate exported as `.p12`, and its password.
2. A provisioning profile for the bundle identifier.
3. Both added as repository secrets and imported into the runner's keychain
   before the export step.

A free Apple ID can produce a development certificate, but you have to
generate it from Xcode on a Mac first - which is the same wall as before,
just further along it.

**The web build has none of this problem** and runs on an iPhone today. See
docs/WEB.md.

### Unsigned means it will not install by tapping it

An unsigned IPA is a real app with no signature. iOS will not run it until
something signs it with a certificate tied to an Apple ID. Your options:

| Route | Needs | Lasts |
|---|---|---|
| **Sideloadly** or **AltStore** on a computer | a free Apple ID | 7 days, then re-sign |
| **Xcode** on a Mac | a free Apple ID | 7 days |
| Apple Developer Program | $99/year | 1 year |
| TestFlight / App Store | $99/year | - |

The seven-day limit is Apple's, for free accounts, and nothing in this
project changes it.

### Signing it in CI instead

Add repository secrets and the workflow will use them:

- `APPLE_TEAM_ID` - your ten-character Team ID, substituted for the
  placeholder in `export_presets.cfg`.
- `IOS_BUNDLE_ID` - your own reverse-DNS identifier.

Those two alone still produce an unsigned build; full CI signing also needs
the certificate and provisioning profile imported into the runner's keychain,
which is a larger piece of work and is not set up here.

## What you do on a Mac

1. Copy this project over, and install Godot 4.7.2 and the matching export
   templates.
2. Open `export_presets.cfg` and replace two placeholders:
   - `application/app_store_team_id="XXXXXXXXXX"` — your Apple Developer Team
     ID, exactly ten characters, from the membership page.
   - `application/bundle_identifier="com.example.pushtheboulder"` — your own
     reverse-DNS identifier.
3. Export the **iOS** preset. You get an Xcode project.
4. Open it, pick your signing team, build to a device.

A free Apple ID can sign a build onto your own phone for seven days. The App
Store needs the paid Developer Program.

## What the port actually changed

### Touch controls — the game was unplayable without them

`scripts/mobile/touch_controls.gd`. The whole game is one button held down,
which is lucky: the natural control is **hold anywhere on the hill**. No
thumbstick, no D-pad, nothing to teach.

It works by **feeding the input map** rather than calling into the game: a
touch presses the same `push` action the spacebar does. So there is one input
path, the desktop build is untouched, and the playtests — which drive the game
with `Input.action_press` — exercise exactly what a thumb does.

The shop, pause and "go again" are corner buttons that fire the same actions
their keys did, so no menu knows a touch happened.

### Multi-touch, which a boolean gets wrong

A second finger landing and lifting must not stop the push while the first is
still down — which is what a player does when they re-grip. Touches are
tracked in a set, not a flag, and there is a test for it.

### Saving, which was genuinely broken for iOS

`SaveManager` only wrote on `WM_CLOSE_REQUEST` and `EXIT_TREE`. **Neither ever
arrives on iOS.** An app that is swiped away or killed under memory pressure is
suspended and later terminated, with no close request and no teardown.

That meant a phone player lost up to thirty seconds of Grit on every app
switch, and — worse — lost the timestamp offline progress is measured from, so
the eight hours they were away paid nothing.

It now also saves on `APPLICATION_PAUSED` and `APPLICATION_FOCUS_OUT`.

### Safe areas

`autoload/platform.gd` turns `DisplayServer.get_display_safe_area()` into
viewport-space insets. Without it the Grit counter sits under the Dynamic
Island and "Go again" sits on the home indicator, where iOS takes the swipe.
Tested: every button must be enclosed by the safe rect.

### The UI was sized for a monitor

The theme's smallest font is 13 units. Stretched onto a 1170 px portrait
screen, one unit is about 0.73 device pixels — that font lands at roughly
**9 px**. Rather than rewrite every size, the Control layer is scaled once via
`content_scale_factor`, which fixes fonts, padding, borders and tap targets
together. Desktop gets a factor of 1.0 and is unaffected.

### The camera framed off the wrong axis

It zoomed to fit a fixed 13 m of *height*. On a portrait phone that left
barely two metres of hill either side of the rock; in landscape the climber
was a few pixels tall. It now frames off the **short** axis, so both
orientations show the same sense of scale and the long axis simply shows more.

### Portrait, and 60 fps

`window/handheld/orientation=1`. The game is one-handed, and the camera change
above means a side-on hill still reads well in portrait. VSync is on: phones
throttle when hot, and a steady 60 beats an unsteady 120 for something you
hold for twenty minutes.

### An app icon

There wasn't one — the project had no `config/icon` at all, which is one of
the things the iOS export refuses on. `tools/make_icons.gd` draws it in code,
like the rest of the game's art, and writes all twelve sizes iOS asks for plus
the project icon. Re-run it to change the icon.

## Seeing the touch layout without a Mac

```
PushTheBoulder.exe --touch-preview
```

Lays the desktop build out as a phone and drives the push area with the mouse.
It shows the **layout**, not the notch handling — a monitor has no notch, so
the safe-area insets are zero.

## What is not done

- **Nothing has run on a device.** Everything here is reasoned and tested
  headlessly.
- **No Game Center, no iCloud sync, no IAP, no haptics.** Haptics in
  particular would suit this game — a knock when the rock slips — and Godot
  exposes no API for it, so it needs a plugin.
- **Audio session behaviour is untested.** Whether the game correctly ducks
  for other audio, or resumes after a phone call, needs a device.
- **The placeholder Team ID and bundle identifier will fail to sign** until you
  replace them. That failure is loud, in Xcode, which is the right place for it.
