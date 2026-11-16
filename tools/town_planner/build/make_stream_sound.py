"""Make the soundscape's brook: a soft, seamless 30 s mono loop of a small stream, synthesised (no
recording of one is in the project).

usage: python tools/town_planner/build/make_stream_sound.py <project> [seed]

Writes world/audio/soundscape/stream.ogg (Vorbis, 44.1 kHz mono, about -28 dBFS RMS like the other loops),
which world/audio/soundscape.gd plays at the rivers near the listener. Godot imports it on the next editor
start or `godot --headless --path <project> --import`; soundscape.gd turns looping on in code.

The sound, quietest last:
- the body: noise band-passed 250-1100 Hz, swelling and settling slowly (several minutes of no two
  seconds alike would need a recording; slow random swells keep 30 s from sounding like a loop);
- the trickle: noise band-passed 1.2-3.5 kHz, gated in short random puffs (water over stones);
- bubbles: sparse soft chirps, a sine gliding up an octave or so in 15-50 ms (what makes a brook a brook);
- a faint low murmur under it all (90-260 Hz).
No broadband hiss: every layer is band-limited and the top above 5 kHz is rolled off. The last two
seconds are crossfaded (equal power) into the first two so the loop has no seam.
"""
import os, sys
import numpy as np
import soundfile as sf
from scipy import signal

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
SEED = int(sys.argv[2]) if len(sys.argv) > 2 else 7
SR = 44100
LOOP = 30.0
FADE = 2.0
N = int(SR * LOOP)
M = N + int(SR * FADE)
rng = np.random.default_rng(SEED)
t = np.arange(M) / SR


def band(lo: float, hi: float) -> np.ndarray:
    sos = signal.butter(4, [lo, hi], btype="bandpass", fs=SR, output="sos")
    return signal.sosfiltfilt(sos, rng.standard_normal(M))


def drift(rate: float, depth: float) -> np.ndarray:
    """A slow random envelope around 1: smoothed noise with features about 1/rate seconds long."""
    k = max(2, int(M / SR * rate * 4))
    knots = rng.standard_normal(k)
    env = np.interp(np.linspace(0, k - 1, M), np.arange(k), knots)
    env = signal.sosfiltfilt(signal.butter(2, rate, fs=SR, output="sos"), env)
    env /= np.abs(env).max() + 1e-9
    return np.clip(1.0 + depth * env, 0.05, None)


def unit(x: np.ndarray) -> np.ndarray:
    return x / (np.sqrt((x ** 2).mean()) + 1e-12)


body = unit(band(250, 1100)) * drift(0.25, 0.35) * drift(1.2, 0.25)
# the trickle: short puffs, a few per second
gate = np.clip(drift(5.0, 1.0) - 0.7, 0.0, None) ** 1.5
trickle = unit(band(1200, 3500)) * unit(gate) * drift(0.3, 0.4)
murmur = unit(band(90, 260)) * drift(0.2, 0.3)

bubbles = np.zeros(M)
count = int(LOOP * 9)
for _ in range(count):
    start = rng.uniform(0, M / SR - 0.1)
    dur = rng.uniform(0.015, 0.05)
    f0 = rng.uniform(350, 1100) * (1.0 if rng.random() > 0.2 else 1.8)
    rise = rng.uniform(0.5, 1.4)                       # octaves over the chirp
    n = int(dur * SR * 1.5)
    tt = np.arange(n) / SR
    freq = f0 * 2.0 ** (rise * np.clip(tt / dur, 0, 1))
    phase = 2 * np.pi * np.cumsum(freq) / SR
    env = (1 - np.exp(-tt / 0.002)) * np.exp(-tt / (dur * 0.45))
    i = int(start * SR)
    bubbles[i:i + n] += np.sin(phase) * env * rng.uniform(0.2, 1.0) ** 2
# bubbles come in little runs, not evenly: follow a slow envelope
bubbles *= drift(0.6, 0.8)
bubbles = unit(bubbles)

mix = 1.0 * body + 0.32 * trickle + 0.45 * murmur + 0.38 * bubbles
mix = signal.sosfiltfilt(signal.butter(2, 5000, btype="lowpass", fs=SR, output="sos"), mix)
mix = signal.sosfiltfilt(signal.butter(2, 70, btype="highpass", fs=SR, output="sos"), mix)

# seamless: the tail beyond LOOP fades into the head (equal power for uncorrelated noise)
F = M - N
w = np.linspace(0.0, 1.0, F)
out = mix[:N].copy()
out[:F] = mix[:F] * np.sqrt(w) + mix[N:] * np.sqrt(1.0 - w)

rms_db = -28.0
out *= 10 ** (rms_db / 20) / np.sqrt((out ** 2).mean())
peak = np.abs(out).max()
if peak > 0.5: out *= 0.5 / peak
path = os.path.join(ROOT, "world/audio/soundscape/stream.ogg")
# in blocks: libsndfile's Vorbis encoder overflows its stack on one long write
with sf.SoundFile(path, "w", SR, 1, format="OGG", subtype="VORBIS") as f:
    for i in range(0, N, 4096): f.write(out[i:i + 4096].astype(np.float32))
print(f"stream: {LOOP:.0f} s, RMS {20 * np.log10(np.sqrt((out ** 2).mean())):.1f} dBFS, peak {20 * np.log10(np.abs(out).max()):.1f} dBFS -> {path}")
