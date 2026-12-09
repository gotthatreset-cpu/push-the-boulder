# Audio credits

All **CC0 1.0 Universal**, from OpenGameArt.org, each verified against the
"License(s): CC0" field on its own submission page.

| File | Source | Uploader |
|---|---|---|
| `sfx/impact_hard.ogg`, `impact_soft.ogg`, `rumble.ogg` | [75 CC0 breaking / falling / hit sfx](https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx) | rubberduck |
| `sfx/step_rock.ogg`, `step_dirt.ogg`, `step_grass.ogg`, `step_mud.ogg` | [Different steps on wood, stone, leaves, gravel and mud](https://opengameart.org/content/different-steps-on-wood-stone-leaves-gravel-and-mud) | (x)perator |
| `sfx/wind_light.ogg` | [windy ambient noise](https://opengameart.org/content/windy-ambient-noise) | - |

## Caveat: chosen by name, not by ear

I cannot listen to audio. These were matched on filename and verified only as
*technically* valid - correct container, sample rate, and decodable by Godot.
Whether `impact_soft` actually sounds soft is unverified.

Every ID not listed above (`step_snow`, `step_ice`, `wind_heavy`, `thunder`,
the UI chimes, the breathing and grunts) is still **synthesised in code** by
`scripts/audio/sound_bank.gd`. Dropping a correctly-named `.ogg` or `.wav`
into `sfx/` overrides the synthesised one with no code change.
