"""Procedural sound effects for Megakill -> audio/<name>.wav or audio/<name>_<k>.wav (variants).

Every weapon sound is built from layers:  transient (click/crack)  +  body (pitch-swept thump, filtered noise)
+  mechanical detail (metallic resonances)  +  tail (room/echo).  16-bit mono 44.1 kHz.

    python3 tools/gen_sfx.py
"""
import os
import wave

import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio")
rng = np.random.default_rng(7)


# ---------------------------------------------------------------- primitives
def N(d):
    return int(SR * d)


def t_(d):
    return np.arange(N(d)) / SR


def noise(d):
    return rng.uniform(-1, 1, N(d))


def lp(x, fc, o=2):
    return sosfilt(butter(o, min(fc, SR * 0.45), "low", fs=SR, output="sos"), x)


def hp(x, fc, o=2):
    return sosfilt(butter(o, fc, "high", fs=SR, output="sos"), x)


def bp(x, lo, hi, o=2):
    return sosfilt(butter(o, [lo, min(hi, SR * 0.45)], "band", fs=SR, output="sos"), x)


def dec(d, tau, attack=0.0005):
    t = t_(d)
    return np.exp(-t / tau) * np.clip(t / max(attack, 1e-6), 0, 1)


def pad(x, d):
    n = N(d)
    if len(x) >= n:
        return x[:n]
    return np.concatenate([x, np.zeros(n - len(x))])


def mix(d, *layers):
    out = np.zeros(N(d))
    for layer in layers:
        out += pad(layer, d)
    return out


def S(*xs):
    """Sum layers of different lengths."""
    n = max(len(x) for x in xs)
    out = np.zeros(n)
    for x in xs:
        out[: len(x)] += x
    return out


def at(x, delay, d):
    return pad(np.concatenate([np.zeros(N(delay)), x]), d)


def sweep_sine(d, f0, f1, curve=0.03):
    t = t_(d)
    f = f1 + (f0 - f1) * np.exp(-t / curve)
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def lin_sweep(d, f0, f1):
    f = np.linspace(f0, f1, N(d))
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def thump(d, f0=160, f1=45, tau=0.12, curve=0.03):
    return sweep_sine(d, f0, f1, curve) * dec(d, tau)


def crack(d=0.03, fc=2500, tau=0.006):
    return hp(noise(d), fc) * dec(d, tau)


def click(fc=4000, d=0.006):
    return bp(noise(d), fc * 0.7, fc * 1.4) * dec(d, 0.0015)


def metal(d, freqs, tau=0.08, index=1.5):
    t = t_(d)
    out = np.zeros(N(d))
    for i, f in enumerate(freqs):
        out += np.sin(2 * np.pi * f * t + index * np.sin(2 * np.pi * f * 1.41 * t) * dec(d, tau * 0.5)) / (1 + i * 0.6)
    return out * dec(d, tau)


def whoosh(d, f0, f1, q=0.5):
    x = noise(d)
    out = np.zeros_like(x)
    seg = 512
    for i in range(0, len(x), seg):
        p = i / len(x)
        fc = f0 + (f1 - f0) * p
        out[i:i + seg] = bp(x[max(0, i - 256):i + seg], fc * (1 - q / 2), fc * (1 + q / 2), 1)[-len(x[i:i + seg]):]
    return out


def tail(d, fc=900, tau=0.25, delay=0.0):
    return at(lp(noise(d), fc) * dec(d, tau, 0.01), delay, d)


def room(x, seconds=0.5, wet=0.25, damp=5000):
    n = N(seconds)
    ir = rng.uniform(-1, 1, n) * np.exp(-np.arange(n) / SR / (seconds / 5))
    ir = lp(ir, damp)
    ir /= np.sqrt(np.sum(ir ** 2))
    y = fftconvolve(x, ir)[: len(x)]
    return x * (1 - wet) + y * wet


def drive(x, amt=2.0):
    return np.tanh(x * amt) / np.tanh(amt)


def fade_out(x, tail_s=0.02):
    n = min(len(x), N(tail_s))
    x = x.copy()
    x[-n:] *= np.linspace(1, 0, n)
    return x


COUNT = 0


def save(name, x, peak=0.9):
    """Peak-normalise to `peak` (consistent loudness classes), fade tail, write 16-bit."""
    global COUNT
    x = x - np.mean(x)
    x = fade_out(x, 0.015)
    m = np.max(np.abs(x)) + 1e-9
    x = x / m * peak
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype(np.int16).tobytes())
    COUNT += 1


def variants(name, fn, k, peak):
    for i in range(1, k + 1):
        save(f"{name}_{i}", fn(i), peak)


# loudness classes (peak)
P_WEAPON = 0.95
P_BIG = 0.98
P_IMPACT = 0.7
P_MOVE = 0.45
P_UI = 0.5
P_ENEMY = 0.8


def J(a=0.9, b=1.1):
    return rng.uniform(a, b)


# ---------------------------------------------------------------- weapons
def shoot(i):
    d = 0.7
    s = J()
    return room(drive(mix(d,
                    crack(0.05, 1800, 0.008) * 1.4,
                    thump(0.4, 220 * s, 55, 0.09, 0.02) * 1.3,
                    bp(noise(0.25), 400, 3000) * dec(0.25, 0.035),
                    at(metal(0.12, [2300 * s, 3700 * s, 5100], 0.03), 0.004, d) * 0.25,
                    tail(d, 1200, 0.18, 0.02) * 0.5), 2.2), 0.6, 0.18)


def charge_shot():
    d = 1.3
    zap = lin_sweep(0.9, 2400, 120) * dec(0.9, 0.25)
    return room(drive(mix(d, crack(0.06, 1200, 0.01) * 1.5, thump(0.9, 160, 30, 0.35, 0.05) * 1.6, zap * 0.6,
                          bp(noise(0.6), 2000, 8000) * dec(0.6, 0.12) * 0.6, tail(d, 900, 0.4, 0.03) * 0.7), 1.8), 1.0, 0.25)


def charge_ready():
    d = 0.4
    t = t_(d)
    tone = (np.sin(2 * np.pi * 1320 * t) + 0.5 * np.sin(2 * np.pi * 1980 * t) + 0.3 * np.sin(2 * np.pi * 2640 * t)) * dec(d, 0.12)
    return mix(d, tone, click(6000) * 0.5)


def revolver_spin():
    d = 0.45
    out = np.zeros(N(d))
    for k in range(6):
        out += at(S(metal(0.03, [3100 + k * 40, 4800], 0.008), click(5000) * 0.6), 0.06 * k * (1 - k * 0.05), d) * (1 - k * 0.1)
    return out


def shotgun(i):
    d = 1.1
    s = J(0.92, 1.08)
    return room(drive(mix(d,
                          crack(0.07, 1200, 0.012) * 1.6,
                          thump(0.6, 140 * s, 38, 0.16, 0.03) * 1.8,
                          bp(noise(0.4), 200, 2500) * dec(0.4, 0.06) * 1.2,
                          lp(noise(0.8), 500) * dec(0.8, 0.2) * 0.9,
                          tail(d, 700, 0.35, 0.03) * 0.8), 1.6), 1.0, 0.22)


def shotgun_pump():
    d = 0.55
    back = mix(0.15, bp(noise(0.15), 800, 3000) * dec(0.15, 0.04), metal(0.1, [1800, 2900], 0.03) * 0.5, click(3000))
    fwd = mix(0.15, bp(noise(0.15), 600, 2500) * dec(0.15, 0.03), metal(0.1, [1500, 2600], 0.04) * 0.6, click(2500) * 1.2)
    return mix(d, back, at(fwd, 0.22, d))


def nailgun_fire(i):
    d = 0.2
    s = J(0.9, 1.15)
    return mix(d,
               click(5000 * s, 0.008) * 1.2,
               crack(0.03, 3000, 0.004),
               thump(0.1, 600 * s, 180, 0.03, 0.01) * 0.8,
               bp(noise(0.12), 1500, 6000) * dec(0.12, 0.02) * 0.6,
               at(metal(0.06, [2900 * s, 4400 * s], 0.015), 0.003, d) * 0.4)


def nail_hit(i):
    d = 0.18
    s = J(0.85, 1.2)
    return mix(d, metal(0.15, [3400 * s, 5100 * s, 6800 * s], 0.03, 2.0) * 0.8, click(6000) * 0.7,
               bp(noise(0.08), 800, 3000) * dec(0.08, 0.01) * 0.6)


def nailgun_alt():
    d = 0.9
    t = t_(d)
    hum = (np.sin(2 * np.pi * 110 * t) + 0.6 * np.sin(2 * np.pi * 220.7 * t) + 0.3 * np.sign(np.sin(2 * np.pi * 55 * t))) * dec(d, 0.4, 0.02)
    return mix(d, lin_sweep(0.3, 300, 1500) * dec(0.3, 0.1) * 0.6, hum * 0.6, click(2500) * 0.8,
               metal(0.3, [880, 1320, 1975], 0.12) * 0.4)


def rail_charge():
    d = 1.4
    t = t_(d)
    f = 80 + 1400 * (t / d) ** 2
    whine = np.sin(2 * np.pi * np.cumsum(f) / SR) + 0.4 * np.sin(2 * np.pi * np.cumsum(f * 2.01) / SR)
    env = (t / d) ** 1.5
    crackle = hp(noise(d), 4000) * (rng.uniform(0, 1, N(d)) > 0.995) * 3.0
    return mix(d, whine * env * 0.7, crackle * env, lp(noise(d), 300) * env * 0.4)


def rail_fire():
    d = 2.2
    return room(drive(mix(d,
                          crack(0.08, 800, 0.015) * 2.0,
                          thump(1.2, 120, 22, 0.5, 0.08) * 2.2,
                          lin_sweep(1.0, 5000, 200) * dec(1.0, 0.18) * 0.5,
                          bp(noise(1.2), 1500, 9000) * dec(1.2, 0.25) * 0.8,
                          tail(d, 600, 0.7, 0.04) * 1.0), 2.2), 1.5, 0.3)


def rocket_fire():
    d = 1.3
    return room(mix(d,
                    thump(0.5, 110, 40, 0.15, 0.04) * 1.4,
                    crack(0.05, 1500, 0.01) * 0.8,
                    whoosh(1.1, 400, 2500, 0.8) * dec(1.1, 0.5, 0.02) * 1.6,
                    lp(noise(1.2), 350) * dec(1.2, 0.35, 0.03) * 1.2,
                    tail(d, 800, 0.4, 0.05) * 0.6), 1.0, 0.2)


def rocket_alt():
    d = 0.6
    t = t_(d)
    beep = np.sign(np.sin(2 * np.pi * 1760 * t)) * ((t % 0.12) < 0.05) * dec(d, 0.3) * 0.5
    return mix(d, lin_sweep(0.25, 600, 1800) * dec(0.25, 0.1) * 0.6, beep, click(3000))


def coin_toss():
    d = 0.6
    t = t_(d)
    ring = (np.sin(2 * np.pi * 3520 * t) + 0.6 * np.sin(2 * np.pi * 5280 * t) + 0.3 * np.sin(2 * np.pi * 7040 * t))
    flutter = 0.55 + 0.45 * np.sign(np.sin(2 * np.pi * 26 * t))
    return mix(d, click(7000) * 0.8, ring * flutter * dec(d, 0.18) * 0.6)


def coin_hit():
    d = 1.1
    t = t_(d)
    ping = sum(np.sin(2 * np.pi * f * t) * g for f, g in ((1900, 1), (2850, 0.7), (4100, 0.45), (5600, 0.3))) * dec(d, 0.28)
    return room(mix(d, crack(0.03, 3000, 0.005) * 1.2, ping, lin_sweep(0.4, 6000, 1500) * dec(0.4, 0.08) * 0.3), 1.0, 0.3)


def core_throw():
    d = 0.4
    return mix(d, click(2000) * 1.2, bp(noise(0.2), 300, 1500) * dec(0.2, 0.04), lin_sweep(0.3, 220, 660) * dec(0.3, 0.12) * 0.5,
               whoosh(0.35, 800, 2500, 0.6) * dec(0.35, 0.15) * 0.4)


def explosion(i):
    d = 2.0
    s = J(0.85, 1.15)
    rumble = lp(noise(d), 180 * s) * dec(d, 0.7, 0.01)
    debris = np.zeros(N(d))
    for _ in range(14):
        debris += at(click(rng.uniform(1500, 6000), 0.01) * rng.uniform(0.2, 0.6), rng.uniform(0.15, 1.2), d)
    return room(drive(mix(d,
                          crack(0.1, 700, 0.02) * 2.0,
                          thump(1.2, 90 * s, 25, 0.5, 0.06) * 2.2,
                          bp(noise(1.0), 300, 3000) * dec(1.0, 0.18) * 1.4,
                          rumble * 2.0, debris * 0.5), 2.5), 1.2, 0.3)


# ---------------------------------------------------------------- player / melee
def punch(i):
    d = 0.3
    return mix(d, whoosh(0.08, 1500, 600, 0.8) * dec(0.08, 0.05) * 0.5,
               at(mix(0.25, thump(0.25, 180 * J(), 60, 0.06, 0.015) * 1.3, bp(noise(0.08), 300, 2000) * dec(0.08, 0.02), click(1800)), 0.03, d))


def parry():
    d = 1.4
    t = t_(d)
    ring = sum(np.sin(2 * np.pi * f * t + 0.5 * np.sin(2 * np.pi * f * 1.5 * t)) * g for f, g in ((1240, 1), (1860, .7), (2710, .45), (3920, .3), (5230, .2)))
    return room(drive(mix(d, crack(0.05, 2000, 0.008) * 2.0, thump(0.4, 300, 80, 0.1) * 1.2, ring * dec(d, 0.4) * 0.8,
                          lin_sweep(0.5, 400, 3000) * dec(0.5, 0.1) * 0.3), 1.5), 1.2, 0.3)


def hit(i):
    d = 0.18
    s = J(0.85, 1.2)
    return mix(d, bp(noise(0.1), 300 * s, 2500 * s) * dec(0.1, 0.02) * 1.2, thump(0.12, 300 * s, 90, 0.04, 0.01),
               lp(noise(0.15), 600) * dec(0.15, 0.04) * 0.7)


def headshot(i):
    d = 0.4
    s = J(0.95, 1.08)
    t = t_(d)
    ding = (np.sin(2 * np.pi * 2200 * s * t) + 0.5 * np.sin(2 * np.pi * 3300 * s * t)) * dec(d, 0.09)
    return mix(d, crack(0.03, 3000, 0.004) * 1.3, ding * 0.8, bp(noise(0.15), 400, 2500) * dec(0.15, 0.03) * 0.9,
               thump(0.12, 400, 120, 0.04) * 0.6)


def jump(i):
    d = 0.18
    return mix(d, whoosh(0.15, 500 * J(), 1500, 0.7) * dec(0.15, 0.06, 0.01), thump(0.08, 150, 70, 0.03) * 0.4)


def dash():
    d = 0.35
    t = t_(d)
    return mix(d, whoosh(0.3, 3000, 600, 0.9) * np.sin(np.pi * np.clip(t[:N(0.3)] / 0.3, 0, 1)) ** 1.5 * 1.3,
               lp(noise(0.3), 300) * dec(0.3, 0.08) * 0.4)


def slam():
    d = 1.0
    return room(drive(mix(d, crack(0.06, 1000, 0.01) * 1.5, thump(0.8, 120, 28, 0.3, 0.05) * 2.0, lp(noise(0.8), 350) * dec(0.8, 0.25) * 1.3,
                          bp(noise(0.3), 500, 3000) * dec(0.3, 0.05)), 2.0), 0.8, 0.2)


def land(i):
    d = 0.3
    return mix(d, lp(noise(0.25), 500 * J()) * dec(0.25, 0.04) * 1.2, thump(0.2, 110, 50, 0.06) * 0.9, click(1500) * 0.3)


def footstep(i):
    d = 0.14
    s = J(0.8, 1.25)
    return mix(d, bp(noise(0.1), 150 * s, 1400 * s) * dec(0.1, 0.018), thump(0.08, 140 * s, 70, 0.02) * 0.5,
               click(2500 * s, 0.004) * 0.25)


def hurt(i):
    d = 0.45
    s = J()
    t = t_(d)
    grunt = np.sign(np.sin(2 * np.pi * np.cumsum(np.linspace(170 * s, 90 * s, N(d))) / SR)) * dec(d, 0.12, 0.005)
    return mix(d, lp(grunt, 1200) * 0.8, thump(0.3, 220, 60, 0.08) * 1.2, bp(noise(0.2), 300, 3000) * dec(0.2, 0.04),
               lp(noise(d), 200) * dec(d, 0.15) * 0.8)


def heal():
    d = 0.35
    return mix(d, lin_sweep(0.3, 600, 1400) * dec(0.3, 0.1, 0.01) * 0.7, lin_sweep(0.3, 900, 2100) * dec(0.3, 0.08, 0.02) * 0.4,
               bp(noise(0.2), 400, 1500) * dec(0.2, 0.05) * 0.4)


def low_health():
    d = 0.9
    t = t_(d)
    beat = lambda: thump(0.25, 90, 45, 0.08) * 1.0 + lp(noise(0.25), 150) * dec(0.25, 0.05) * 0.5
    return mix(d, beat(), at(beat() * 0.7, 0.22, d))


# ---------------------------------------------------------------- enemies
def enemy_die(i):
    d = 0.9
    s = J(0.85, 1.15)
    t = t_(d)
    squelch = bp(noise(0.5), 200 * s, 1200 * s) * dec(0.5, 0.12) * (1 + 0.6 * np.sin(2 * np.pi * 35 * t[:N(0.5)]))
    groan = np.sign(np.sin(2 * np.pi * np.cumsum(np.linspace(140 * s, 60, N(0.6))) / SR)) * dec(0.6, 0.2)
    return room(mix(d, crack(0.03, 1500, 0.006), squelch * 1.4, lp(groan, 800) * 0.5, thump(0.4, 200, 40, 0.12) * 1.2,
                    at(lp(noise(0.3), 600) * dec(0.3, 0.05), 0.25, d) * 0.6), 0.6, 0.15)


def enemy_shoot(i):
    d = 0.45
    s = J()
    return mix(d, lin_sweep(0.35, 750 * s, 140) * dec(0.35, 0.12) * 0.9, bp(noise(0.3), 300, 1500) * dec(0.3, 0.06) * 0.8,
               thump(0.2, 250, 80, 0.06) * 0.6)


def drone_shoot(i):
    d = 0.22
    s = J(0.92, 1.1)
    return mix(d, lin_sweep(0.18, 2200 * s, 700) * dec(0.18, 0.05) * 0.9, crack(0.03, 4000, 0.004) * 0.6,
               np.sign(lin_sweep(0.15, 900 * s, 400)) * dec(0.15, 0.03) * 0.25)


def windup():
    d = 0.6
    t = t_(d)
    return mix(d, lin_sweep(0.55, 180, 700) * (t[:N(0.55)] / 0.55) ** 2 * 0.7, bp(noise(0.55), 1000, 4000) * (t[:N(0.55)] / 0.55) ** 2 * 0.4)


def brute_slam():
    d = 1.6
    return room(drive(mix(d, thump(1.2, 80, 20, 0.5, 0.06) * 2.5, crack(0.08, 600, 0.02) * 1.5,
                          lp(noise(1.4), 250) * dec(1.4, 0.45) * 1.8, bp(noise(0.6), 400, 2500) * dec(0.6, 0.1)), 2.5), 1.2, 0.25)


def brute_swing():
    d = 0.6
    t = t_(0.5)
    return mix(d, whoosh(0.5, 300, 1400, 0.9) * np.sin(np.pi * t / 0.5) ** 2 * 1.4, lp(noise(0.5), 200) * np.sin(np.pi * t / 0.5) ** 3 * 0.8)


def brute_roar():
    d = 1.5
    t = t_(d)
    f = 70 + 25 * np.sin(2 * np.pi * 3 * t) + 40 * np.exp(-t / 0.4)
    base = np.sign(np.sin(2 * np.pi * np.cumsum(f) / SR)) * 0.5 + np.sin(2 * np.pi * np.cumsum(f * 2) / SR) * 0.4
    growl = base * (1 + 0.5 * rng.uniform(-1, 1, N(d)))
    y = sum(bp(growl, fc * 0.85, fc * 1.15) * g for fc, g in ((500, 1.0), (900, 0.7), (2300, 0.3)))
    return room(drive(y * dec(d, 0.8, 0.05) * 2.0, 2.0), 0.8, 0.3)


def drone_hum():
    d = 1.0  # loop-friendly
    t = t_(d)
    x = np.sin(2 * np.pi * 120 * t) + 0.5 * np.sin(2 * np.pi * 240 * t) + 0.25 * np.sign(np.sin(2 * np.pi * 60 * t))
    x *= 1 + 0.3 * np.sin(2 * np.pi * 30 * t)
    return lp(x, 1500) * 0.6


def enemy_alert():
    d = 0.5
    t = t_(d)
    return mix(d, (np.sin(2 * np.pi * 880 * t) * ((t % 0.12) < 0.07)) * dec(d, 0.25) * 0.5, bp(noise(0.3), 500, 2000) * dec(0.3, 0.08) * 0.5,
               lin_sweep(0.4, 300, 150) * dec(0.4, 0.15) * 0.5)


def spawn():
    d = 0.7
    t = t_(0.6)
    rev = whoosh(0.6, 200, 3000, 0.6) * (t / 0.6) ** 2
    return mix(d, rev * 1.2, at(S(thump(0.2, 200, 60, 0.05), crack(0.03, 1500, 0.005)), 0.58, d))


# ---------------------------------------------------------------- world / round / ui
def door():
    d = 1.3
    t = t_(1.0)
    grind = bp(noise(1.0), 80, 400) * (0.6 + 0.4 * np.sin(2 * np.pi * 9 * t))
    return mix(d, grind * dec(1.0, 0.6, 0.05), at(S(thump(0.4, 90, 35, 0.15) * 1.5, crack(0.05, 800, 0.01)), 0.9, d))


def wave_snd():
    d = 1.2
    t = t_(d)
    horn = sum(np.sign(np.sin(2 * np.pi * f * t)) * g for f, g in ((110, 1), (164.8, 0.7), (220, 0.5)))
    return room(lp(horn, 1800) * dec(d, 0.5, 0.05) * (0.7 + 0.3 * np.sin(2 * np.pi * 5 * t)), 0.8, 0.3)


def round_start():
    d = 1.6
    t = t_(d)
    stab = sum(np.sign(np.sin(2 * np.pi * f * t)) * g for f, g in ((82.4, 1), (123.5, 0.7), (164.8, 0.5), (116.5, 0.4)))
    return room(drive(mix(d, lp(stab, 2000) * dec(d, 0.45, 0.01), thump(0.8, 120, 30, 0.3) * 1.5, crack(0.05, 1200, 0.01)), 2.0), 1.2, 0.3)


def round_clear():
    d = 1.6
    t = t_(d)
    out = np.zeros(N(d))
    for k, f in enumerate((329.6, 392.0, 493.9, 659.3)):
        out += at(np.sin(2 * np.pi * f * t_(1.2)) * dec(1.2, 0.35, 0.01) + 0.3 * np.sin(2 * np.pi * f * 2 * t_(1.2)) * dec(1.2, 0.2), 0.08 * k, d)
    return room(out, 1.0, 0.3)


def clear():
    d = 2.0
    t = t_(d)
    chord = sum(np.sin(2 * np.pi * f * t) + 0.3 * np.sin(2 * np.pi * f * 2 * t) for f in (164.8, 246.9, 329.6, 415.3))
    return room(mix(d, chord * dec(d, 0.6, 0.02), thump(0.6, 140, 40, 0.2)), 1.2, 0.35)


def portal_open():
    d = 2.2
    t = t_(d)
    f = 80 + 600 * (t / d)
    swirl = np.sin(2 * np.pi * np.cumsum(f) / SR) * (1 + 0.5 * np.sin(2 * np.pi * 7 * t))
    return room(mix(d, swirl * np.sin(np.pi * t / d) * 0.7, whoosh(d, 200, 4000, 0.5) * np.sin(np.pi * t / d) * 1.2,
                    at(thump(0.6, 160, 40, 0.2) * 1.4, 1.6, d)), 1.5, 0.4)


def portal_enter():
    d = 1.5
    t = t_(d)
    return room(mix(d, whoosh(1.2, 4000, 200, 0.6) * dec(1.2, 0.5, 0.02) * 1.4, lin_sweep(1.0, 1500, 60) * dec(1.0, 0.4) * 0.8,
                    thump(0.8, 100, 25, 0.35) * 1.2), 1.2, 0.4)


def run_over():
    d = 2.5
    t = t_(d)
    toll = sum(np.sin(2 * np.pi * f * t + 1.5 * np.sin(2 * np.pi * f * 3.5 * t) * dec(d, 0.3)) * g for f, g in ((82.4, 1), (98.0, 0.6), (116.5, 0.5)))
    return room(mix(d, toll * dec(d, 0.9, 0.01), thump(1.5, 70, 22, 0.6) * 1.5), 1.5, 0.35)


def upgrade_appear():
    d = 1.2
    t = t_(d)
    out = np.zeros(N(d))
    for k, f in enumerate((523.3, 659.3, 784.0, 1046.5)):
        out += at(np.sin(2 * np.pi * f * t_(0.8) + 2 * np.sin(2 * np.pi * f * 2 * t_(0.8)) * dec(0.8, 0.1)) * dec(0.8, 0.3, 0.005), 0.07 * k, d)
    return room(mix(d, out * 0.6, whoosh(0.6, 300, 3000, 0.5) * dec(0.6, 0.3, 0.1) * 0.5), 1.0, 0.35)


def upgrade_pick():
    d = 1.0
    t = t_(d)
    chord = sum(np.sin(2 * np.pi * f * t) for f in (261.6, 392.0, 523.3, 784.0))
    return room(mix(d, chord * dec(d, 0.35, 0.005) * 0.6, crack(0.04, 2500, 0.006), thump(0.4, 200, 70, 0.1) * 0.8,
                    lin_sweep(0.3, 800, 2400) * dec(0.3, 0.1) * 0.3), 1.0, 0.3)


def ui_hover():
    d = 0.06
    return mix(d, np.sin(2 * np.pi * 1800 * t_(d)) * dec(d, 0.015), click(5000) * 0.3)


def ui_click():
    d = 0.12
    return mix(d, click(3000, 0.008) * 1.2, np.sin(2 * np.pi * 900 * t_(0.08)) * dec(0.08, 0.02) * 0.6, thump(0.08, 200, 90, 0.02) * 0.4)


def ui_confirm():
    d = 0.4
    t = t_(0.25)
    return mix(d, np.sin(2 * np.pi * 660 * t) * dec(0.25, 0.08), at(np.sin(2 * np.pi * 990 * t) * dec(0.25, 0.1), 0.07, d), click(3000) * 0.5)


def ui_back():
    d = 0.3
    t = t_(0.2)
    return mix(d, np.sin(2 * np.pi * 700 * t) * dec(0.2, 0.06), at(np.sin(2 * np.pi * 470 * t) * dec(0.2, 0.08), 0.06, d), click(2000) * 0.4)


def swap():
    d = 0.3
    return mix(d, bp(noise(0.12), 700, 3500) * dec(0.12, 0.03) * 0.8, at(S(metal(0.12, [2100, 3300], 0.03) * 0.5, click(2500)), 0.09, d))


# ---------------------------------------------------------------- build
def main():
    os.makedirs(OUT, exist_ok=True)
    # remove previous generated wavs (keep .import files regenerated by Godot)
    for f in os.listdir(OUT):
        if f.endswith(".wav") or f.endswith(".wav.import"):
            os.remove(os.path.join(OUT, f))
    variants("shoot", shoot, 3, P_WEAPON)
    save("charge_shot", charge_shot(), P_BIG)
    save("charge_ready", charge_ready(), P_UI)
    save("revolver_spin", revolver_spin(), P_IMPACT)
    variants("shotgun", shotgun, 3, P_BIG)
    save("shotgun_pump", shotgun_pump(), P_IMPACT)
    variants("nailgun_fire", nailgun_fire, 3, P_IMPACT)
    variants("nail_hit", nail_hit, 3, P_MOVE)
    save("nailgun_alt", nailgun_alt(), P_IMPACT)
    save("rail_charge", rail_charge(), P_IMPACT)
    save("rail_fire", rail_fire(), P_BIG)
    save("rocket_fire", rocket_fire(), P_BIG)
    save("rocket_alt", rocket_alt(), P_UI)
    save("coin_toss", coin_toss(), P_MOVE)
    save("coin_hit", coin_hit(), P_WEAPON)
    save("core_throw", core_throw(), P_MOVE)
    variants("explosion", explosion, 2, P_BIG)
    variants("punch", punch, 2, P_IMPACT)
    save("parry", parry(), P_BIG)
    variants("hit", hit, 3, P_IMPACT)
    variants("headshot", headshot, 2, P_IMPACT)
    variants("jump", jump, 2, P_MOVE)
    save("dash", dash(), P_IMPACT)
    save("slam", slam(), P_BIG)
    variants("land", land, 2, P_MOVE)
    variants("footstep", footstep, 4, P_MOVE)
    variants("hurt", hurt, 2, P_ENEMY)
    save("heal", heal(), P_UI)
    save("low_health", low_health(), P_IMPACT)
    variants("enemy_die", enemy_die, 3, P_ENEMY)
    variants("enemy_shoot", enemy_shoot, 2, P_ENEMY)
    variants("drone_shoot", drone_shoot, 2, P_IMPACT)
    save("windup", windup(), P_IMPACT)
    save("brute_slam", brute_slam(), P_BIG)
    save("brute_swing", brute_swing(), P_ENEMY)
    save("brute_roar", brute_roar(), P_ENEMY)
    save("drone_hum", drone_hum(), P_MOVE)
    save("enemy_alert", enemy_alert(), P_IMPACT)
    save("spawn", spawn(), P_IMPACT)
    save("door", door(), P_ENEMY)
    save("wave", wave_snd(), P_ENEMY)
    save("round_start", round_start(), P_ENEMY)
    save("round_clear", round_clear(), P_IMPACT)
    save("clear", clear(), P_IMPACT)
    save("portal_open", portal_open(), P_ENEMY)
    save("portal_enter", portal_enter(), P_ENEMY)
    save("run_over", run_over(), P_ENEMY)
    save("upgrade_appear", upgrade_appear(), P_UI)
    save("upgrade_pick", upgrade_pick(), P_IMPACT)
    save("ui_hover", ui_hover(), 0.3)
    save("ui_click", ui_click(), P_UI)
    save("ui_confirm", ui_confirm(), P_UI)
    save("ui_back", ui_back(), P_UI)
    save("swap", swap(), P_MOVE)
    print(f"ok: {COUNT} files")


if __name__ == "__main__":
    main()
