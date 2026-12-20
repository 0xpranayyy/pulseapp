"""The Pulse trailer score, synthesised from nothing so there is nothing to license.

    python3 score.py out.wav [cues.json]

Heartbeats open it, a pad and a 100 BPM pulse carry the montage and the app,
a riser cuts to silence, and the mark lands on a boom and a bright chord.
Every hit sits on a cue in cues.json, which the picture uses too.
"""
import json
import sys
import wave
from pathlib import Path

import numpy as np

SR = 48_000
CUES_PATH = Path(sys.argv[2]) if len(sys.argv) > 2 else Path(__file__).parent / "cues.json"
CUES = json.loads(CUES_PATH.read_text())
DUR = CUES["duration"]
N = int(SR * DUR)
L = np.zeros(N)
R = np.zeros(N)
rng = np.random.default_rng(11)


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def add(t0, sig_l, sig_r=None, gain=1.0):
    """Mixes a signal in at t0 seconds."""
    if sig_r is None:
        sig_r = sig_l
    i = int(t0 * SR)
    if i >= N:
        return
    n = min(len(sig_l), N - i)
    if i < 0:
        sig_l, sig_r, n, i = sig_l[-i:], sig_r[-i:], n + i, 0
    L[i:i + n] += sig_l[:n] * gain
    R[i:i + n] += sig_r[:n] * gain


def tt(seconds):
    return np.arange(int(seconds * SR)) / SR


def smooth(x, k):
    """A cheap low-pass: moving average over k samples."""
    k = max(1, int(k))
    c = np.cumsum(np.concatenate([[0.0], x, np.zeros(k - 1)]))
    return ((c[k:] - c[:-k]) / k)[: len(x)]


def sweep(f0, f1, seconds, curve=6.0):
    t = tt(seconds)
    f = f1 + (f0 - f1) * np.exp(-curve * t)
    return np.sin(2 * np.pi * np.cumsum(f) / SR), t


# ---------- percussion ----------
def heartbeat(t0, gain=1.0):
    for dt, g in ((0.0, 1.0), (0.21, 0.7)):
        s, t = sweep(78, 36, 0.55, 14)
        body = s * np.exp(-t * 9)
        click = smooth(rng.standard_normal(len(t)), 6) * np.exp(-t * 80) * 0.25
        add(t0 + dt, (body + click) * g, gain=0.9 * gain)


def boom(t0, gain=1.0, length=2.4):
    s, t = sweep(62, 28, length, 3)
    body = s * np.exp(-t * 1.6)
    n = smooth(rng.standard_normal(len(t)), 30) * np.exp(-t * 6) * 0.6
    add(t0, body + n, gain=gain)


def kick(t0, gain=0.5):
    s, t = sweep(110, 44, 0.35, 22)
    add(t0, s * np.exp(-t * 13), gain=gain)


def hat(t0, gain=0.06):
    t = tt(0.09)
    n = rng.standard_normal(len(t))
    hp = n - smooth(np.concatenate([n, np.zeros(3)]), 4)[: len(t)]
    e = np.exp(-t * 55)
    add(t0, hp * e, np.roll(hp, 7) * e, gain=gain)


def tick(t0, gain=0.12):
    t = tt(0.12)
    add(t0, np.sin(2 * np.pi * 2400 * t) * np.exp(-t * 70), gain=gain)


def whoosh(t_end, length=0.9, gain=0.22):
    t = tt(length)
    n = rng.standard_normal(len(t))
    env = (t / length) ** 3
    bright = n - smooth(np.concatenate([n, np.zeros(40)]), 40)[: len(t)]
    sig = (smooth(np.concatenate([n, np.zeros(12)]), 12)[: len(t)] * 0.6 + bright * 0.4) * env
    add(t_end - length, sig, np.roll(sig, 30), gain=gain)


def chime(t0, notes=(81, 88), gain=0.1, decay=2.2):
    t = tt(3.0)
    sig = sum(np.sin(2 * np.pi * hz(m) * t) * (0.6 ** k) for k, m in enumerate(notes))
    sig *= np.exp(-t * decay) * (1 - np.exp(-t * 400))
    add(t0, sig, np.roll(sig, 90), gain=gain)


# ---------- tonal ----------
def voice(midi, seconds, attack=1.2, release=1.6, bright=1.0):
    t = tt(seconds)
    out_l = np.zeros(len(t))
    out_r = np.zeros(len(t))
    for det, pan in ((-0.07, 0.2), (0.0, 0.5), (0.07, 0.8)):
        f = hz(midi + det)
        vib = 1 + 0.002 * np.sin(2 * np.pi * 4.7 * t + det * 50)
        phase = 2 * np.pi * np.cumsum(f * vib) / SR
        tone = sum(np.sin(k * phase) / k ** (1.6 / bright) for k in range(1, 7))
        out_l += tone * (1 - pan)
        out_r += tone * pan
    env = np.minimum(1, t / attack) * np.minimum(1, (seconds - t) / release).clip(0)
    trem = 1 + 0.08 * np.sin(2 * np.pi * 0.23 * t)
    return out_l * env * trem, out_r * env * trem


def pad(midis, t0, t1, gain=0.05, **kw):
    for m in midis:
        l, r = voice(m, t1 - t0, **kw)
        add(t0, l, r, gain=gain)


def bass(midi, t0, seconds, gain=0.16):
    t = tt(seconds)
    f = hz(midi)
    sig = np.sin(2 * np.pi * f * t) + 0.35 * np.sin(4 * np.pi * f * t)
    env = (1 - np.exp(-t * 300)) * np.exp(-t * 2.4)
    add(t0, sig * env, gain=gain)


def riser(t0, t1, gain=0.3):
    length = t1 - t0
    t = tt(length)
    n = rng.standard_normal(len(t))
    lo = smooth(np.concatenate([n, np.zeros(60)]), 60)[: len(t)]
    hi = n - smooth(np.concatenate([n, np.zeros(8)]), 8)[: len(t)]
    mix = t / length
    env = (np.exp(3.2 * mix) - 1) / (np.exp(3.2) - 1)
    f = 160 * (2 ** (mix * 3.3))
    tone = np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.35
    sig = (lo * (1 - mix) + hi * mix * 0.7 + tone) * env
    add(t0, sig, np.roll(sig, 120), gain=gain)


# ---------- the cue sheet ----------
# 1. heartbeats in the dark
for b in CUES["beats"]:
    heartbeat(b, 1.0)
pad([33, 45], 0.2, CUES["titleBoom"] - 0.1, gain=0.035, attack=2.5, release=1.0, bright=0.6)  # low A drone

# 2. titles
boom(CUES["titleBoom"], 0.75)
pad([45, 52, 55, 59, 60], CUES["titleBoom"] - 0.2, CUES["montage"][0] + 0.2, gain=0.032, attack=1.8, release=1.4, bright=0.8)  # Am9
whoosh(CUES["title2"] - 0.05, 0.7, 0.12)
heartbeat(CUES["pulseWord"] - 0.02, 0.85)
chime(CUES["pulseWord"], (76, 83, 88), 0.09)

# 3–4. the pulse: Am · F · C · G at 100 BPM
beat = 60 / CUES["bpm"]
g0, g1 = CUES["groove"]
chords = [(45, (57, 60, 64)), (41, (57, 60, 65)), (48, (55, 60, 64)), (43, (55, 59, 62))]
t = g0
bar = 0
while t < g1 - 0.01:
    root, triad = chords[bar % 4]
    end = min(t + 4 * beat, g1)
    pad(triad, t, end + 0.8, gain=0.03, attack=0.25, release=0.9)
    for k in range(4):
        bt = t + k * beat
        if bt >= g1:
            break
        kick(bt, 0.42 if k % 2 == 0 else 0.3)
        hat(bt + beat / 2, 0.05)
        bass(root, bt, beat * 0.95, 0.15)
    t += 4 * beat
    bar += 1
# a tick on each market card
c0, c1 = CUES["montage"]
x = c0
while x < c1:
    tick(x, 0.1)
    x += 2 * beat
# the cut to white
whoosh(CUES["app"], 1.2, 0.26)
boom(CUES["app"], 0.55, 1.6)
for s in CUES["screens"][1:-1]:
    whoosh(s + 0.05, 0.35, 0.08)

# 5. light and dark
d0, _ = CUES["duo"]
boom(d0, 0.5, 1.4)
pad([41, 53, 57, 60, 64], d0, CUES["ways"][0] + 0.6, gain=0.034, attack=0.6, release=1.2)  # Fmaj7
kick(d0 + 0.6, 0.35)

# 6. ways in: sign in · your Polymarket account · locked to this iPhone
w0, w1, w2, w3 = CUES["ways"]
chime(w0 + 0.2, (79, 86), 0.08)
pad([43, 55, 60, 62], w0, w1 + 0.5, gain=0.032, attack=0.8, release=0.9)  # Gsus
pad([45, 55, 60, 64], w1, w2 + 0.5, gain=0.031, attack=0.7, release=0.9)  # Am7
pad([41, 57, 60, 64, 67], w2, w3 + 0.6, gain=0.031, attack=0.6, release=1.0)  # Fmaj9
pad([43, 55, 60, 62], w3, CUES["riser"][1] - 0.15, gain=0.032, attack=0.8, release=0.25)  # Gsus
x = w0 + 0.6
while x < w3 - 0.2:  # a soft pulse keeps the scene moving
    kick(x, 0.2)
    hat(x + beat / 2, 0.03)
    x += 2 * beat
chime(CUES["cardIn"], (84, 91), 0.055)
whoosh(CUES["cardLand"], 0.8, 0.15)
kick(CUES["cardLand"], 0.3)
lk = CUES["lock"]
tick(lk, 0.16)          # the lock clicks
kick(lk, 0.38)
boom(lk, 0.3, 1.2)
chime(lk + 0.03, (79, 86, 91), 0.07, 1.4)

# 7. riser, a breath of silence, impact
r0, r1 = CUES["riser"]
riser(r0, r1 - 0.15, 0.32)
for k in range(8):  # heartbeat accelerating into the hit
    heartbeat(r0 + 0.4 + 3.3 * (1 - 0.82 ** k) / (1 - 0.82 ** 8), 0.5 + 0.06 * k)
imp = CUES["impact"]
silence = slice(int((imp - 0.14) * SR), int(imp * SR))
L[silence] *= np.linspace(1, 0, silence.stop - silence.start)
R[silence] *= np.linspace(1, 0, silence.stop - silence.start)
boom(imp, 1.1, 3.5)
kick(imp, 0.6)
pad([36, 48, 55, 60, 64, 67, 74], imp, DUR, gain=0.036, attack=0.05, release=4.5, bright=1.3)  # C add9
chime(imp + 0.02, (84, 88, 91, 96), 0.08, 0.9)
chime(imp + 1.9, (88, 95), 0.045, 1.2)

# ---------- room, master ----------
ir_t = tt(2.8)
irl = rng.standard_normal(len(ir_t)) * np.exp(-ir_t * 2.4)
irr = rng.standard_normal(len(ir_t)) * np.exp(-ir_t * 2.4)
irl[: int(0.012 * SR)] = 0
irr[: int(0.017 * SR)] = 0


def convolve(x, ir):
    n = len(x) + len(ir)
    size = 1 << (n - 1).bit_length()
    return np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(ir, size), size)[: len(x)]


wl, wr = convolve(L, irl), convolve(R, irr)
wl /= np.max(np.abs(wl)) + 1e-9
wr /= np.max(np.abs(wr)) + 1e-9
peak = max(np.max(np.abs(L)), np.max(np.abs(R))) + 1e-9
out_l = L / peak + 0.22 * wl
out_r = R / peak + 0.22 * wr
fade = np.ones(N)
e0, e1 = CUES["end"]
fade[int(e0 * SR):] = np.linspace(1, 0, N - int(e0 * SR))
out = np.stack([np.tanh(out_l * 1.4), np.tanh(out_r * 1.4)], axis=1) * fade[:, None]
# the breath before the impact is silent after the room too
gap = slice(int((imp - 0.16) * SR), int((imp - 0.01) * SR))
out[gap] *= np.linspace(1, 0, gap.stop - gap.start)[:, None] ** 3
out *= 0.89 / np.max(np.abs(out))

with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes((out * 32767).astype("<i2").tobytes())
print("score", sys.argv[1], f"{DUR}s")
