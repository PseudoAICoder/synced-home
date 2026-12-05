# Explainer video

- `how-it-works.mp4`: the video (1920x1080, 30 fps, H.264, no sound, 55 s).
- `how-it-works.html`: its source. Open it in a browser to play or scrub it. It
  makes no network requests. `window.seek(seconds)` draws any moment exactly
  (everything is computed from the time value), `window.DURATION` is the length.
  Add `?t=12` to the URL to open at a given second.
- `poster.png`: one frame from the middle, for previews.
- `render.mjs`: turns the html into the mp4 with headless Chrome and ffmpeg.

## Re-render

Needs Node, pnpm, Google Chrome and ffmpeg. Work in a scratch folder, not here:

```sh
mkdir -p /tmp/hd-render && cd /tmp/hd-render
printf '{"private":true}\n' > package.json && pnpm add puppeteer-core
node ~/.agents/skills/synced-home/demo/render.mjs            # writes demo/how-it-works.mp4
node ~/.agents/skills/synced-home/demo/render.mjs --contact 24   # contact sheet in ./contact
node ~/.agents/skills/synced-home/demo/render.mjs --stills 9,27.5 # single frames in ./stills
```

Options: `--out FILE`, `--fps 30`, `--jobs 4` (pages captured in parallel),
`--crf 24` (higher is smaller), `--keep` (keep the PNG frames), `--chrome PATH`,
`--ffmpeg PATH`. The script starts its own headless Chrome with a throwaway
profile in the scratch folder and closes it (and deletes the profile) when it
finishes or fails. Frames are written to `./frames` and deleted after encoding.

To make a new poster: `--stills 27.6` and copy the PNG over `poster.png`.
