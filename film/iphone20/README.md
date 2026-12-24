# iPhone 20 concept film

Source for a 30-second fan-made concept spot rendered with Blender (Cycles, via the `bpy`
module). Unrelated to the Perch app. Based on unconfirmed leaks; not affiliated with Apple.

- `kit.py` phone model, materials, hand rig, camera helpers
- `shots.py` the nine shots; `sim.py` couch-toss physics; `grasp.py` solves the hand's grip
- `ui.html`, `ui_frames.py`, `ui_render.js` on-screen interface, one image per frame
- `render.py` resumable frame renderer; `score.py` music and foley
- `title.js`, `assemble.sh` end title and final encode

Setup: `python3 -m venv v && v/bin/pip install bpy==5.3.1 scipy`. Set `FILM_ASSETS` to a folder with
`left.glb`/`right.glb` (npm `@webxr-input-profiles/assets`, MIT), the HDRIs from
`@pmndrs/assets` (CC0) decoded to `.exr`, `apple.svg` (`simple-icons`) and
`inter-latin-wght-normal.woff2` (`@fontsource-variable/inter`).
