# Pulse trailer

A 56-second brand film for the Pulse rebrand: a heartbeat in the dark,
two title cards, a montage of live markets, the app on white, light and
dark, the ways in (Apple, Google or email; an existing Polymarket account;
its key locked to the iPhone by the Secure Enclave and Face ID), then the
Live odds mark landing on the beat and the lockup.

A 53-second 9:16 cut for Reels, Shorts and TikTok is its own film, not a
crop: `trailer-vertical.html` with `cues-vertical.json`. Type rises line by
line from behind its own edge, market cards push up on the beat, the phone
carries through the scenes (into the light half, back for sign-in, down into
the mark), and text stays inside the platforms' safe area.

```bash
node render.js                      # docs/design/trailer/pulse-trailer.mp4, 1080p60 with sound
CUT=vertical node render.js         # docs/design/trailer/pulse-trailer-vertical.mp4, 1080×1920
STILLS=6.4,24.6,43.2 node render.js # stills into .build/ to check a frame
```

* `trailer.html`: every frame is `window.render(t)`, a pure function of
  time, rendered by Playwright, so the film is identical on every run.
* `score.py`: the soundtrack, synthesised with numpy (heartbeats, a pad,
  a 100 BPM pulse, a riser, the impact), so there is nothing to license.
* `cues.json`: the timings both share, so every hit lands on its cut.
* `shots/`: real Simulator screenshots of the app from the audit run.

The end card says the app is independent and not affiliated with
Polymarket; keep it on any cut.
