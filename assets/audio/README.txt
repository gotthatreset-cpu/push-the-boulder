Every sound in the game. CREDITS.md says where each one came from.

  sfx/<id>.ogg        or .wav
  sfx/<id>_2.ogg ...  more takes of the same sound, picked between at random
  music/music_<mood>.ogg

The ids are the ones in scripts/audio/sound_bank.gd (known_ids()) and in
AudioManager.RECORDED_ONLY, and the moods are the ones in data/zones.json:
calm, hushed, exposed, thin, vast, violent, serene, weightless.

Replace a file with another of the same name and that is what plays. Take one
in known_ids() away and the version synthesised in code is used instead.

Set Loop on in the Import tab for wind_light, wind_heavy, rumble, birds, rain,
flag and every music_*. Leave it off for everything else: a looping one-shot
never gives its player back.
