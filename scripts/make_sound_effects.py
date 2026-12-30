"""Synthesises Piko's bundled sound-effects library. Every sound is generated from scratch (noise,
oscillators, envelopes), so there is nothing to license. Writes mono 44.1 kHz 16-bit WAVs and a catalog.json."""
import json
import sys
import wave
from pathlib import Path

import numpy as np
from scipy import signal

SR = 44100
rng = np.random.default_rng(20261230)
OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)


def t_(d):
    return np.arange(int(d * SR)) / SR


def noise(d):
    return rng.standard_normal(int(d * SR))


def lp(x, f, order=4):
    return signal.sosfilt(signal.butter(order, min(f, SR / 2 - 100), "low", fs=SR, output="sos"), x)


def hp(x, f, order=4):
    return signal.sosfilt(signal.butter(order, f, "high", fs=SR, output="sos"), x)


def bp(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, min(hi, SR / 2 - 100)], "band", fs=SR, output="sos"), x)


def sweep_noise(d, f0, f1, q=3.0, block=256):
    """Band-limited noise whose centre frequency glides from f0 to f1 (log scale)."""
    x = noise(d)
    n = len(x)
    out = np.zeros(n)
    zi = None
    for i in range(0, n, block):
        f = f0 * (f1 / f0) ** (i / max(1, n - 1))
        bw = f / q
        sos = signal.butter(2, [max(30, f - bw / 2), min(SR / 2 - 100, f + bw / 2)], "band", fs=SR, output="sos")
        if zi is None or zi.shape[0] != sos.shape[0]:
            zi = np.zeros((sos.shape[0], 2))
        seg, zi = signal.sosfilt(sos, x[i:i + block], zi=zi)
        out[i:i + block] = seg
    return out


def phase(freq):
    return np.cumsum(2 * np.pi * freq / SR)


def sine(freq):
    return np.sin(phase(freq))


def saw(freq):
    return signal.sawtooth(phase(freq))


def square(freq):
    return signal.square(phase(freq))


def decay(d, rate):
    return np.exp(-t_(d) * rate)


def ramp(d, a, b):
    return np.linspace(a, b, int(d * SR))


def swell(d, power=2.0):
    return np.linspace(0, 1, int(d * SR)) ** power


def hann_bump(d):
    return np.hanning(int(d * SR))


def cat(*parts):
    return np.concatenate(parts)


def pad(x, d):
    n = int(d * SR)
    return np.pad(x, (0, max(0, n - len(x))))[:n]


def at(base, x, when):
    """Mix x into base starting at `when` seconds (base grows if needed)."""
    i = int(when * SR)
    if i + len(x) > len(base):
        base = np.pad(base, (0, i + len(x) - len(base)))
    base[i:i + len(x)] += x
    return base


def bell(freq, d, rate=3.0, partials=((1, 1), (2.76, .5), (5.4, .25), (8.9, .12))):
    t = t_(d)
    return sum(a * np.sin(2 * np.pi * freq * m * t) * np.exp(-t * rate * (1 + .3 * i)) for i, (m, a) in enumerate(partials))


def note(freq, d, rate=6.0, wave="sine"):
    f = np.full(int(d * SR), freq)
    w = {"sine": sine, "saw": saw, "square": square}[wave](f)
    return w * decay(d, rate)


def reverb(x, tail=0.8, mix=0.3):
    ir = noise(tail) * np.exp(-t_(tail) * (5.5 / tail))
    ir = lp(ir, 5000)
    wet = signal.fftconvolve(x, ir)[: len(x) + int(tail * SR)]
    dry = np.pad(x, (0, len(wet) - len(x)))
    return dry * (1 - mix) + wet / (np.max(np.abs(wet)) + 1e-9) * np.max(np.abs(x)) * mix * 1.5


SOUNDS = []


def sound(id_, label, category):
    def wrap(fn):
        SOUNDS.append((id_, label, category, fn))
        return fn
    return wrap


# ---- Whooshes and transitions -------------------------------------------------
@sound("whoosh", "Whoosh", "Whoosh")
def _():
    d = 0.9
    x = sweep_noise(d, 250, 3500, q=1.6)
    return x * np.sin(np.pi * np.linspace(0, 1, len(x))) ** 1.5


@sound("swoosh", "Swoosh", "Whoosh")
def _():
    d = 0.45
    x = sweep_noise(d, 600, 6000, q=2.0)
    return x * np.sin(np.pi * np.linspace(0, 1, len(x))) ** 1.2


@sound("swipe", "Swipe", "Whoosh")
def _():
    d = 0.3
    x = sweep_noise(d, 3500, 500, q=2.0)
    return x * np.sin(np.pi * np.linspace(0, 1, len(x))) ** 0.8


@sound("riser", "Riser", "Whoosh")
def _():
    d = 2.2
    x = sweep_noise(d, 200, 7000, q=1.4) * swell(d, 2.2)
    tone = sine(np.geomspace(150, 1800, int(d * SR))) * swell(d, 2.5) * .25
    return x + tone


@sound("downer", "Downer", "Whoosh")
def _():
    d = 1.8
    x = sweep_noise(d, 6000, 150, q=1.4) * decay(d, 1.4)
    tone = sine(np.geomspace(1500, 90, int(d * SR))) * decay(d, 1.6) * .3
    return x + tone


@sound("reverse_crash", "Reverse crash", "Whoosh")
def _():
    d = 1.6
    return hp(noise(d), 1500) * swell(d, 2.0)


@sound("glitch", "Glitch", "Whoosh")
def _():
    d = 0.6
    out = np.zeros(int(d * SR))
    pos = 0.0
    while pos < d - 0.03:
        seg = rng.uniform(.012, .05)
        f = rng.choice([220, 440, 880, 1760, 3300])
        s = square(np.full(int(seg * SR), f * rng.uniform(.9, 1.1))) * .5
        s += hp(noise(seg), 3000) * .4
        out = at(out, s * np.hanning(len(s)), pos)
        pos += seg * rng.uniform(.8, 1.6)
    return out[: int(d * SR)]


@sound("zap", "Zap", "Whoosh")
def _():
    d = 0.4
    f = np.geomspace(2600, 90, int(d * SR))
    return (saw(f) * .6 + square(f * 1.01) * .3) * decay(d, 6)


# ---- Impacts -----------------------------------------------------------------
def thud(d, f0, f1, rate):
    f = np.geomspace(f0, f1, int(d * SR))
    return sine(f) * decay(d, rate)


@sound("boom", "Boom", "Impact")
def _():
    d = 2.2
    x = thud(d, 90, 30, 2.2) + lp(noise(d), 300) * decay(d, 3.0) * .6
    return reverb(x, .9, .25)


@sound("hit", "Hit", "Impact")
def _():
    d = 0.55
    return thud(d, 160, 45, 9) + lp(noise(d), 1200) * decay(d, 30) * .5


@sound("punch", "Punch", "Impact")
def _():
    d = 0.3
    return thud(d, 220, 60, 18) + lp(noise(d), 2500) * decay(d, 60) * .6


@sound("slam", "Slam", "Impact")
def _():
    d = 1.0
    return thud(d, 130, 40, 5) + lp(noise(d), 4000) * decay(d, 14) * .9


@sound("bass_drop", "Bass drop", "Impact")
def _():
    d = 2.0
    f = np.geomspace(140, 32, int(d * SR))
    return np.tanh(sine(f) * 2.2) * decay(d, 1.2)


@sound("cinematic_hit", "Cinematic hit", "Impact")
def _():
    d = 2.6
    x = thud(d, 80, 28, 1.8) + lp(noise(d), 800) * decay(d, 2.4) * .5
    x += bell(110, d, 1.4, ((1, 1), (2.3, .5), (3.7, .4), (6.1, .2))) * .35
    return reverb(x, 1.4, .35)


@sound("cymbal", "Cymbal crash", "Impact")
def _():
    d = 2.4
    x = hp(noise(d), 4500) * decay(d, 2.2)
    x += bp(noise(d), 7000, 11000) * decay(d, 3.0) * .5
    return x


@sound("explosion", "Explosion", "Impact")
def _():
    d = 2.6
    x = lp(noise(d), 700) * decay(d, 1.8)
    x += lp(noise(d), 3000) * decay(d, 9) * .7
    x += thud(d, 70, 25, 2.2) * .8
    return x


# ---- Pops and interface sounds -----------------------------------------------
@sound("pop", "Pop", "Pop & UI")
def _():
    d = 0.18
    return sine(np.geomspace(900, 180, int(d * SR))) * decay(d, 28)


@sound("click", "Click", "Pop & UI")
def _():
    d = 0.06
    return hp(noise(d), 1800) * decay(d, 90) + sine(np.full(int(d * SR), 1400)) * decay(d, 120) * .4


@sound("tap", "Tap", "Pop & UI")
def _():
    d = 0.1
    return sine(np.geomspace(500, 220, int(d * SR))) * decay(d, 50)


@sound("bubble", "Bubble", "Pop & UI")
def _():
    d = 0.25
    f = np.geomspace(260, 1000, int(d * SR))
    return sine(f) * np.sin(np.pi * np.linspace(0, 1, int(d * SR))) ** .6 * decay(d, 5)


@sound("switch", "Switch", "Pop & UI")
def _():
    d = 0.14
    x = hp(noise(.01), 2500) * decay(.01, 300)
    out = at(np.zeros(int(d * SR)), x, 0)
    return at(out, x * .7, .07)


@sound("ding", "Ding", "Pop & UI")
def _():
    return bell(1318, 1.4, 3.2)


@sound("notification", "Notification", "Pop & UI")
def _():
    out = at(np.zeros(1), bell(1046, .5, 7), 0)
    return at(out, bell(1568, .9, 5), .13)


@sound("success", "Success", "Pop & UI")
def _():
    out = np.zeros(1)
    for i, f in enumerate([523, 659, 784]):
        out = at(out, bell(f, .8, 5, ((1, 1), (2, .3), (3, .1))), i * .09)
    return out


@sound("error", "Error", "Pop & UI")
def _():
    d = 0.45
    x = square(np.full(int(d * SR), 140)) * .5 + square(np.full(int(d * SR), 148)) * .5
    return lp(x, 2200) * np.minimum(1, np.linspace(1, 0, int(d * SR)) * 6)


@sound("coin", "Coin", "Pop & UI")
def _():
    out = at(np.zeros(1), note(988, .08, 2, "square") * .5, 0)
    return at(out, note(1319, .45, 6, "square") * .5, .07)


@sound("level_up", "Level up", "Pop & UI")
def _():
    out = np.zeros(1)
    for i, f in enumerate([392, 494, 587, 784, 988, 1175]):
        out = at(out, note(f, .22, 7, "square") * .45, i * .08)
    return at(out, bell(1568, 1.0, 3), .5)


@sound("shutter", "Camera shutter", "Pop & UI")
def _():
    a = hp(noise(.03), 1500) * decay(.03, 120)
    b = hp(noise(.05), 900) * decay(.05, 80) * .8
    out = at(np.zeros(1), a, 0)
    return at(out, b, .09)


@sound("sparkle", "Sparkle", "Pop & UI")
def _():
    d = 1.4
    out = np.zeros(int(d * SR))
    for _ in range(26):
        f = rng.uniform(2200, 7500)
        when = rng.uniform(0, d - .35)
        out = at(out, bell(f, .35, 12, ((1, 1), (2, .2))) * rng.uniform(.2, .6), when)
    return out[: int(d * SR)]


@sound("magic", "Magic chime", "Pop & UI")
def _():
    out = np.zeros(1)
    for i, f in enumerate([1047, 1319, 1568, 2093, 2637]):
        out = at(out, bell(f, 1.2, 4, ((1, 1), (2.01, .3))), i * .07)
    return out


# ---- Funny / cartoon ---------------------------------------------------------
@sound("boing", "Boing", "Funny")
def _():
    d = 0.9
    t = t_(d)
    f = 220 + 160 * np.sin(2 * np.pi * 7 * t) * np.exp(-t * 3.5) + 160 * np.exp(-t * 4)
    return sine(f) * decay(d, 4.5)


@sound("whistle_up", "Slide whistle up", "Funny")
def _():
    d = 0.9
    f = np.geomspace(300, 2200, int(d * SR)) * (1 + .01 * np.sin(2 * np.pi * 6 * t_(d)))
    return sine(f) * np.minimum(1, np.linspace(0, 1, int(d * SR)) * 20) * np.minimum(1, np.linspace(1, 0, int(d * SR)) * 8)


@sound("whistle_down", "Slide whistle down", "Funny")
def _():
    d = 1.0
    f = np.geomspace(2200, 260, int(d * SR)) * (1 + .01 * np.sin(2 * np.pi * 6 * t_(d)))
    return sine(f) * np.minimum(1, np.linspace(0, 1, int(d * SR)) * 20) * np.minimum(1, np.linspace(1, 0, int(d * SR)) * 8)


@sound("cartoon_fall", "Cartoon fall", "Funny")
def _():
    d = 1.4
    f = np.geomspace(1800, 220, int(d * SR)) * (1 + .02 * np.sin(2 * np.pi * 9 * t_(d)))
    x = sine(f) * np.minimum(1, np.linspace(1, 0, int(d * SR)) * 5)
    return at(x, thud(.4, 120, 50, 12) * 1.2, d - .02)


@sound("sad_trombone", "Sad trombone", "Funny")
def _():
    out = np.zeros(1)
    notes = [(311, .5), (294, .5), (277, .5), (233, 1.3)]
    pos = 0.0
    for f, dur in notes:
        t = t_(dur)
        vib = 1 + (.02 * np.sin(2 * np.pi * 5.5 * t) if dur > 1 else 0)
        fr = np.full(len(t), float(f)) * vib
        if dur > 1:
            fr *= np.linspace(1, .88, len(t))
        n = lp(saw(fr), 1400) * np.minimum(1, t * 30) * np.minimum(1, (dur - t) * 14)
        out = at(out, n * .6, pos)
        pos += dur * .98
    return out


@sound("drumroll", "Drum roll", "Funny")
def _():
    d = 2.2
    out = np.zeros(int(d * SR))
    pos = 0.0
    while pos < d - .05:
        hit = bp(noise(.05), 200, 3500) * decay(.05, 55)
        level = .25 + .75 * (pos / d)
        out = at(out, hit * level, pos)
        pos += .045
    return out[: int(d * SR)]


@sound("rimshot", "Rimshot", "Funny")
def _():
    d = 1.0
    snare = bp(noise(.25), 250, 5000) * decay(.25, 22) + sine(np.geomspace(260, 170, int(.25 * SR))) * decay(.25, 30)
    out = at(np.zeros(int(d * SR)), snare, 0)
    out = at(out, snare * .9, .22)
    cym = hp(noise(.6), 6000) * decay(.6, 8) * .6
    return at(out, cym, .42)


@sound("tada", "Ta-da", "Funny")
def _():
    out = np.zeros(1)
    out = at(out, sum(note(f, .18, 6, "saw") for f in (392, 494, 587)) * .25, 0)
    chord = sum(lp(note(f, 1.3, 2.6, "saw"), 3500) for f in (523, 659, 784, 1047)) * .22
    return at(out, chord, .2)


@sound("squeak", "Squeak", "Funny")
def _():
    d = 0.22
    f = np.geomspace(1500, 3000, int(d * SR))
    return sine(f) * np.sin(np.pi * np.linspace(0, 1, int(d * SR)))


@sound("honk", "Honk", "Funny")
def _():
    d = 0.5
    x = saw(np.full(int(d * SR), 350)) + saw(np.full(int(d * SR), 357)) * .8
    return lp(x, 1800) * np.minimum(1, t_(d) * 60) * np.minimum(1, (d - t_(d)) * 20) * .6


@sound("record_scratch", "Record scratch", "Funny")
def _():
    d = 0.7
    f = np.geomspace(900, 120, int(d * SR)) * (1 + .3 * np.sin(2 * np.pi * 14 * t_(d)))
    x = bp(noise(d), 400, 4000) * .6 + saw(f) * .5
    return x * np.minimum(1, np.linspace(1, 0, int(d * SR)) * 3)


# ---- Ambience ----------------------------------------------------------------
@sound("heartbeat", "Heartbeat", "Ambience")
def _():
    d = 3.0
    out = np.zeros(int(d * SR))
    for k in range(3):
        base = k * .95
        out = at(out, thud(.28, 75, 45, 14) * 1.0, base)
        out = at(out, thud(.28, 65, 40, 14) * .75, base + .22)
    return out[: int(d * SR)]


@sound("clock_tick", "Clock tick", "Ambience")
def _():
    d = 3.0
    out = np.zeros(int(d * SR))
    for k in range(6):
        tick = hp(noise(.04), 1800) * decay(.04, 110) + sine(np.full(int(.04 * SR), 900)) * decay(.04, 90) * .3
        out = at(out, tick * (1 if k % 2 == 0 else .75), k * .5)
    return out[: int(d * SR)]


@sound("wind", "Wind", "Ambience")
def _():
    d = 4.0
    x = noise(d)
    lfo = 1 + .5 * np.sin(2 * np.pi * .3 * t_(d)) + .3 * np.sin(2 * np.pi * .83 * t_(d) + 1)
    return bp(x, 150, 1200, 2) * lfo * np.sin(np.pi * np.linspace(0, 1, len(x))) ** .3


@sound("rain", "Rain", "Ambience")
def _():
    d = 4.0
    x = hp(noise(d), 2500) * .5 + bp(noise(d), 800, 2500) * .25
    drops = np.zeros(int(d * SR))
    for _ in range(140):
        drops = at(drops, hp(noise(.01), 3500) * decay(.01, 400) * rng.uniform(.4, 1.0), rng.uniform(0, d - .02))
    return (x + drops[: len(x)] * 1.5) * np.minimum(1, np.minimum(t_(d), d - t_(d)) * 4)


@sound("applause", "Applause", "Ambience")
def _():
    d = 4.0
    out = np.zeros(int(d * SR))
    env = np.minimum(1, np.minimum(t_(d) * 1.2, (d - t_(d)) * .8)) ** .7
    for _ in range(520):
        c = bp(noise(.04), rng.uniform(900, 2500), rng.uniform(3000, 6500)) * decay(.04, 80) * rng.uniform(.3, 1)
        when = rng.uniform(0, d - .05)
        out = at(out, c * env[min(len(env) - 1, int(when * SR))], when)
    return out[: int(d * SR)]


@sound("crowd_cheer", "Crowd cheer", "Ambience")
def _():
    d = 3.5
    x = bp(noise(d), 300, 3000, 2)
    formant = bp(noise(d), 700, 1100) * .7 + bp(noise(d), 1800, 2600) * .4
    swell_ = np.sin(np.pi * np.linspace(0, 1, int(d * SR))) ** 1.4
    return (x + formant) * swell_ * (1 + .25 * np.sin(2 * np.pi * 4 * t_(d)))


def to_wav(path, x):
    x = np.asarray(x, dtype=np.float64)
    n = len(x)
    f = min(int(.004 * SR), n // 4)
    x[:f] *= np.linspace(0, 1, f)
    x[-int(.012 * SR):] *= np.linspace(1, 0, int(.012 * SR))
    x = x - np.mean(x)
    peak = np.max(np.abs(x)) + 1e-9
    rms = np.sqrt(np.mean(x ** 2)) + 1e-9
    # Even loudness across the library: aim for a similar RMS, never past 0.9 peak.
    # Sparse sounds (a tick, a click) are judged on their active part.
    active = x[np.abs(x) > .05 * peak]
    rms = max(rms, np.sqrt(np.mean(active ** 2)) * .45) if len(active) else rms
    x = x * min(.9 / peak, .13 / rms)
    data = (np.clip(x, -1, 1) * 32767).astype("<i2")
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    return n / SR


catalog = []
for id_, label, category, fn in SOUNDS:
    x = fn()
    secs = to_wav(OUT / f"{id_}.wav", x)
    catalog.append({"id": id_, "label": label, "category": category, "durationMs": int(round(secs * 1000))})
(OUT / "catalog.json").write_text(json.dumps(catalog, indent=1), encoding="utf-8")
print(len(catalog), "sounds,", sum(c["durationMs"] for c in catalog) / 1000, "seconds")
