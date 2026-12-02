"""Megakill 0.3.0 sounds -> audio/<name>.wav / <name>_<k>.wav (adds files, never deletes).

Covers the 0.3.0 contract list: grappling hook, Knuckleblaster arm, projectile boost, coin punch,
new weapon variants, freshness / warnings / UI, bosses, arena shift, shop, high score, gore, slow-mo,
and the style-rank announcer (announce_d/c/b/a/s).

The announcer is real speech: espeak-ng with the MBROLA "us2" diphone voice (apt: espeak-ng mbrola mbrola-us2)
speaks DRAB / CRUEL / BLOODY / ATROCIOUS / SAVAGE, then it is pitched down, doubled with a sub-octave,
driven, band-limited and given a hall tail. If espeak-ng is missing those 5 files are skipped (existing ones kept).

    python3 tools/gen_sfx_03.py
"""
import os
import shutil
import subprocess
import sys
import tempfile
import wave

import numpy as np
from scipy.signal import resample_poly

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_sfx as G  # noqa: E402
from gen_sfx import (N, t_, noise, lp, hp, bp, dec, pad, mix, S, at, sweep_sine, lin_sweep, thump, crack,  # noqa: E402
                     click, metal, whoosh, tail, room, drive, save, variants,
                     P_WEAPON, P_BIG, P_IMPACT, P_MOVE, P_UI, P_ENEMY)
from gen_enemy_sfx import voice, osc_saw, osc_sin, osc_pulse, adsr, curve, chime, clank, servo, hiss  # noqa: E402

SR = G.SR
rng = np.random.default_rng(303)


def J(a=0.9, b=1.1):
    return rng.uniform(a, b)


def chain(d, rate=28.0, start=0.0, f=3200, decay_rate=None):
    """Rattling chain links: a train of small metallic clicks."""
    out = np.zeros(N(d))
    tt = start
    while tt < d:
        r = rate * (1.0 if decay_rate is None else max(0.2, 1.0 - decay_rate * tt))
        out += at(metal(0.03, [f * J(0.8, 1.2), f * 1.7 * J()], tau=0.008, index=1.0) * J(0.4, 1.0), tt, d)
        tt += 1.0 / r * J(0.7, 1.3)
    return out


def ring(d, freqs, tau=0.3):
    tt = t_(d)
    return sum(np.sin(2 * np.pi * f * tt) / (1 + i * 0.7) for i, f in enumerate(freqs)) * dec(d, tau)


def zap(d, f=120, fc=3000):
    """Electric crackle: square buzz with random gating."""
    s = osc_pulse(np.full(N(d), f * J()), 0.15) * 0.6 + bp(noise(d), fc * 0.5, fc * 2)
    gate = (lp(rng.uniform(-1, 1, N(d)), 60) > -0.02).astype(float)
    return s * gate


def wet_splat(d=0.35, f=400):
    return S(lp(noise(d), 1200 * J()) * dec(d, 0.05) * 1.2, bp(noise(d), f, f * 4) * dec(d, 0.02),
             thump(0.2, 140 * J(), 50, 0.05) * 0.6, at(bp(noise(0.15), 600, 2500) * dec(0.15, 0.03) * 0.4, 0.04, d))


# ---------------------------------------------------------------- arms / movement
def grapple_fire():
    d = 0.55
    return mix(d, crack(0.03, 2500, 0.006) * 1.2, thump(0.12, 300, 120, 0.03) * 0.7,
               whoosh(0.4, 900, 3500, 0.6) * dec(0.4, 0.2) * 0.6, chain(0.45, 40, 0.02, 3400) * 0.5)


def grapple_hit():
    d = 0.45
    return room(mix(d, clank(0.4, 520), thump(0.25, 200, 70, 0.07) * 1.1, crack(0.03, 1800) * 0.8), 0.5, 0.15)


def grapple_pull():
    d = 0.7
    return mix(d, whoosh(0.7, 500, 2200, 0.7) * adsr(0.7, 0.05, 0.2) * 0.8,
               chain(0.6, 55, 0.0, 2600) * 0.45, servo(0.6, 180, 520) * 0.35)


def grapple_miss():
    d = 0.6
    return mix(d, chain(0.6, 45, 0.0, 3000, decay_rate=1.4) * 0.7, whoosh(0.4, 2500, 700, 0.6) * dec(0.4, 0.2) * 0.4,
               at(clank(0.2, 900) * 0.5, 0.45, d))


def knuckle_punch(i):
    d = 0.7
    s = J(0.9, 1.1)
    return room(drive(mix(d, whoosh(0.1, 1200, 400, 0.8) * dec(0.1, 0.06) * 0.6,
                          at(mix(0.6, thump(0.5, 140 * s, 35, 0.14, 0.02) * 2.0, crack(0.05, 1200, 0.01) * 1.4,
                                 bp(noise(0.2), 200, 1800) * dec(0.2, 0.04) * 1.2, clank(0.4, 260 * s) * 0.6), 0.04, d)), 2.2), 0.6, 0.2)


def knuckle_blast():
    d = 1.4
    return room(drive(mix(d, crack(0.08, 900, 0.015) * 2.0, thump(1.0, 110, 28, 0.35, 0.05) * 2.3,
                          lp(noise(1.0), 400) * dec(1.0, 0.3) * 1.4, whoosh(0.6, 300, 3000, 0.8) * dec(0.6, 0.25) * 0.8,
                          bp(noise(0.3), 800, 4000) * dec(0.3, 0.06)), 2.4), 1.0, 0.25)


def arm_switch():
    d = 0.35
    return mix(d, click(2200) * 1.2, at(clank(0.25, 640) * 0.7, 0.05, d), servo(0.2, 300, 700) * 0.4,
               at(click(3200) * 0.8, 0.18, d))


def boost_punch():
    d = 0.9
    return room(drive(mix(d, crack(0.05, 2200, 0.007) * 2.0, thump(0.5, 260, 50, 0.12) * 1.8,
                          noise(0.25) * dec(0.25, 0.05) * 1.2, lin_sweep(0.35, 900, 4500) * dec(0.35, 0.12) * 0.5,
                          ring(0.8, [2300, 3450, 5100], 0.18) * 0.4), 2.0), 0.8, 0.2)


def coin_punch():
    d = 0.9
    return room(mix(d, thump(0.2, 200, 70, 0.05) * 1.0, bp(noise(0.08), 400, 2000) * dec(0.08, 0.02),
                    at(ring(0.8, [1900, 2850, 4100, 5600], 0.3) * 0.9, 0.02, d), lin_sweep(0.3, 2500, 7000) * dec(0.3, 0.1) * 0.25), 0.8, 0.25)


# ---------------------------------------------------------------- weapon variants
def sharpshooter_fire():
    d = 1.0
    return room(drive(mix(d, crack(0.04, 3000, 0.006) * 1.8, thump(0.3, 220, 60, 0.08) * 1.3,
                          zap(0.35, 140, 4000) * dec(0.35, 0.1) * 0.8, ring(0.9, [1500, 2240, 3360], 0.25) * 0.5,
                          lin_sweep(0.5, 5000, 800) * dec(0.5, 0.15) * 0.35), 1.8), 0.9, 0.25)


def ricochet(i):
    d = 0.55
    f0 = 3200 * J(0.8, 1.25)
    return mix(d, click(4000) * 0.8, osc_sin(curve(d, [(0, f0), (1, f0 * 0.55)])) * dec(d, 0.15) * 0.9,
               bp(noise(d), 3000, 8000) * dec(d, 0.05) * 0.3)


def sawblade_fire():
    d = 0.6
    whine = osc_saw(curve(d, [(0, 900), (0.3, 1500), (1, 1300)])) * 0.5
    return mix(d, crack(0.03, 2000) * 1.2, thump(0.2, 200, 80, 0.05) * 0.9, bp(whine, 600, 5000) * adsr(d, 0.01, 0.3),
               metal(0.4, [1700, 2900], 0.1, 2.0) * 0.4)


def sawblade_hit(i):
    d = 0.5
    grind = bp(osc_saw(np.full(N(d), 210 * J()) * (1 + 0.1 * np.sin(2 * np.pi * 30 * t_(d)))), 400, 5000)
    return mix(d, grind * adsr(d, 0.005, 0.25) * 0.7, wet_splat(0.3, 500) * 0.8, metal(0.3, [2400 * J(), 3700], 0.06, 2.5) * 0.4)


def nail_overheat():
    d = 1.2
    return mix(d, hiss(1.2, 2000, 9000) * curve(d, [(0, 0.2), (0.3, 1), (1, 0)]) * 0.8,
               osc_sin(curve(d, [(0, 700), (1, 2600)])) * adsr(d, 0.05, 0.3) * 0.35,
               bubbles_lite(1.0) * 0.4)


def bubbles_lite(d):
    out = np.zeros(N(d))
    for _ in range(16):
        st = rng.uniform(0, d * 0.9)
        dd = rng.uniform(0.02, 0.05)
        out += at(sweep_sine(dd, 1500 * J(), 3000, 0.02) * dec(dd, dd * 0.3), st, d) * rng.uniform(0.3, 1)
    return out


def rail_drill():
    d = 1.4
    f = curve(d, [(0, 120), (0.15, 420), (1, 380)])
    drill = bp(osc_saw(f) + 0.5 * osc_saw(f * 2.01), 300, 6000) * (0.7 + 0.3 * np.sin(2 * np.pi * 37 * t_(d)))
    return mix(d, crack(0.05, 1500) * 1.2, drill * adsr(d, 0.05, 0.3) * 0.8, bp(noise(d), 1500, 7000) * adsr(d, 0.1, 0.3) * 0.3)


def rail_electric():
    d = 1.1
    return room(drive(mix(d, crack(0.05, 3000, 0.008) * 1.8, thump(0.5, 180, 40, 0.12) * 1.4,
                          zap(0.9, 90, 3500) * dec(0.9, 0.3), lin_sweep(0.6, 6000, 300) * dec(0.6, 0.2) * 0.4), 2.0), 0.9, 0.2)


def cannonball_fire():
    d = 1.2
    return room(drive(mix(d, crack(0.08, 600, 0.015) * 1.6, thump(0.9, 80, 25, 0.3, 0.05) * 2.5,
                          lp(noise(0.6), 500) * dec(0.6, 0.15) * 1.2, at(osc_sin(curve(0.6, [(0, 1800), (1, 1100)])) * dec(0.6, 0.3) * 0.25, 0.1, d)), 2.2), 1.0, 0.25)


def napalm_spray():
    d = 1.0
    roar = lp(noise(d), 1400) * (0.7 + 0.3 * lp(rng.uniform(-1, 1, N(d)), 12) * 6)
    return mix(d, hiss(1.0, 1500, 7000) * adsr(d, 0.03, 0.3) * 0.6, roar * adsr(d, 0.05, 0.3), thump(0.25, 150, 60, 0.06) * 0.6,
               bubbles_lite(1.0) * 0.25)


def weapon_variant_swap():
    d = 0.35
    return mix(d, click(2600) * 1.0, at(clank(0.2, 820) * 0.6, 0.06, d), at(ring(0.2, [1320, 1980], 0.05) * 0.4, 0.15, d))


def freshness_stale():
    d = 0.45
    return mix(d, osc_pulse(curve(d, [(0, 440), (1, 220)]), 0.4) * dec(d, 0.15) * 0.5, lp(noise(0.1), 800) * dec(0.1, 0.03) * 0.3)


# ---------------------------------------------------------------- warnings / UI
def damage_warning():
    d = 0.3
    return mix(d, osc_pulse(np.full(N(d), 880.0), 0.5) * adsr(d, 0.005, 0.05) * 0.4,
               at(osc_pulse(np.full(N(0.12), 660.0), 0.5) * adsr(0.12, 0.005, 0.04) * 0.4, 0.15, d))


def offscreen_warning():
    d = 0.35
    return mix(d, ring(0.15, [1760, 2640], 0.04), at(ring(0.15, [2350, 3520], 0.04), 0.12, d))


def shop_open():
    d = 1.0
    return room(mix(d, *[at(ring(0.6, [f, f * 2], 0.2) * 0.6, k * 0.08, d) for k, f in enumerate([523, 659, 784, 1047])],
                    clank(0.3, 400) * 0.3), 0.8, 0.3)


def shop_buy():
    d = 0.8
    return room(mix(d, click(3000), at(ring(0.6, [1568, 2350, 3136], 0.18), 0.02, d), at(ring(0.5, [2093, 3136], 0.15) * 0.8, 0.12, d),
                    bp(noise(0.3), 4000, 9000) * dec(0.3, 0.08) * 0.3), 0.6, 0.25)


def shop_deny():
    d = 0.4
    return mix(d, osc_saw(np.full(N(d), 110.0)) * adsr(d, 0.005, 0.08) * 0.5, osc_saw(np.full(N(d), 116.5)) * adsr(d, 0.005, 0.08) * 0.5)


def highscore():
    d = 2.2
    notes = [523, 659, 784, 1047, 1319]
    return room(mix(d, *[at(ring(1.2, [f, f * 1.5, f * 2], 0.4) * 0.5, k * 0.12, d) for k, f in enumerate(notes)],
                    thump(0.5, 200, 60, 0.15) * 0.8, crack(0.04, 2000) * 0.5), 1.4, 0.35)


def daily_start():
    d = 2.0
    return room(mix(d, chime(2.0, 392, 0.9) * 0.8, at(chime(1.6, 587, 0.7) * 0.5, 0.25, d), thump(1.0, 90, 30, 0.4) * 1.2,
                    sweep_sine(1.5, 60, 200, 0.8) * adsr(1.5, 0.3, 0.5) * 0.4), 1.6, 0.4)


def practice_spawn():
    d = 0.4
    return mix(d, zap(0.15, 200, 3000) * dec(0.15, 0.05) * 0.6, lin_sweep(0.3, 300, 1800) * dec(0.3, 0.1) * 0.5, click(2500))


# ---------------------------------------------------------------- bosses
def boss_intro():
    d = 4.0
    riser = whoosh(3.0, 200, 4000, 0.8) * curve(3.0, [(0, 0), (0.9, 1), (1, 0.2)]) * 0.8
    drone = osc_saw(curve(3.0, [(0, 36), (1, 48)])) + osc_saw(curve(3.0, [(0, 36.3), (1, 48.4)]))
    hitd = 1.0
    hit = drive(S(thump(hitd, 90, 25, 0.4, 0.05) * 2.5, crack(0.1, 600, 0.02) * 2.0, lp(noise(hitd), 600) * dec(hitd, 0.3) * 1.5), 2.5)
    return room(mix(d, riser, lp(drone, 400) * curve(3.0, [(0, 0), (1, 1)]) * 0.6, at(hit, 3.0, d)), 2.0, 0.35)


def boss_roar():
    d = 2.2
    f0 = curve(d, [(0, 55), (0.15, 85), (0.7, 70), (1, 40)])
    v = voice(d, f0, ("a", "o", "u"), scale=0.65, growl=0.9, growl_rate=38, breath=0.4, sub=0.8, rasp=0.6)
    return room(drive(S(v * adsr(d, 0.08, 0.5), lp(noise(d), 300) * adsr(d, 0.1, 0.5) * 0.4), 3.0), 1.5, 0.3)


def boss_phase():
    d = 2.5
    return room(drive(mix(d, thump(1.2, 70, 25, 0.5) * 2.0, crack(0.1, 800, 0.02) * 1.5,
                          *[at(ring(1.5, [f, f * 1.5], 0.6) * 0.5, k * 0.05, d) for k, f in enumerate([147, 156, 208])],
                          lin_sweep(2.0, 2000, 80) * adsr(2.0, 0.05, 0.6) * 0.3), 2.0), 1.8, 0.35)


def boss_death():
    d = 4.5
    roar = voice(2.5, curve(2.5, [(0, 90), (1, 30)]), ("a", "o", "u"), scale=0.6, growl=1.0, breath=0.5, sub=0.8, rasp=0.7) * adsr(2.5, 0.02, 1.0)
    booms = [at(G.explosion(1) * 0.8, k * 0.6, d) for k in range(3)]
    return room(drive(mix(d, roar * 0.8, *booms, lp(noise(d), 200) * dec(d, 1.5) * 1.0), 2.0), 2.5, 0.35)


def boss_laser():
    d = 1.8
    f = curve(d, [(0, 80), (0.4, 320), (1, 300)])
    beam = osc_saw(f) + osc_saw(f * 1.5) * 0.6 + osc_pulse(f * 2.0, 0.25) * 0.4
    return mix(d, bp(beam, 150, 6000) * curve(d, [(0, 0), (0.35, 0.6), (0.4, 1), (1, 0.9)]),
               zap(d, 60, 5000) * curve(d, [(0, 0), (0.4, 0), (0.42, 0.5), (1, 0.4)]) * 0.5,
               at(crack(0.08, 1500) * 1.2, 0.7, d))


def boss_slam():
    d = 1.6
    return room(drive(mix(d, crack(0.1, 500, 0.02) * 2.0, thump(1.3, 70, 20, 0.5, 0.05) * 3.0, lp(noise(1.2), 250) * dec(1.2, 0.4) * 1.8,
                          bp(noise(0.4), 400, 2500) * dec(0.4, 0.08) * 1.0), 2.6), 1.4, 0.25)


# ---------------------------------------------------------------- world / feel
def arena_shift():
    d = 2.4
    grind = bp(noise(d), 80, 600) * (0.6 + 0.4 * lp(rng.uniform(-1, 1, N(d)), 6) * 8)
    return room(mix(d, grind * adsr(d, 0.3, 0.6) * 1.2, sweep_sine(d, 45, 38, 1.0) * adsr(d, 0.3, 0.6) * 0.8,
                    *[at(clank(0.4, 180 * J()) * 0.35, rng.uniform(0.1, 2.0), d) for _ in range(5)],
                    at(thump(0.6, 90, 30, 0.25) * 1.0, 2.0, d)), 1.5, 0.3)


def limb_tear(i):
    d = 0.5
    rip = bp(noise(0.25), 500 * J(), 3500) * (0.5 + 0.5 * (lp(rng.uniform(-1, 1, N(0.25)), 90) > 0))
    return mix(d, rip * dec(0.25, 0.08) * 1.2, at(wet_splat(0.4, 350), 0.05, d), click(1200) * 0.4)


def blood_splat(i):
    return wet_splat(0.4, 300 * J())


def slowmo_in():
    d = 0.9
    return room(mix(d, whoosh(0.9, 3000, 200, 0.7) * adsr(d, 0.02, 0.4) * 0.9, sweep_sine(d, 400, 60, 0.3) * dec(d, 0.5) * 0.7,
                    thump(0.5, 120, 40, 0.2) * 0.8), 1.2, 0.35)


def slowmo_out():
    d = 0.6
    return mix(d, whoosh(0.6, 200, 3000, 0.7) * adsr(d, 0.05, 0.2) * 0.9, sweep_sine(d, 80, 500, 0.3) * dec(d, 0.3) * 0.5)


# ---------------------------------------------------------------- announcer (real TTS)
RANK_WORDS = {"d": "Drab", "c": "Cruel", "b": "Bloody", "a": "Atrocious", "s": "Savage"}


def tts(text, voice_name="mb-us2", speed=100, pitch=25):
    exe = shutil.which("espeak-ng") or shutil.which("espeak")
    if not exe:
        return None
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        path = f.name
    try:
        r = subprocess.run([exe, "-v", voice_name, "-s", str(speed), "-p", str(pitch), "-a", "190", "-w", path, text + "!"],
                           capture_output=True)
        if r.returncode != 0 or os.path.getsize(path) < 2000:
            r = subprocess.run([exe, "-v", "en-us+m3", "-s", str(speed), "-p", "20", "-a", "190", "-w", path, text + "!"],
                               capture_output=True)
        with wave.open(path, "rb") as w:
            sr = w.getframerate()
            x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(float) / 32768.0
    finally:
        os.remove(path)
    # trim silence
    idx = np.where(np.abs(x) > 0.02)[0]
    if len(idx):
        x = x[max(0, idx[0] - 200): idx[-1] + 400]
    # resample to 44.1k while pitching DOWN ~3 semitones (plays back slower/deeper)
    up, down = 441, int(round(sr / 100 * 1.19))
    return resample_poly(x, up, down)


def announcer(word):
    x = tts(word)
    if x is None:
        return None
    x = x / (np.max(np.abs(x)) + 1e-9)
    n = len(x)
    d = n / SR + 0.9
    x = pad(x, d)
    # sub-octave double (deep demonic layer), kept low so the words stay intelligible
    sub = pad(lp(resample_poly(x, 2, 1), 900), d) * 0.3
    body = hp(x, 80) + sub
    body = drive(body * 1.3, 1.3)            # light grit only
    body = body + bp(x, 1800, 5000) * 0.25   # presence so consonants survive
    body = lp(body, 7000)
    impact = S(thump(0.5, 110, 35, 0.15) * 0.5, crack(0.03, 1500) * 0.2)
    wet = room(body, 0.9, 0.22, 4000)
    return mix(d, wet, impact)


def main():
    variants("knuckle_punch", knuckle_punch, 2, P_BIG)
    save("knuckle_blast", knuckle_blast(), P_BIG)
    save("grapple_fire", grapple_fire(), P_IMPACT)
    save("grapple_hit", grapple_hit(), P_IMPACT)
    save("grapple_pull", grapple_pull(), P_MOVE)
    save("grapple_miss", grapple_miss(), P_MOVE)
    save("arm_switch", arm_switch(), P_UI)
    save("boost_punch", boost_punch(), P_BIG)
    save("coin_punch", coin_punch(), P_WEAPON)
    save("sharpshooter_fire", sharpshooter_fire(), P_WEAPON)
    variants("ricochet", ricochet, 3, P_IMPACT)
    save("sawblade_fire", sawblade_fire(), P_WEAPON)
    variants("sawblade_hit", sawblade_hit, 2, P_IMPACT)
    save("nail_overheat", nail_overheat(), P_IMPACT)
    save("rail_drill", rail_drill(), P_WEAPON)
    save("rail_electric", rail_electric(), P_BIG)
    save("cannonball_fire", cannonball_fire(), P_BIG)
    save("napalm_spray", napalm_spray(), P_IMPACT)
    save("weapon_variant_swap", weapon_variant_swap(), P_UI)
    save("freshness_stale", freshness_stale(), P_UI)
    save("damage_warning", damage_warning(), P_UI)
    save("offscreen_warning", offscreen_warning(), P_UI)
    save("boss_intro", boss_intro(), P_BIG)
    save("boss_roar", boss_roar(), P_ENEMY)
    save("boss_phase", boss_phase(), P_BIG)
    save("boss_death", boss_death(), P_BIG)
    save("boss_laser", boss_laser(), P_ENEMY)
    save("boss_slam", boss_slam(), P_BIG)
    save("arena_shift", arena_shift(), P_ENEMY)
    save("shop_open", shop_open(), P_UI)
    save("shop_buy", shop_buy(), P_UI)
    save("shop_deny", shop_deny(), P_UI)
    save("highscore", highscore(), P_IMPACT)
    save("daily_start", daily_start(), P_IMPACT)
    save("practice_spawn", practice_spawn(), P_UI)
    variants("limb_tear", limb_tear, 3, P_IMPACT)
    variants("blood_splat", blood_splat, 3, P_MOVE)
    save("slowmo_in", slowmo_in(), P_IMPACT)
    save("slowmo_out", slowmo_out(), P_MOVE)
    spoken = 0
    for k, word in RANK_WORDS.items():
        a = announcer(word)
        if a is not None:
            save("announce_" + k, a, P_BIG)
            spoken += 1
    print(f"0.3.0 sfx: {G.COUNT} files ({spoken} spoken announcer lines)")


if __name__ == "__main__":
    main()
