"""Procedural ENEMY sounds for Megakill -> audio/<id>_<kind>[_<k>].wav (+ shared extras).

For each of the 13 enemy ids: alert, windup, attack, hurt, death, step, idle
(hurt/step/attack get variants _1.._3). Creature voices = saw/pulse + breath noise through vowel
formant filters, with pitch envelopes, jitter and growl (AM/FM); machines = servos, hydraulics, hums.
Reuses the primitives + loudness classes from gen_sfx.py.

    python3 tools/gen_enemy_sfx.py
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_sfx as G  # noqa: E402
from gen_sfx import (N, t_, noise, lp, hp, bp, dec, pad, S, at, sweep_sine, lin_sweep, thump, crack,  # noqa: E402
                     click, metal, whoosh, tail, room, drive, save, variants, P_IMPACT, P_MOVE, P_ENEMY, P_BIG)

SR = G.SR
rng = np.random.default_rng(1313)

VOWELS = {  # F1, F2, F3 (adult male-ish), scaled per creature
    "a": (800, 1150, 2900), "o": (450, 800, 2830), "u": (325, 700, 2530),
    "e": (400, 1600, 2700), "i": (270, 2300, 3000), "ae": (660, 1700, 2400),
}


def J(a=0.9, b=1.1):
    return rng.uniform(a, b)


def curve(d, pts):
    """Piecewise-linear envelope through (time_fraction, value) points."""
    n = N(d)
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return np.interp(np.linspace(0, 1, n), xs, ys)


def osc_saw(f):
    ph = np.cumsum(f) / SR
    return 2.0 * (ph % 1.0) - 1.0


def osc_sin(f):
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def osc_pulse(f, width=0.3):
    ph = (np.cumsum(f) / SR) % 1.0
    return np.where(ph < width, 1.0, -1.0)


def adsr(d, a=0.01, r=0.15):
    n = N(d)
    e = np.ones(n)
    na, nr = max(1, N(a)), max(1, min(n - 1, N(r)))
    e[:na] = np.linspace(0, 1, na)
    e[-nr:] *= np.linspace(1, 0, nr) ** 1.5
    return e


def formant(src, vowel, scale=1.0, bw=0.12, weights=(1.0, 0.6, 0.3)):
    f = VOWELS[vowel] if isinstance(vowel, str) else vowel
    out = np.zeros_like(src)
    for fc, w in zip(f, weights):
        c = fc * scale
        out += bp(src, max(40, c * (1 - bw)), c * (1 + bw), 2) * w
    return out


def voice(d, f0, vowels=("a",), scale=1.0, growl=0.0, growl_rate=45.0, breath=0.25, jitter=0.03,
          sub=0.0, rasp=0.0, src="saw"):
    """f0: number or envelope array (Hz). vowels: sequence morphed across the duration."""
    n = N(d)
    if np.isscalar(f0):
        f0 = np.full(n, float(f0))
    f0 = pad(f0, d)
    vib = 1 + jitter * lp(rng.uniform(-1, 1, n), 25) * 8
    f = f0 * vib
    if growl > 0:  # FM growl
        f = f * (1 + growl * 0.15 * np.sin(2 * np.pi * growl_rate * t_(d)))
    s = osc_saw(f) if src == "saw" else osc_pulse(f)
    if sub > 0:
        s = s + sub * osc_sin(f * 0.5)
    s = s + breath * noise(d)
    if rasp > 0:
        s = s + rasp * bp(noise(d), 1500, 6000) * (0.5 + 0.5 * np.sign(np.sin(2 * np.pi * f * 0.5 * t_(d))))
    if growl > 0:  # AM roughness
        s = s * (1 - growl * 0.5 + growl * 0.5 * np.abs(np.sin(2 * np.pi * growl_rate * 0.5 * t_(d))))
    # vowel morph: crossfade formant-filtered copies
    if len(vowels) == 1:
        return formant(s, vowels[0], scale)
    out = np.zeros(n)
    k = len(vowels) - 1
    pos = np.linspace(0, k, n)
    for i, v in enumerate(vowels):
        w = np.clip(1 - np.abs(pos - i), 0, 1)
        out += formant(s, v, scale) * w
    return out


def wet(x, amt=0.18, sec=0.35):
    return room(x, sec, amt)


def gurgle(d, rate=18, fc=500):
    return bp(noise(d), fc * 0.6, fc * 1.6) * (0.5 + 0.5 * np.sin(2 * np.pi * rate * t_(d) + 3 * lp(noise(d), 10)))


def bubbles(d, count=12, lo=200, hi=900):
    out = np.zeros(N(d))
    for _ in range(count):
        st = rng.uniform(0, d * 0.9)
        dd = rng.uniform(0.03, 0.08)
        f0 = rng.uniform(lo, hi)
        b = sweep_sine(dd, f0, f0 * 1.8, 0.05) * dec(dd, dd * 0.3)
        out += at(b, st, d) * rng.uniform(0.3, 1.0)
    return out


def servo(d, f0, f1, harm=(1, 2, 3)):
    f = np.linspace(f0, f1, N(d))
    s = sum(osc_saw(f * h) / h for h in harm)
    return bp(s, 200, 4000) * adsr(d, 0.03, 0.08)


def hiss(d, lo=2500, hi=9000, tau=None):
    x = bp(noise(d), lo, hi)
    return x * (dec(d, tau) if tau else adsr(d, 0.01, 0.1))


def clank(d=0.35, base=300):
    return S(metal(d, [base * J(), base * 2.76 * J(), base * 5.4 * J()], tau=0.07, index=2.5), crack(0.02, 3000) * 0.5)


def chime(d, f, tau=0.5):
    tt = t_(d)
    return sum(np.sin(2 * np.pi * f * m * tt) / (1 + i) for i, m in enumerate([1, 2.76, 5.4, 8.9])) * dec(d, tau)


def buzz(d, f=180, depth=0.5):
    f = f * (1 + 0.05 * lp(rng.uniform(-1, 1, N(d)), 8) * 10)
    s = osc_pulse(f, 0.2)
    return bp(s, 150, 5000) * (1 - depth + depth * np.abs(np.sin(2 * np.pi * 23 * t_(d))))


# ================================================================ per enemy generators
# Each enemy defines dict kind -> fn(i) returning a signal. Variants for hurt/step/attack.

def husk():
    sc = 0.85
    return {
        "alert": lambda i: wet(voice(0.7, curve(0.7, [(0, 110), (0.3, 160), (1, 90)]), ("u", "a", "o"), sc, growl=0.8, rasp=0.4) * adsr(0.7, 0.03, 0.3) + gurgle(0.7) * 0.25),
        "windup": lambda i: wet(voice(0.5, curve(0.5, [(0, 90), (1, 170)]), ("o", "a"), sc, growl=1.0, growl_rate=60, rasp=0.5) * adsr(0.5, 0.02, 0.05)),
        "attack": lambda i: S(voice(0.35, curve(0.35, [(0, 200 * J()), (1, 110)]), ("a", "ae"), sc, growl=0.9, rasp=0.6) * dec(0.35, 0.15, 0.005), crack(0.05, 1800) * 0.6, thump(0.2, 180, 60, 0.05) * 0.5),
        "hurt": lambda i: S(voice(0.28, curve(0.28, [(0, 220 * J()), (1, 140)]), ("e", "a"), sc, growl=0.6, rasp=0.5) * dec(0.28, 0.1, 0.004), gurgle(0.28, 25) * 0.3),
        "death": lambda i: wet(voice(1.1, curve(1.1, [(0, 180), (0.4, 120), (1, 55)]), ("a", "o", "u"), sc, growl=1.0, growl_rate=35, rasp=0.5) * adsr(1.1, 0.01, 0.6) + gurgle(1.1, 12, 350) * dec(1.1, 0.6) * 0.6, 0.25),
        "step": lambda i: S(lp(noise(0.12), 500 * J()) * dec(0.12, 0.03), bp(noise(0.08), 800, 2500) * dec(0.08, 0.01) * 0.3),
        "idle": lambda i: voice(1.6, curve(1.6, [(0, 85), (0.5, 100), (1, 80)]), ("u", "o", "u"), sc, growl=0.6, growl_rate=25, breath=0.5) * adsr(1.6, 0.3, 0.5) + gurgle(1.6, 8, 300) * 0.3,
    }


def spitter():
    sc = 1.1
    return {
        "alert": lambda i: S(hiss(0.6, 2000, 8000) * adsr(0.6, 0.05, 0.3) * 0.5, voice(0.6, curve(0.6, [(0, 240), (1, 180)]), ("i", "e"), sc, growl=0.5, breath=0.6) * adsr(0.6, 0.02, 0.3)),
        "windup": lambda i: S(gurgle(0.6, 22, 700) * curve(0.6, [(0, 0.2), (1, 1)]), voice(0.6, curve(0.6, [(0, 150), (1, 300)]), ("u", "o"), sc, growl=0.7, breath=0.5) * curve(0.6, [(0, 0.1), (1, 0.8)])),
        "attack": lambda i: S(hiss(0.3, 1500, 7000, 0.08), bp(noise(0.3), 300, 1200) * dec(0.3, 0.06), sweep_sine(0.25, 500 * J(), 150, 0.05) * dec(0.25, 0.08) * 0.6),
        "hurt": lambda i: S(voice(0.25, curve(0.25, [(0, 330 * J()), (1, 220)]), ("i", "e"), sc, growl=0.4, breath=0.5) * dec(0.25, 0.08, 0.003), hiss(0.25, 3000, 8000, 0.05) * 0.4),
        "death": lambda i: wet(S(voice(0.9, curve(0.9, [(0, 300), (1, 90)]), ("e", "a", "u"), sc, growl=0.6, breath=0.6) * adsr(0.9, 0.01, 0.5), gurgle(0.9, 15, 600) * dec(0.9, 0.4) * 0.7, bubbles(0.9, 10) * 0.4)),
        "step": lambda i: S(lp(noise(0.1), 700 * J()) * dec(0.1, 0.02) * 0.8, bp(noise(0.05), 2000, 5000) * dec(0.05, 0.008) * 0.2),
        "idle": lambda i: hiss(1.4, 2000, 6000) * adsr(1.4, 0.3, 0.6) * 0.4 + gurgle(1.4, 6, 500) * 0.5 * adsr(1.4, 0.4, 0.4),
    }


def drone():
    return {
        "alert": lambda i: S(servo(0.5, 600, 1400), chime(0.5, 1800, 0.15) * 0.3),
        "windup": lambda i: S(servo(0.5, 500, 2200, (1, 2)), sweep_sine(0.5, 800, 2400, 0.4) * adsr(0.5, 0.05, 0.05) * 0.4),
        "attack": lambda i: S(sweep_sine(0.15, 2200 * J(), 700, 0.03) * dec(0.15, 0.05), crack(0.03, 4000) * 0.5),
        "hurt": lambda i: S(clank(0.25, 600 * J()) * 0.6, hiss(0.25, 3000, 9000, 0.04) * 0.5, servo(0.2, 900, 400) * 0.4),
        "death": lambda i: wet(S(servo(0.9, 1200, 120, (1, 2, 3)) * dec(0.9, 0.5), crack(0.1, 2000), lp(noise(0.9), 1500) * dec(0.9, 0.3) * 0.5)),
        "step": lambda i: servo(0.15, 900 * J(), 1100 * J()) * 0.5,
        "idle": lambda i: bp(osc_saw(np.full(N(2.0), 95.0)) + 0.5 * osc_saw(np.full(N(2.0), 190.5)), 80, 3000) * (0.8 + 0.2 * np.sin(2 * np.pi * 12 * t_(2.0))),
    }


def brute():
    sc = 0.6
    return {
        "alert": lambda i: wet(S(voice(1.2, curve(1.2, [(0, 70), (0.3, 95), (1, 60)]), ("o", "a", "o"), sc, growl=1.0, growl_rate=30, sub=0.8, rasp=0.5) * adsr(1.2, 0.05, 0.5), thump(0.5, 80, 35, 0.2) * 0.5), 0.3, 0.6),
        "windup": lambda i: wet(voice(0.7, curve(0.7, [(0, 60), (1, 110)]), ("u", "a"), sc, growl=1.0, growl_rate=40, sub=0.7, rasp=0.6) * curve(0.7, [(0, 0.3), (1, 1)])),
        "attack": lambda i: S(voice(0.5, curve(0.5, [(0, 130 * J()), (1, 70)]), ("a",), sc, growl=1.0, sub=0.6, rasp=0.7) * dec(0.5, 0.2, 0.005), whoosh(0.4, 300, 1500) * 0.6, thump(0.4, 120, 40, 0.15) * 0.7),
        "hurt": lambda i: S(voice(0.35, curve(0.35, [(0, 120 * J()), (1, 80)]), ("a", "o"), sc, growl=0.8, sub=0.6, rasp=0.4) * dec(0.35, 0.14, 0.005), clank(0.2, 220) * 0.2),
        "death": lambda i: wet(S(voice(1.5, curve(1.5, [(0, 110), (0.5, 80), (1, 40)]), ("a", "o", "u"), sc, growl=1.0, growl_rate=25, sub=0.9, rasp=0.5) * adsr(1.5, 0.01, 0.8), at(thump(0.6, 90, 30, 0.25), 0.8, 1.5), at(lp(noise(0.5), 400) * dec(0.5, 0.15), 0.85, 1.5)), 0.3, 0.7),
        "step": lambda i: S(thump(0.3, 90 * J(), 35, 0.08), lp(noise(0.25), 300) * dec(0.25, 0.06), clank(0.2, 180 * J()) * 0.15),
        "idle": lambda i: voice(2.0, curve(2.0, [(0, 55), (0.5, 62), (1, 52)]), ("u", "o", "u"), sc, growl=0.7, growl_rate=18, sub=0.8, breath=0.6) * adsr(2.0, 0.4, 0.6),
    }


def leaper():
    sc = 1.35
    return {
        "alert": lambda i: wet(voice(0.6, curve(0.6, [(0, 500), (0.2, 900), (1, 650)]), ("i", "e", "i"), sc, growl=0.6, growl_rate=70, rasp=0.6) * adsr(0.6, 0.01, 0.3)),
        "windup": lambda i: S(voice(0.45, curve(0.45, [(0, 300), (1, 700)]), ("u", "i"), sc, growl=0.8, growl_rate=80, rasp=0.5) * curve(0.45, [(0, 0.2), (1, 1)]), clawscrape(0.45) * 0.4),
        "attack": lambda i: S(voice(0.4, curve(0.4, [(0, 1100 * J()), (1, 600)]), ("i", "e"), sc, growl=0.7, rasp=0.8) * dec(0.4, 0.15, 0.003), whoosh(0.3, 800, 3000) * 0.4),
        "hurt": lambda i: voice(0.22, curve(0.22, [(0, 900 * J()), (1, 600)]), ("e", "i"), sc, growl=0.5, rasp=0.5) * dec(0.22, 0.08, 0.002),
        "death": lambda i: wet(voice(0.9, curve(0.9, [(0, 1000), (0.3, 700), (1, 200)]), ("i", "e", "a"), sc, growl=0.9, growl_rate=50, rasp=0.6) * adsr(0.9, 0.005, 0.5)),
        "step": lambda i: S(clawscrape(0.09) * 0.6, click(5000) * 0.5),
        "idle": lambda i: S(*[at(click(rng.uniform(3000, 6000)) * rng.uniform(0.3, 1), rng.uniform(0, 1.4), 1.5) for _ in range(14)], voice(1.5, 380, ("u", "i", "u"), sc, growl=0.4, breath=0.8) * adsr(1.5, 0.3, 0.5) * 0.3),
    }


def clawscrape(d):
    x = bp(noise(d), 2500, 7000)
    gate = (np.sin(2 * np.pi * 40 * t_(d)) > 0.3).astype(float)
    return x * lp(gate, 300) * adsr(d, 0.005, d * 0.3)


def gunner():
    sc = 1.0
    robo = lambda d, f, vs: bp(voice(d, f, vs, sc, growl=0.0, breath=0.05, jitter=0.0, src="pulse"), 150, 4000) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 55 * t_(d))))
    cock = lambda: S(click(3500), at(click(2500), 0.06, 0.2), at(clank(0.12, 900), 0.06, 0.2) * 0.4)
    return {
        "alert": lambda i: S(robo(0.5, curve(0.5, [(0, 160), (0.5, 220), (1, 140)]), ("a", "e", "o")) * adsr(0.5, 0.01, 0.1), at(cock(), 0.4, 0.7)),
        "windup": lambda i: S(cock(), at(servo(0.3, 400, 900), 0.1, 0.45) * 0.4),
        "attack": lambda i: S(crack(0.04, 2500), thump(0.18, 300 * J(), 80, 0.05) * 0.8, bp(noise(0.15), 800, 4000) * dec(0.15, 0.03) * 0.6),
        "hurt": lambda i: S(robo(0.2, 220 * J(), ("e", "a")) * dec(0.2, 0.08), clank(0.15, 500 * J()) * 0.4),
        "death": lambda i: wet(S(robo(0.8, curve(0.8, [(0, 220), (1, 60)]), ("a", "o", "u")) * adsr(0.8, 0.01, 0.4), at(clank(0.4, 260), 0.35, 0.8), servo(0.8, 600, 80) * 0.3)),
        "step": lambda i: S(lp(noise(0.1), 900) * dec(0.1, 0.02), clank(0.1, 700 * J()) * 0.25),
        "idle": lambda i: S(servo(1.2, 300, 320) * 0.25, at(robo(0.3, 180, ("o",)) * adsr(0.3, 0.01, 0.1) * 0.5, 0.6, 1.2)),
    }


def bloater():
    sc = 0.75
    return {
        "alert": lambda i: S(voice(0.8, curve(0.8, [(0, 90), (1, 120)]), ("o", "u"), sc, growl=0.4, breath=0.4) * adsr(0.8, 0.05, 0.3), bubbles(0.8, 14, 150, 500) * 0.5),
        "windup": lambda i: inflate(1.0),
        "attack": lambda i: S(thump(0.5, 160, 40, 0.2), lp(noise(0.5), 1200) * dec(0.5, 0.15), bubbles(0.5, 20, 200, 900) * 0.4),
        "hurt": lambda i: S(bubbles(0.3, 6, 200, 700) * 0.6, voice(0.3, curve(0.3, [(0, 140 * J()), (1, 100)]), ("o",), sc, growl=0.3) * dec(0.3, 0.1)),
        "death": lambda i: wet(S(bp(noise(0.6), 300, 2500) * dec(0.6, 0.12) * 1.2, thump(0.6, 140, 35, 0.25), bubbles(0.6, 25, 150, 1200) * 0.5)),
        "step": lambda i: S(lp(noise(0.15), 300) * dec(0.15, 0.05), bubbles(0.15, 3, 150, 400) * 0.4),
        "idle": lambda i: bubbles(1.8, 18, 120, 600) * 0.7 + voice(1.8, 80, ("u", "o", "u"), sc, growl=0.3, breath=0.5) * adsr(1.8, 0.4, 0.5) * 0.4,
    }


def inflate(d):
    f = curve(d, [(0, 120), (1, 520)])
    rubber = osc_saw(f * (1 + 0.02 * np.sin(2 * np.pi * 9 * t_(d))))
    return S(bp(rubber, 200, 2500) * curve(d, [(0, 0.1), (1, 1)]), lp(noise(d), 900) * curve(d, [(0, 0.1), (1, 0.6)]) * 0.5)


def sentry():
    return {
        "alert": lambda i: S(hydraulic(0.7), at(chime(0.4, 1500, 0.1) * 0.3, 0.5, 0.9)),
        "windup": lambda i: laser_charge(0.9),
        "attack": lambda i: laser_beam(1.2),
        "hurt": lambda i: S(clank(0.25, 700 * J()) * 0.7, hiss(0.2, 3000, 9000, 0.03) * 0.3),
        "death": lambda i: wet(S(hydraulic(0.9, down=True), crack(0.1, 1500), clank(0.5, 200) * 0.6, servo(0.9, 800, 60) * 0.4)),
        "step": lambda i: S(servo(0.25, 400 * J(), 500 * J()) * 0.6, hiss(0.25, 3000, 8000, 0.05) * 0.2),
        "idle": lambda i: bp(osc_saw(np.full(N(2.0), 60.0)) + 0.4 * osc_sin(np.full(N(2.0), 120.0)), 50, 1200) * (0.85 + 0.15 * np.sin(2 * np.pi * 0.7 * t_(2.0))),
    }


def hydraulic(d, down=False):
    f0, f1 = (500, 150) if down else (150, 500)
    return S(hiss(d, 2000, 8000) * curve(d, [(0, 1), (0.6, 0.6), (1, 0)]) * 0.6, servo(d, f0, f1) * 0.6, at(clank(0.2, 300), d - 0.2, d) * 0.5)


def laser_charge(d):
    f = curve(d, [(0, 200), (1, 2400)])
    return S(osc_sin(f) * curve(d, [(0, 0.1), (1, 1)]) * 0.7, bp(osc_saw(f * 0.5), 300, 5000) * 0.3 * curve(d, [(0, 0), (1, 1)]))


def laser_beam(d):
    tt = t_(d)
    base = osc_saw(np.full(N(d), 110.0)) + osc_saw(np.full(N(d), 111.3)) + 0.5 * osc_sin(np.full(N(d), 880.0))
    crackle = bp(noise(d), 3000, 9000) * (rng.uniform(0, 1, N(d)) > 0.97) * 3
    return S(bp(base, 80, 4000) * (0.8 + 0.2 * np.sin(2 * np.pi * 30 * tt)) * adsr(d, 0.01, 0.1), crackle * 0.3, crack(0.03, 2000))


def phantom():
    return {
        "alert": lambda i: wet(S(whisper(0.8)[::-1], chime(0.8, 1300, 0.4) * 0.3), 0.4, 0.8),
        "windup": lambda i: wet(S(whisper(0.6), chime(0.6, 990, 0.6) * 0.4, chime(0.6, 1485, 0.6) * 0.3), 0.35, 0.6),
        "attack": lambda i: wet(S(sweep_sine(0.4, 1800 * J(), 600, 0.15) * dec(0.4, 0.2), chime(0.4, 2200 * J(), 0.15) * 0.4), 0.3, 0.6),
        "hurt": lambda i: S(chime(0.3, 1700 * J(), 0.08), whisper(0.3) * 0.5),
        "death": lambda i: wet(S(whisper(1.2)[::-1] * 0.8, *[at(chime(0.5, f, 0.3) * 0.4, k * 0.12, 1.2) for k, f in enumerate([2093, 1760, 1397, 1047, 784])]), 0.5, 1.0),
        "step": lambda i: hp(noise(0.12), 4000) * dec(0.12, 0.03) * 0.4,
        "idle": lambda i: wet(whisper(1.8) * 0.6, 0.5, 0.8),
    }


def whisper(d):
    n = noise(d)
    vs = rng.choice(list(VOWELS.keys()), 4)
    out = np.zeros(N(d))
    pos = np.linspace(0, 3, N(d))
    for i, v in enumerate(vs):
        w = np.clip(1 - np.abs(pos - i), 0, 1)
        out += formant(n, v, 1.2, 0.2) * w
    am = 0.4 + 0.6 * np.abs(np.sin(2 * np.pi * 3.5 * t_(d) + rng.uniform(0, 3)))
    return out * am * adsr(d, 0.1, d * 0.3)


def shieldbearer():
    sc = 0.8
    return {
        "alert": lambda i: S(voice(0.7, curve(0.7, [(0, 110), (0.3, 140), (1, 100)]), ("o", "a"), sc, growl=0.6, sub=0.3) * adsr(0.7, 0.02, 0.3), at(clank(0.4, 240), 0.1, 0.7) * 0.7),
        "windup": lambda i: S(voice(0.6, curve(0.6, [(0, 90), (1, 150)]), ("u", "a"), sc, growl=0.8, sub=0.4, rasp=0.3) * curve(0.6, [(0, 0.3), (1, 1)]), metal_drag(0.6) * 0.5),
        "attack": lambda i: S(clank(0.4, 200 * J()) * 1.2, thump(0.3, 140, 50, 0.1), voice(0.3, 170 * J(), ("a",), sc, growl=0.7, rasp=0.4) * dec(0.3, 0.1) * 0.6),
        "hurt": lambda i: S(voice(0.25, curve(0.25, [(0, 160 * J()), (1, 110)]), ("a", "o"), sc, growl=0.5) * dec(0.25, 0.1), clank(0.15, 400) * 0.2),
        "death": lambda i: wet(S(voice(1.0, curve(1.0, [(0, 140), (1, 60)]), ("a", "o", "u"), sc, growl=0.8, sub=0.4) * adsr(1.0, 0.01, 0.5), at(clank(0.6, 180) * 1.2, 0.45, 1.0), at(clank(0.4, 260), 0.6, 1.0) * 0.6)),
        "step": lambda i: S(lp(noise(0.15), 500) * dec(0.15, 0.04), clank(0.15, 350 * J()) * 0.35),
        "idle": lambda i: S(voice(1.5, 90, ("u", "o"), sc, growl=0.4, breath=0.5) * adsr(1.5, 0.4, 0.5) * 0.6, at(clank(0.2, 600) * 0.15, 0.9, 1.5)),
    }


def metal_drag(d):
    return bp(noise(d), 1500, 4500) * (0.6 + 0.4 * lp(rng.uniform(0, 1, N(d)), 30) * 3) * adsr(d, 0.05, 0.1)


def swarmer():
    return {
        "alert": lambda i: S(buzz(0.5, 260) * adsr(0.5, 0.02, 0.2), chitter(0.5) * 0.4),
        "windup": lambda i: buzz(0.4, 220) * curve(0.4, [(0, 0.3), (1, 1)]) * (1 + curve(0.4, [(0, 0), (1, 0.5)])),
        "attack": lambda i: S(buzz(0.25, 380 * J(), 0.2) * dec(0.25, 0.1), chitter(0.2) * 0.6),
        "hurt": lambda i: S(chitter(0.15) * 0.8, click(6000) * 0.5),
        "death": lambda i: S(buzz(0.5, 300) * curve(0.5, [(0, 1), (1, 0)]) * np.linspace(1, 0.4, N(0.5)), crack(0.04, 3000), chitter(0.4) * 0.5),
        "step": lambda i: buzz(0.12, 240 * J(), 0.3) * dec(0.12, 0.05) * 0.5,
        "idle": lambda i: buzz(2.0, 200, 0.6) * 0.8,
    }


def chitter(d):
    out = np.zeros(N(d))
    for _ in range(int(d * 40)):
        out += at(click(rng.uniform(3000, 7000)) * rng.uniform(0.3, 1), rng.uniform(0, d * 0.95), d)
    return out


def summoner():
    def choir(d, root, vs=("a", "o")):
        notes = [root, root * 1.189, root * 1.498]  # minor triad
        return sum(voice(d, n * (1 + 0.004 * k), vs, 1.0, breath=0.2, jitter=0.01) for k, n in enumerate(notes))
    return {
        "alert": lambda i: wet(choir(1.0, 147) * adsr(1.0, 0.2, 0.4), 0.4, 0.9),
        "windup": lambda i: wet(S(choir(1.2, 110, ("o", "a")) * curve(1.2, [(0, 0.2), (1, 1)]), sweep_sine(1.2, 55, 110, 0.6) * 0.5), 0.4, 0.9),
        "attack": lambda i: wet(S(choir(0.6, 196 * J(), ("a",)) * dec(0.6, 0.3, 0.02), chime(0.6, 784, 0.3) * 0.4), 0.35, 0.8),
        "hurt": lambda i: voice(0.3, curve(0.3, [(0, 260 * J()), (1, 180)]), ("e", "a"), 1.0, breath=0.3) * dec(0.3, 0.1),
        "death": lambda i: wet(S(choir(1.4, 220, ("a", "o", "u")) * adsr(1.4, 0.01, 0.9) * np.linspace(1, 0.3, N(1.4)), sweep_sine(1.4, 220, 40, 0.5) * dec(1.4, 0.6) * 0.5), 0.5, 1.2),
        "step": lambda i: lp(noise(0.1), 600 * J()) * dec(0.1, 0.02) * 0.6,
        "idle": lambda i: wet(choir(2.0, 98, ("u", "o", "u")) * adsr(2.0, 0.5, 0.6) * 0.6 + sweep_sine(2.0, 49, 49, 1) * 0.3, 0.4, 0.9),
    }


def mortar():
    return {
        "alert": lambda i: S(servo(0.5, 200, 400) * 0.6, at(clank(0.3, 300), 0.25, 0.6)),
        "windup": lambda i: S(servo(0.6, 150, 500, (1, 2)) * 0.7, at(click(2000), 0.5, 0.6), hiss(0.6, 2000, 6000) * curve(0.6, [(0, 0), (1, 0.4)])),
        "attack": lambda i: S(thump(0.5, 140 * J(), 45, 0.18) * 1.2, lp(noise(0.4), 800) * dec(0.4, 0.08), crack(0.05, 1500) * 0.6, tail(0.5, 600, 0.2) * 0.4),
        "hurt": lambda i: clank(0.25, 450 * J()) * 0.8,
        "death": lambda i: wet(S(thump(0.8, 120, 35, 0.3), clank(0.6, 200), lp(noise(0.8), 1500) * dec(0.8, 0.2) * 0.8)),
        "step": lambda i: S(thump(0.2, 110 * J(), 45, 0.05), clank(0.12, 500) * 0.2),
        "idle": lambda i: servo(1.5, 180, 200) * 0.3 * adsr(1.5, 0.3, 0.3),
    }


ENEMIES = {
    "husk": husk, "spitter": spitter, "drone": drone, "brute": brute, "leaper": leaper, "gunner": gunner,
    "bloater": bloater, "sentry": sentry, "phantom": phantom, "shieldbearer": shieldbearer, "swarmer": swarmer,
    "summoner": summoner, "mortar": mortar,
}
VARIANT_KINDS = {"hurt": 3, "step": 3, "attack": 2}
PEAKS = {"alert": P_ENEMY, "windup": P_ENEMY, "attack": P_ENEMY, "hurt": 0.7, "death": P_ENEMY, "step": P_MOVE, "idle": 0.5}


def extras():
    save("shield_break", S(*[at(chime(0.6, f * J(), 0.25), k * 0.02, 0.6) for k, f in enumerate([1400, 2100, 2900, 3700])], crack(0.06, 3000) * 1.2, hp(noise(0.6), 3000) * dec(0.6, 0.15) * 0.5), P_IMPACT)
    variants("shield_block", lambda i: S(clank(0.3, 700 * J()), crack(0.03, 3500) * 0.6), 2, P_IMPACT)
    save("laser_charge", laser_charge(1.0), P_ENEMY)
    save("laser_beam", laser_beam(1.5), P_ENEMY)
    save("teleport", wet(S(sweep_sine(0.45, 300, 2500, 0.2) * dec(0.45, 0.2), whisper(0.45) * 0.6, chime(0.45, 1600, 0.2) * 0.3), 0.3, 0.6), P_ENEMY)
    save("summon", wet(S(sweep_sine(1.2, 40, 160, 0.8) * adsr(1.2, 0.3, 0.3), *[at(chime(0.6, f, 0.4) * 0.3, k * 0.15, 1.2) for k, f in enumerate([294, 349, 440, 587])], lp(noise(1.2), 400) * adsr(1.2, 0.6, 0.4) * 0.5), 0.4, 1.0), P_ENEMY)
    save("mortar_whistle", osc_sin(curve(1.2, [(0, 2600), (1, 900)])) * curve(1.2, [(0, 0.2), (0.8, 1), (1, 0.6)]) + hp(noise(1.2), 4000) * 0.05, 0.6)
    variants("mortar_impact", lambda i: S(thump(0.9, 110 * J(), 30, 0.35) * 1.3, lp(noise(0.9), 1400) * dec(0.9, 0.25), crack(0.06, 1500), tail(0.9, 500, 0.4, 0.05) * 0.6), 2, P_BIG)
    save("bloater_inflate", inflate(1.2), P_ENEMY)
    save("swarm_buzz", buzz(2.0, 210, 0.5), 0.5)
    save("elite_spawn", wet(S(sweep_sine(0.9, 60, 220, 0.4) * adsr(0.9, 0.05, 0.4), *[at(chime(0.5, f, 0.3) * 0.4, k * 0.08, 0.9) for k, f in enumerate([523, 622, 784])], crack(0.05, 2000) * 0.5), 0.35, 0.8), P_ENEMY)


def main():
    for eid, fn in ENEMIES.items():
        gens = fn()
        for kind, g in gens.items():
            name = f"{eid}_{kind}"
            # remove a stale single file / variants so variant selection stays consistent
            k = VARIANT_KINDS.get(kind, 0)
            if k:
                variants(name, g, k, PEAKS[kind])
            else:
                save(name, g(1), PEAKS[kind])
    extras()
    print(f"enemy sfx: {G.COUNT} files")


if __name__ == "__main__":
    main()
