# Synthesises Pulse's receipt-printer sound, timed to TradeReceiptScreen's
# feed: 12 short pushes (55 ms + 22 ms pause), 4 slower ones (90 ms + 22 ms),
# then a tear. Everything is generated here; no recorded samples.
import numpy as np, wave, sys
sr = 44100
rng = np.random.default_rng(7)

def lowpass(x, cutoff):
    a = np.exp(-2*np.pi*cutoff/sr); y = np.empty_like(x); s = 0.0
    for i, v in enumerate(x): s = (1-a)*v + a*s; y[i] = s
    return y

def highpass(x, cutoff): return x - lowpass(x, cutoff)

def burst(dur, pitch):
    n = int(dur*sr); t = np.arange(n)/sr
    # Stepper motor: a buzzy whine with its step rate as a grainy undertone.
    whine = np.sign(np.sin(2*np.pi*pitch*t)) * 0.30 + np.sin(2*np.pi*pitch*2*t) * 0.12
    steps = (np.sin(2*np.pi*(pitch/4)*t) > 0.6).astype(float) * 0.25
    # Paper rasping across the print head.
    rasp = highpass(rng.normal(0, 1, n), 2500) * 0.35
    x = lowpass(whine + steps, 5200) + rasp
    env = np.minimum(1, t/0.004) * np.minimum(1, (dur - t)/0.010)
    return x * np.clip(env, 0, 1)

def click(gain=0.6):
    n = int(0.012*sr); t = np.arange(n)/sr
    return highpass(rng.normal(0, 1, n), 1800) * np.exp(-t/0.0022) * gain

out = np.zeros(int(1.95*sr))
pos = 0.0
plan = [(0.055, 0.022)]*12 + [(0.09, 0.022)]*4
for i, (push, rest) in enumerate(plan):
    k = int(pos*sr)
    b = burst(push, 1180 - i*9)          # pitch sags slightly as the roll lightens
    out[k:k+len(b)] += b * (0.85 if i < 12 else 0.7)
    c = click(0.5); out[k:k+len(c)] += c # the step engaging
    pos += push + rest

# The tear: a quick zip of paper fibres, then a soft thump as it settles.
k = int((pos + 0.03)*sr); n = int(0.22*sr); t = np.arange(n)/sr
crackle = highpass(rng.normal(0, 1, n), 3000) * (rng.random(n) > 0.55)
zip_ = crackle * np.exp(-t/0.07) * np.minimum(1, t/0.008) * 0.9
out[k:k+n] += zip_
k2 = k + int(0.12*sr); n2 = int(0.09*sr); t2 = np.arange(n2)/sr
out[k2:k2+n2] += lowpass(rng.normal(0, 1, n2), 400) * np.exp(-t2/0.02) * 1.4

out = out / np.max(np.abs(out)) * 0.6   # leave headroom; it should sit under the UI, not over it
fade = int(0.02*sr); out[-fade:] *= np.linspace(1, 0, fade)
pcm = (out*32767).astype(np.int16)
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr); w.writeframes(pcm.tobytes())
print("feed ends at", round(pos, 3), "s; total", round(len(out)/sr, 2), "s")
