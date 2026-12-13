# Audio credits

Everything here is **CC0 1.0 Universal** (public domain): free to use and to
change, no credit required. These are the people to thank anyway. All of it was
fetched from GitHub; the OpenGameArt files came by way of the
[zuujis-cc0](https://github.com/zuujis-cc0) mirrors, and every mirror used
carries a CC0 licence file.

Nothing is used as it came: each file was trimmed, filtered, level-matched and
re-encoded, and many are two or three recordings laid together.

## Music

| File | Track | By |
|---|---|---|
| `music_calm` (Meadow, menu) | [Sunset Walk](https://opengameart.org/content/sunset-walk-ambient-quiet-sweet-loop) | KiluaBoy |
| `music_hushed` (Forest) | [Ambient Relaxing Loop](https://opengameart.org/content/ambient-relaxing-loop) | isaiah658 |
| `music_exposed` (Rocky Cliffs) | [Fairies Talking](https://opengameart.org/content/sci-fi-adventure-eastern-quiet-piano-loop) | KiluaBoy |
| `music_thin` (Snowline) | [Snowfall](https://opengameart.org/content/snowfall) | Kistol |
| `music_vast` (Glacier) | [Snow Theme, slowed](https://opengameart.org/content/snow-theme) | CleytonKauffman |
| `music_violent` (Storm Peaks) | [Eye of the Storm](https://opengameart.org/content/eye-of-the-storm) | Joth |
| `music_serene` (Above the Clouds) | [Underwater Ambient Pad](https://opengameart.org/content/underwater-ambient-pad) | isaiah658 |
| `music_weightless` (Space Ascent) | [Outer Space Loop](https://opengameart.org/content/outer-space-loop) | wipics |

## Piano cues

`chime_*`, `climb_lost`, `climb_empty`, `legend`, `second_wind`, `camp_open`:
written for this game and played on
[Meta Piano](https://github.com/facebookincubator/Meta-open-sound/tree/main/systems/instruments/meta-piano)
samples, CC0.

**Not used, on purpose:** the sound effects in the same repository (the Oculus
Audio Pack). They are CC BY 4.0, which needs a credit shown with the game.

## Effects

| File | Made from | By |
|---|---|---|
| `step_grass`, `step_snow`; part of `step_rock`, `step_ice`, `step_dirt`, `impact_*`, `rock_hit`, `rumble` | [Impact Sounds](https://kenney.nl/assets/impact-sounds) | Kenney |
| `ui_click`, `ui_hover`, `purchase` | [Interface Sounds](https://kenney.nl/assets/interface-sounds) | Kenney |
| `step_mud`; part of `step_dirt`, `step_rock`, `slip` | [Different steps](https://opengameart.org/content/different-steps-on-wood-stone-leaves-gravel-and-mud) | TinyWorlds |
| `rock_release`; part of `impact_hard`, `rock_hit`, `rumble` | [75 CC0 breaking / falling / hit sfx](https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx) | rubberduck |
| part of `slip`, `impact_soft`, `rock_release` | [80 CC0 RPG SFX](https://opengameart.org/content/80-cc0-rpg-sfx) | rubberduck |
| `thunder` | [100 CC0 SFX #2](https://opengameart.org/content/100-cc0-sfx-2) | rubberduck |
| `grunt_*` | [15 vocal male strain/hurt/pain/jump sounds](https://opengameart.org/content/15-vocal-male-strainhurtpainjump-sounds) | qubodup |
| `breath_*`, `flag` | [Sound Effects Pack](https://opengameart.org/content/sound-effects-pack) | OwlishMedia |
| `wind_light`, `wind_gust`, part of `wind_heavy` | [windy ambient noise](https://opengameart.org/content/windy-ambient-noise) | - |
| part of `wind_heavy` | [wind1](https://opengameart.org/content/wind1) | Luke.RUSTLTD |
| `birds` | [Ambient Bird Sounds](https://opengameart.org/content/ambient-bird-sounds) | isaiah658 |
| `rain` | [Rain (loopable)](https://opengameart.org/content/rain-loopable) | Ylmir |
| `sheep` | [Sheep Baa](https://opengameart.org/content/sheep-baa) | AntumDeluge |
| `sheep_2` | [Baby Animals](https://opengameart.org/content/baby-animals-sounds-pack) | Technopeasant |

A number on the end (`step_snow_3`) is another take of the same sound;
`AudioManager.play()` picks between them.

The hero powers have no files. `sound_bank.gd` makes those sounds in code,
so there is nobody to credit for them.

## Caveat: measured, not heard

These were chosen and mixed without being listened to. Music was picked by its
author's own description and tags, effects by name, and then every result was
measured: length, loudness, peak, how bright it is (nothing has more than a few
percent of its energy above 6 kHz), how many separate hits it has, and how well
the two ends of a loop meet. That is enough to know nothing is silent, clipped,
shrill or badly matched. It is not enough to know that it sounds *right*.
