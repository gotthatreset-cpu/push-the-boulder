# Sprite credits

Everything in this folder is rendered in Blender by the scripts in
`tools/blender/`. The models are our own except for the animals.

## Wildlife: `wildlife.png`, `wildlife_birds.png`

Models and animations by **Quaternius** (https://quaternius.com), all
**CC0 1.0 Universal** (public domain, no credit required). Rendered and, for
the birds, re-coloured by `tools/blender/make_wildlife.py`.

| Model | Pack | Fetched from |
|---|---|---|
| Deer, Stag, Fox, Wolf, Alpaca | [Ultimate Animated Animals](https://quaternius.com/packs/ultimateanimatedanimals.html) | [trebeljahr/quaternius-showcase](https://github.com/trebeljahr/quaternius-showcase), `public/glb/animals_pack/` (its `LICENSES.md` lists the pack as CC0-1.0) |
| Eagle (also the ravens, smaller and darker) | [Animated Animales Low Poly](https://opengameart.org/content/animated-animales-low-poly) | [zuujis-cc0/opengameart-quaternius-3d-art](https://github.com/zuujis-cc0/opengameart-quaternius-3d-art), `animated-animales-low-poly/` (CC0) |

The models themselves are not in this repository. To render again, put the five
`.glb` files and `eagle.fbx` in one folder:

```
blender --background --disable-autoexec --python tools/blender/make_wildlife.py -- land <models> <framedir>
python tools/blender/pack_sheet.py <framedir> assets/sprites/wildlife.png 8
blender --background --disable-autoexec --python tools/blender/make_wildlife.py -- birds <models> <framedir2>
python tools/blender/pack_sheet.py <framedir2> assets/sprites/wildlife_birds.png 8
```
