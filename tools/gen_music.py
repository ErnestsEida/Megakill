"""Procedural Doom-style metal soundtrack for Megakill.

Generates audio/music/<track>.ogg (stereo, 44.1 kHz, Ogg Vorbis q5). Loops are seamless: every track is rendered
with a tail that is wrapped back onto the start, so reverb/decays continue across the loop point.

    python3 tools/gen_music.py            # all tracks
    python3 tools/gen_music.py combat_1   # one track

Signal chain overview
  guitar : detuned saw/pulse stack -> pre-EQ (HP 110 Hz, mid push) -> tanh/asym clip x2 -> cab (LP 4.8 kHz, notch, HP 75 Hz)
           palm-mute = fast decay + darker cab;   double-tracked L/R with different detune/timing
  bass   : saw + sub sine, drive, LP 900 Hz
  drums  : kick (pitch swept sine + click), snare (tone + band noise), hats/crash/china (HP noise), toms
  synths : formant "choir", drawbar organ, FM bells / metal hits, square arps, saw lead with vibrato + delay
  master : bus compression (RMS envelope), soft-clip limiter, normalise to -1 dBFS
"""
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve

SR = 44100
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "audio", "music")
rng = np.random.default_rng(1337)


# ============================================================================ DSP helpers
def midi(n):
    return 440.0 * 2.0 ** ((n - 69) / 12.0)


def lp(x, fc, order=2):
    return sosfilt(butter(order, min(fc, SR * 0.45), "low", fs=SR, output="sos"), x)


def hp(x, fc, order=2):
    return sosfilt(butter(order, fc, "high", fs=SR, output="sos"), x)


def bp(x, lo, hi, order=2):
    return sosfilt(butter(order, [lo, min(hi, SR * 0.45)], "band", fs=SR, output="sos"), x)


def peak(x, fc, gain_db, q=1.0):
    """Cheap peaking EQ: add a band-passed copy."""
    bw = fc / q
    band = bp(x, max(20, fc - bw / 2), fc + bw / 2)
    return x + band * (10 ** (gain_db / 20.0) - 1.0)


def saw(f, n, phase=0.0):
    t = np.arange(n) / SR
    return 2.0 * ((f * t + phase) % 1.0) - 1.0


def saw_sweep(freq_arr, phase=0.0):
    ph = np.cumsum(freq_arr) / SR + phase
    return 2.0 * (ph % 1.0) - 1.0


def pulse(f, n, width=0.5, phase=0.0):
    t = np.arange(n) / SR
    return np.where(((f * t + phase) % 1.0) < width, 1.0, -1.0)


def sine(f, n, phase=0.0):
    t = np.arange(n) / SR
    return np.sin(2 * np.pi * f * t + phase)


def adsr(n, a=0.005, d=0.1, s=0.7, r=0.05):
    env = np.ones(n) * s
    na, nd, nr = int(a * SR), int(d * SR), int(r * SR)
    na = min(na, n)
    env[:na] = np.linspace(0, 1, na, endpoint=False) if na > 0 else env[:na]
    nd = min(nd, n - na)
    if nd > 0:
        env[na:na + nd] = np.linspace(1, s, nd, endpoint=False)
    nr = min(nr, n)
    if nr > 0:
        env[-nr:] *= np.linspace(1, 0, nr)
    return env


def expdec(n, tau):
    return np.exp(-np.arange(n) / SR / tau)


def noise(n):
    return rng.uniform(-1, 1, n)


def reverb_ir(seconds=1.8, damp=6000, predelay=0.012, seed=0):
    r = np.random.default_rng(seed)
    n = int(seconds * SR)
    ir = r.uniform(-1, 1, n) * np.exp(-np.arange(n) / SR / (seconds / 5.0))
    ir = lp(ir, damp)
    ir = np.concatenate([np.zeros(int(predelay * SR)), ir])
    return ir / np.sqrt(np.sum(ir ** 2))


IR_ROOM = None
IR_HALL = None


def reverb(x, ir, wet=0.25):
    y = fftconvolve(x, ir)[: len(x)]
    return x * (1 - wet) + y * wet


def delay(x, seconds, feedback=0.35, mix=0.3, taps=5):
    out = x.copy()
    d = int(seconds * SR)
    g = mix
    for k in range(1, taps + 1):
        if d * k >= len(x):
            break
        out[d * k:] += x[: len(x) - d * k] * g
        g *= feedback
    return out


def compress(x, threshold_db=-14.0, ratio=4.0, attack=0.004, release=0.12, makeup_db=0.0):
    """Feed-forward RMS-ish compressor operating on a smoothed envelope (vectorised via filters)."""
    mono = np.abs(x).max(axis=0) if x.ndim == 2 else np.abs(x)
    # envelope follower: fast attack via max of two one-pole smoothers
    env_a = lp(mono, 1.0 / (2 * np.pi * attack), 1)
    env_r = lp(mono, 1.0 / (2 * np.pi * release), 1)
    env = np.maximum(np.maximum(env_a, env_r), 1e-6)
    lvl = 20 * np.log10(env)
    over = np.maximum(0.0, lvl - threshold_db)
    gain_db = -over * (1 - 1 / ratio) + makeup_db
    g = 10 ** (gain_db / 20.0)
    return x * g


def soft_limit(x, ceiling=0.89):
    return np.tanh(x / ceiling) * ceiling


# ============================================================================ instruments
class Track:
    """Stereo track buffer with a loop length and a wrapped tail."""

    def __init__(self, bpm, bars, beats_per_bar=4, tail=4.0):
        self.bpm = bpm
        self.beat = 60.0 / bpm
        self.step = self.beat / 4.0  # 16th note
        self.bar = self.beat * beats_per_bar
        self.loop_len = int(round(bars * self.bar * SR))
        self.n = self.loop_len + int(tail * SR)
        self.buses = {}

    def bus(self, name):
        if name not in self.buses:
            self.buses[name] = np.zeros((2, self.n))
        return self.buses[name]

    def add(self, name, t_sec, sig, pan=0.0, gain=1.0):
        """Add mono (1-d) or stereo (2,n) signal at time t (seconds)."""
        b = self.bus(name)
        i = int(round(t_sec * SR))
        if i >= self.n:
            return
        if i < 0:
            sig = sig[..., -i:]
            i = 0
        if sig.ndim == 1:
            m = min(len(sig), self.n - i)
            l = np.cos((pan + 1) * np.pi / 4)
            r = np.sin((pan + 1) * np.pi / 4)
            b[0, i:i + m] += sig[:m] * gain * l * 1.414
            b[1, i:i + m] += sig[:m] * gain * r * 1.414
        else:
            m = min(sig.shape[1], self.n - i)
            b[:, i:i + m] += sig[:, :m] * gain


def guitar_chord(notes, dur, mute=False, accent=1.0, detune_seed=0, bright=1.0, pick_noise=True):
    """Distorted rhythm guitar. notes = list of midi numbers sounding together."""
    r = np.random.default_rng(detune_seed)
    ring = 0.09 if mute else 0.45
    n = int((dur + ring) * SR)
    x = np.zeros(n)
    for k, m in enumerate(notes):
        f = midi(m)
        for dc in (-7, 0, 6):
            ff = f * 2 ** ((dc + r.uniform(-2, 2)) / 1200.0)
            x += saw(ff, n, r.uniform()) * (0.6 if dc else 1.0)
            x += pulse(ff * 1.0, n, 0.3, r.uniform()) * 0.25
    x /= len(notes) * 2.5
    x = lp(x, 3500)  # tame aliasing before the drive
    if mute:
        env = expdec(n, 0.075) * 0.85 + 0.15 * expdec(n, 0.02)
    else:
        env = adsr(n, 0.002, 0.25, 0.75, 0.06) * expdec(n, 2.5)
    # choke at the note end
    cut = int(dur * SR)
    if cut < n:
        env[cut:] *= np.exp(-np.arange(n - cut) / SR / (0.03 if mute else 0.08))
    x *= env * accent
    if pick_noise:
        pk = hp(noise(int(0.012 * SR)), 2000) * np.linspace(1, 0, int(0.012 * SR)) * 0.35
        x[: len(pk)] += pk
    # pre-EQ + two drive stages
    x = hp(x, 110)
    x = peak(x, 800, 4.0, 0.8)
    x = np.tanh(x * 22.0)
    x = np.tanh((x + 0.12) * 2.5) - np.tanh(0.12 * 2.5)  # asymmetric second stage
    # cabinet
    x = lp(x, (2200 if mute else 4800) * bright, 4)
    x = hp(x, 75)
    x = peak(x, 3200, -4.0, 1.5)
    return x * 0.5


def guitar_note(m, dur, vibrato=0.0, bend_from=None, detune_seed=0):
    """Distorted single-note lead."""
    n = int((dur + 0.2) * SR)
    f = np.full(n, midi(m))
    if bend_from is not None:
        nb = min(n, int(0.06 * SR))
        f[:nb] = np.linspace(midi(bend_from), midi(m), nb)
    if vibrato > 0:
        t = np.arange(n) / SR
        depth = np.clip((t - 0.15) / 0.3, 0, 1) * vibrato
        f *= 2 ** (depth * np.sin(2 * np.pi * 5.5 * t) / 12.0)
    x = saw_sweep(f) * 0.7 + saw_sweep(f * 1.004, 0.3) * 0.5 + saw_sweep(f * 2.0, 0.1) * 0.15
    x = lp(x, 5000)
    env = adsr(n, 0.004, 0.2, 0.8, 0.08)
    cut = int(dur * SR)
    env[cut:] *= np.exp(-np.arange(n - cut) / SR / 0.06)
    x *= env
    x = hp(x, 180)
    x = np.tanh(x * 9.0)
    x = lp(x, 5200, 4)
    x = peak(x, 1800, 3.0)
    return x * 0.35


def bass_note(m, dur, drive=3.0):
    n = int((dur + 0.05) * SR)
    f = midi(m)
    x = saw(f, n) * 0.6 + sine(f, n) * 0.8 + sine(f / 2, n) * 0.2
    env = adsr(n, 0.003, 0.15, 0.7, 0.03)
    x *= env
    x = np.tanh(x * drive) / np.tanh(drive)
    x = lp(x, 900, 4)
    return x * 0.5


def kick(vel=1.0, punch=1.0):
    n = int(0.35 * SR)
    t = np.arange(n) / SR
    f = 45 + 140 * np.exp(-t / 0.035) * punch
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * expdec(n, 0.18)
    click = hp(noise(n), 3000) * expdec(n, 0.004) * 0.6
    beater = bp(noise(n), 1500, 5000) * expdec(n, 0.012) * 0.4
    x = np.tanh((body * 1.3 + click + beater) * 1.5)
    return x * vel * 0.9


def snare(vel=1.0):
    n = int(0.4 * SR)
    t = np.arange(n) / SR
    tone = (np.sin(2 * np.pi * 185 * t) + 0.5 * np.sin(2 * np.pi * 330 * t)) * expdec(n, 0.06)
    nz = bp(noise(n), 1200, 9000) * expdec(n, 0.13)
    crack = hp(noise(n), 4000) * expdec(n, 0.01)
    x = np.tanh((tone * 0.7 + nz * 1.1 + crack * 0.6) * 1.8)
    return x * vel * 0.8


def hat(vel=1.0, open_=False):
    n = int((0.35 if open_ else 0.06) * SR)
    x = hp(noise(n), 7000, 4) * expdec(n, 0.12 if open_ else 0.018)
    # metallic partials
    t = np.arange(n) / SR
    for f in (5400, 7920, 10340):
        x += np.sign(np.sin(2 * np.pi * f * t)) * 0.08 * expdec(n, 0.02)
    return hp(x, 6000) * vel * 0.35


def crash(vel=1.0, china=False):
    n = int(2.2 * SR)
    x = hp(noise(n), 3500 if not china else 2500, 2) * expdec(n, 0.7 if not china else 0.45)
    t = np.arange(n) / SR
    for f in (3150, 4430, 6012, 7311):
        x += np.sin(2 * np.pi * f * t + rng.uniform() * 6) * 0.05 * expdec(n, 0.5)
    if china:
        x = np.tanh(x * 2.5)
    return x * vel * 0.4


def tom(pitch_hz=110, vel=1.0):
    n = int(0.6 * SR)
    t = np.arange(n) / SR
    f = pitch_hz * (1 + 0.6 * np.exp(-t / 0.05))
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * expdec(n, 0.25)
    x += bp(noise(n), 200, 2000) * expdec(n, 0.03) * 0.3
    return np.tanh(x * 1.5) * vel * 0.8


def choir(notes, dur, vowel="a"):
    """Formant-filtered detuned saw stack ('aah'/'ooh' choir)."""
    n = int((dur + 1.2) * SR)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for m in notes:
        for k in range(5):
            f = midi(m) * 2 ** (rng.uniform(-12, 12) / 1200)
            vib = 1 + 0.004 * np.sin(2 * np.pi * (4.8 + k * 0.3) * t + k)
            x += saw_sweep(np.full(n, f) * vib, rng.uniform())
    x /= len(notes) * 5
    form = {"a": [(730, 1.0), (1090, 0.6), (2440, 0.25)], "o": [(570, 1.0), (840, 0.5), (2410, 0.15)]}[vowel]
    y = np.zeros(n)
    for fc, g in form:
        y += bp(x, fc * 0.88, fc * 1.12) * g
    env = adsr(n, 0.6, 0.5, 0.85, 1.0)
    cut = int(dur * SR)
    if cut < n:
        env[cut:] *= np.linspace(1, 0, n - cut)
    return y * env * 1.6


def organ(notes, dur):
    n = int((dur + 0.3) * SR)
    x = np.zeros(n)
    for m in notes:
        f = midi(m)
        for mult, g in ((0.5, 0.5), (1, 1.0), (2, 0.6), (3, 0.35), (4, 0.25), (8, 0.1)):
            x += sine(f * mult, n, rng.uniform() * 6) * g
    x /= len(notes) * 2.5
    t = np.arange(n) / SR
    x *= 1 + 0.15 * np.sin(2 * np.pi * 6.0 * t)  # leslie-ish tremolo
    env = adsr(n, 0.02, 0.1, 0.9, 0.25)
    cut = int(dur * SR)
    if cut < n:
        env[cut:] *= np.linspace(1, 0, n - cut)
    return np.tanh(x * env * 1.4) * 0.5


def fm_bell(m, dur=3.0, ratio=3.5, index=4.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = midi(m)
    mod = np.sin(2 * np.pi * f * ratio * t) * index * expdec(n, dur / 4)
    return np.sin(2 * np.pi * f * t + mod) * expdec(n, dur / 3) * 0.4


def metal_hit(vel=1.0):
    """Industrial anvil/metal clank."""
    n = int(0.8 * SR)
    t = np.arange(n) / SR
    x = np.zeros(n)
    for f, g in ((431, 1.0), (1120, 0.7), (1789, 0.5), (2843, 0.35), (4011, 0.25)):
        x += np.sin(2 * np.pi * f * t + np.sin(2 * np.pi * f * 1.41 * t) * 2.0 * expdec(n, 0.05)) * g
    x *= expdec(n, 0.16)
    x += hp(noise(n), 2000) * expdec(n, 0.01) * 0.8
    return np.tanh(x * 1.5) * vel * 0.35


def square_arp(m, dur, width=0.3, cutoff=2400):
    n = int((dur + 0.02) * SR)
    x = pulse(midi(m), n, width) * 0.6 + saw(midi(m) * 1.005, n) * 0.4
    x *= adsr(n, 0.002, 0.08, 0.5, 0.02)
    return lp(x, cutoff, 2) * 0.25


def sub_drone(m, dur):
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = sine(midi(m), n) + 0.3 * sine(midi(m) * 2.003, n) + 0.15 * lp(saw(midi(m) * 0.999, n), 300)
    x *= 1 + 0.2 * np.sin(2 * np.pi * 0.11 * t)
    return x * adsr(n, 2.0, 0.1, 1.0, 2.0) * 0.5


def riser(dur):
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = noise(n)
    out = np.zeros(n)
    seg = 2048
    for i in range(0, n, seg):
        fc = 300 + 9000 * (i / n) ** 2
        out[i:i + seg] = bp(x[i:i + seg], fc * 0.7, fc * 1.3, 1)
    return out * (t / dur) ** 2 * 0.6


def boom(dur=3.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = 30 + 60 * np.exp(-t / 0.3)
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * expdec(n, 0.9)
    x += lp(noise(n), 400) * expdec(n, 0.5) * 0.8
    return np.tanh(x * 1.5) * 0.9


# ============================================================================ sequencing helpers
def parse_riff(s):
    """Riff string, one token per 16th:  m<k> palm-mute, o<k> open chord, n<k> single note (5th-less),
    '-' hold previous, '.' rest.  k = semitone offset from the key root (can be negative)."""
    toks = s.split()
    events = []
    for i, tk in enumerate(toks):
        if tk in ("-", "."):
            continue
        kind, off = tk[0], int(tk[1:])
        ln = 1
        while i + ln < len(toks) and toks[i + ln] == "-":
            ln += 1
        events.append((i, ln, kind, off))
    return events, len(toks)


def play_riff(tr, bar_start, riff, root, double=True, gain=1.0, bass=True, bass_gain=1.0):
    events, steps = parse_riff(riff)
    for (i, ln, kind, off) in events:
        t = bar_start + i * tr.step
        d = ln * tr.step
        m = root + off
        if kind == "m":
            notes, mute = [m, m + 7], True
        elif kind == "o":
            notes, mute = [m, m + 7, m + 12], False
        else:
            notes, mute = [m, m + 12], False
        acc = 1.0 if kind != "m" else 0.9
        for side, seed in ((-0.75, 1), (0.75, 2)) if double else ((0.0, 1),):
            jitter = rng.uniform(0, 0.006)
            g = guitar_chord(notes, d, mute, acc, detune_seed=hash((i, side, off)) % 1000 + seed)
            tr.add("gtr", t + jitter, g, pan=side, gain=gain)
        if bass:
            tr.add("bass", t, bass_note(m - 12, d * (0.9 if mute else 1.0)), gain=bass_gain)
    return steps


def play_drums(tr, bar_start, pattern, steps=16, vel=1.0, kick_punch=1.0):
    """pattern: dict instr -> string of len steps ('x' hit, 'X' accent, '.' none)."""
    for inst, s in pattern.items():
        s = s.replace(" ", "")
        for i, c in enumerate(s[:steps]):
            if c == ".":
                continue
            v = (1.0 if c == "X" else 0.78) * vel * rng.uniform(0.92, 1.0)
            t = bar_start + i * tr.step + rng.uniform(-0.002, 0.002)
            if inst == "k":
                tr.add("drums", t, kick(v, kick_punch), pan=0.0)
            elif inst == "s":
                tr.add("drums", t, snare(v), pan=0.05)
            elif inst == "h":
                tr.add("drums", t, hat(v, open_=(c == "O" or c == "o")), pan=0.35)
            elif inst == "o":
                tr.add("drums", t, hat(v, open_=True), pan=0.35)
            elif inst == "c":
                tr.add("cym", t, crash(v), pan=-0.45)
            elif inst == "C":
                tr.add("cym", t, crash(v, china=True), pan=0.5)
            elif inst == "t1":
                tr.add("drums", t, tom(140, v), pan=0.3)
            elif inst == "t2":
                tr.add("drums", t, tom(100, v), pan=-0.1)
            elif inst == "t3":
                tr.add("drums", t, tom(72, v), pan=-0.4)
            elif inst == "m":
                tr.add("synth", t, metal_hit(v), pan=rng.uniform(-0.6, 0.6))


def play_lead(tr, bar_start, notes, root, gain=1.0, pan=0.1):
    """notes: list of (step, length_steps, semitone offset, vibrato) relative to root (lead octave)."""
    for (i, ln, off, vib) in notes:
        t = bar_start + i * tr.step
        tr.add("lead", t, guitar_note(root + off, ln * tr.step, vibrato=vib), pan=pan, gain=gain)


# drum patterns (16 steps)
D_GALLOP = {"k": "XxxxXxxxXxxxXxxx", "s": "....X.......X...", "h": "x.x.x.x.x.x.x.x."}
D_THRASH = {"k": "X.x.X.x.X.x.X.x.", "s": "..X...X...X...X.", "h": "xxxxxxxxxxxxxxxx"}
D_DOUBLE = {"k": "xxxxxxxxxxxxxxxx", "s": "....X.......X...", "c": "X.......X......."}
D_HALF = {"k": "X..x..X...x.X...", "s": "........X.......", "C": "X.......X......."}
D_BLAST = {"k": "xxxxxxxxxxxxxxxx", "s": ".x.x.x.x.x.x.x.x", "c": "X...x...X...x..."}
D_DOOM = {"k": "X.......X.x.....", "s": "........X.......", "h": "x...x...x...x..."}
D_FILL = {"t1": "x.x.............", "t2": "....x.x.........", "t3": "........x.x.....", "s": "............XxXX"}


def mixdown(tr, levels, reverb_sends=None, comp=(-16, 3.5)):
    global IR_ROOM, IR_HALL
    if IR_ROOM is None:
        IR_ROOM = (reverb_ir(1.1, 7000, 0.008, 1), reverb_ir(1.1, 7000, 0.011, 11))
        IR_HALL = (reverb_ir(3.2, 5000, 0.03, 2), reverb_ir(3.2, 5000, 0.037, 12))
    reverb_sends = reverb_sends or {}
    master = np.zeros((2, tr.n))
    for name, buf in tr.buses.items():
        g = levels.get(name, 1.0)
        b = buf * g
        if name in reverb_sends:
            irname, wet = reverb_sends[name]
            ir = IR_HALL if irname == "hall" else IR_ROOM
            b = np.stack([reverb(b[0], ir[0], wet), reverb(b[1], ir[1], wet)])
        if name == "drums":
            b = compress(b, -14, 4.0, 0.002, 0.08, 4.0)
        if name == "gtr":
            b = compress(b, -18, 3.0, 0.005, 0.1, 3.0)
        master += b
    # wrap the tail onto the start for a seamless loop
    tail = master[:, tr.loop_len:]
    loop = master[:, :tr.loop_len].copy()
    m = min(tail.shape[1], loop.shape[1])
    loop[:, :m] += tail[:, :m]
    loop = hp(loop, 28)
    loop = compress(loop, comp[0], comp[1], 0.003, 0.15, 3.0)
    loop = loop / (np.max(np.abs(loop)) + 1e-9) * 1.1
    loop = soft_limit(loop, 0.9)
    loop = loop / (np.max(np.abs(loop)) + 1e-9) * 0.89  # -1 dBFS
    return loop


def write_ogg(name, stereo, quality=5):
    os.makedirs(OUT, exist_ok=True)
    data = (np.clip(stereo.T, -1, 1) * 32767).astype(np.int16)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        tmp = f.name
    with wave.open(tmp, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    out = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(quality), out], check=True)
    os.remove(tmp)
    rms = np.sqrt(np.mean(stereo ** 2))
    print(f"{name:10s} {stereo.shape[1] / SR:6.1f}s  peak {20 * np.log10(np.max(np.abs(stereo))):5.1f} dBFS  "
          f"rms {20 * np.log10(rms):5.1f} dBFS  -> {os.path.relpath(out, ROOT)}")


# ============================================================================ tracks
def track_combat_1():
    """'FOUNDRY' - E phrygian thrash, 172 BPM. Intro / A gallop / B lead / breakdown / A' / C solo."""
    E = 40  # E2
    tr = Track(172, 96)
    bar = 0

    def at(b):
        return b * tr.bar

    riff_a = "m0 m0 m0 m0 m0 m0 o1 - m0 m0 o3 - o6 - m0 m0"
    riff_a2 = "m0 m0 m0 m0 m0 m0 o5 - m0 m0 o3 - o1 - o0 -"
    riff_b = "o0 - - - - - m0 m0 o-2 - - - o1 - - -"
    riff_b2 = "o3 - - - - - m3 m3 o1 - - - o6 - - -"
    riff_brk = "m0 . . m0 . . m0 . m0 m0 . . o6 - - -"
    riff_brk2 = "m0 . . m0 . . m0 . m0 m0 . . o1 - o0 -"
    riff_c = "m0 m0 m12 m0 m0 m10 m0 m0 m8 m0 m0 m7 m0 m6 m0 m5"

    # intro: 4 bars of big open hits + tom fills, riser into A
    for b in range(4):
        play_riff(tr, at(bar + b), "o0 - - - - - - - o1 - - - o-2 - - -" if b < 3 else "o6 - - - - - - - . . . . . . . .", E)
        play_drums(tr, at(bar + b), {"k": "X.......X.......", "c": "X.......X......."} if b < 3 else D_FILL)
    tr.add("synth", at(bar + 2), riser(tr.bar * 2), gain=0.8)
    bar += 4
    # A: 16 bars gallop
    for b in range(16):
        r = riff_a if b % 4 != 3 else riff_a2
        play_riff(tr, at(bar + b), r, E)
        pat = dict(D_GALLOP)
        if b % 8 == 0:
            pat["c"] = "X..............."
        if b % 8 == 7:
            pat = dict(D_GALLOP, s="....X.......XxXX")
        play_drums(tr, at(bar + b), pat)
    bar += 16
    # B: 16 bars with lead melody (phrygian, tritone accents)
    lead_phrase = [
        [(0, 6, 12, 0.3), (6, 2, 13, 0), (8, 8, 15, 0.4)],
        [(0, 4, 13, 0), (4, 4, 12, 0), (8, 8, 18, 0.5)],
        [(0, 6, 17, 0.3), (6, 2, 15, 0), (8, 4, 13, 0), (12, 4, 12, 0)],
        [(0, 16, 12, 0.6)],
    ]
    for b in range(16):
        play_riff(tr, at(bar + b), riff_b if (b // 2) % 2 == 0 else riff_b2, E, gain=0.9)
        play_drums(tr, at(bar + b), D_THRASH if b % 8 != 7 else dict(D_THRASH, s="..X...X...X.XxXX"))
        if b % 8 == 0:
            play_drums(tr, at(bar + b), {"c": "X..............."})
        play_lead(tr, at(bar + b), lead_phrase[b % 4], E + 12 + (12 if b >= 8 else 0))
    bar += 16
    # breakdown: 8 bars half time, china
    for b in range(8):
        play_riff(tr, at(bar + b), riff_brk if b % 2 == 0 else riff_brk2, E - 2 if b >= 4 else E)
        play_drums(tr, at(bar + b), D_HALF, kick_punch=1.3)
        if b % 2 == 1:
            tr.add("synth", at(bar + b) + tr.step * 12, metal_hit(0.9), pan=0.4)
    tr.add("synth", at(bar + 6), riser(tr.bar * 2), gain=0.9)
    bar += 8
    # A': 12 bars double kick
    for b in range(12):
        play_riff(tr, at(bar + b), riff_a if b % 2 == 0 else riff_a2, E)
        pat = dict(D_DOUBLE)
        if b % 4 == 3:
            pat["s"] = "....X.......XxXX"
        play_drums(tr, at(bar + b), pat)
    bar += 12
    # B2: 16 bars harmonised twin leads over the gallop
    twin = [
        [(0, 4, 12, 0), (4, 4, 13, 0), (8, 4, 15, 0), (12, 4, 17, 0)],
        [(0, 8, 18, 0.5), (8, 4, 17, 0), (12, 4, 15, 0)],
        [(0, 4, 13, 0), (4, 4, 15, 0), (8, 8, 12, 0.5)],
        [(0, 2, 13, 0), (2, 2, 12, 0), (4, 12, 10, 0.6)],
    ]
    for b in range(16):
        play_riff(tr, at(bar + b), riff_a if b % 2 == 0 else riff_b2, E, gain=0.85)
        play_drums(tr, at(bar + b), D_GALLOP if b < 8 else D_DOUBLE)
        if b % 4 == 0:
            play_drums(tr, at(bar + b), {"c": "X..............."})
        ph = twin[b % 4]
        play_lead(tr, at(bar + b), ph, E + 12, gain=0.8, pan=-0.35)
        play_lead(tr, at(bar + b), [(i, l, o + (3 if o % 12 in (0, 5, 7) else 4), v) for (i, l, o, v) in ph], E + 12, gain=0.65, pan=0.35)
    bar += 16
    # blast section: 12 bars tremolo + blast beat
    for b in range(12):
        play_riff(tr, at(bar + b), "m0 m0 m0 m0 m1 m1 m1 m1 m0 m0 m0 m0 m6 m6 m5 m5" if b % 4 < 3 else riff_a2, E)
        play_drums(tr, at(bar + b), D_BLAST if b % 4 < 3 else D_FILL)
    bar += 12
    # C: 12 bars tremolo descending riff + wailing lead, ends on fill back to the top (intro hits)
    solo = [(0, 2, 24, 0), (2, 2, 22, 0), (4, 2, 20, 0), (6, 2, 19, 0), (8, 8, 18, 0.7)]
    solo2 = [(0, 3, 25, 0), (3, 3, 24, 0), (6, 2, 22, 0), (8, 8, 24, 0.8)]
    for b in range(12):
        play_riff(tr, at(bar + b), riff_c, E, gain=0.85)
        play_drums(tr, at(bar + b), D_THRASH if b < 11 else D_FILL)
        if b < 11:
            play_lead(tr, at(bar + b), solo if b % 2 == 0 else solo2, E + 12 - (2 if b >= 6 else 0))
    bar += 12
    assert bar == 96, bar
    return tr, mixdown(tr, {"gtr": 1.1, "bass": 0.85, "drums": 0.75, "cym": 0.6, "lead": 0.75, "synth": 0.6},
                       {"lead": ("hall", 0.25), "drums": ("room", 0.12), "synth": ("hall", 0.3)})


def track_combat_2():
    """'CATHEDRAL' - D harmonic minor, 138 BPM, choir + organ over heavy gallops."""
    D = 38  # D2
    tr = Track(138, 56)
    bar = 0

    def at(b):
        return b * tr.bar
    prog = [(0, [50, 53, 57]), (-2, [48, 52, 55]), (3, [53, 57, 60]), (1, [51, 55, 58])]  # i - VII - III - bII
    riff_a = "o0 - - m0 m0 m0 o0 - m0 m0 o1 - m0 m0 o-1 -"
    riff_b = "m0 m0 m0 m0 o3 - m0 m0 m0 m0 o1 - o6 - o5 -"
    # intro: organ + choir alone, then band
    for b in range(4):
        off, ch = prog[b]
        tr.add("organ", at(b), organ([n - 12 for n in ch], tr.bar), gain=1.0)
        tr.add("choir", at(b), choir(ch, tr.bar, "o"), gain=0.9)
        tr.add("synth", at(b), fm_bell(D + 24 + off, 3.0), pan=-0.3, gain=0.6)
    bar = 4
    for sec in range(2):
        for b in range(16):
            off, ch = prog[(b // 2) % 4]
            play_riff(tr, at(bar + b), riff_a if b % 4 < 3 else riff_b, D + off)
            play_drums(tr, at(bar + b), D_GALLOP if sec == 0 else D_DOUBLE)
            if b % 2 == 0:
                tr.add("choir", at(bar + b), choir(ch, tr.bar * 2, "a"), gain=0.8)
                tr.add("organ", at(bar + b), organ([n - 12 for n in ch], tr.bar * 2), gain=0.55)
            if b % 8 == 0:
                play_drums(tr, at(bar + b), {"c": "X..............."})
            if sec == 1:
                mel = [(0, 8, 12 + off + 2, 0.4), (8, 8, 12 + off, 0.4)] if b % 2 == 0 else [(0, 4, 15 + off, 0), (4, 4, 13 + off, 0), (8, 8, 12 + off, 0.5)]
                play_lead(tr, at(bar + b), mel, D + 12)
        bar += 16
    # bridge: half-time doom with choir swell + bells
    for b in range(8):
        off, ch = prog[(b // 2) % 4]
        play_riff(tr, at(bar + b), "o0 - - - - - - - o1 - - - o-1 - - -", D + off)
        play_drums(tr, at(bar + b), D_DOOM if b < 7 else D_FILL, kick_punch=1.2)
        tr.add("choir", at(bar + b), choir(ch, tr.bar, "a"), gain=1.0)
        tr.add("synth", at(bar + b), fm_bell(D + 36 + off, 2.5, 2.0, 3.0), pan=0.4, gain=0.5)
    bar += 8
    for b in range(12):
        off, ch = prog[(b // 2) % 4]
        play_riff(tr, at(bar + b), riff_b, D + off)
        play_drums(tr, at(bar + b), D_THRASH if b < 11 else D_FILL)
        if b % 2 == 0:
            tr.add("organ", at(bar + b), organ([n - 12 for n in ch], tr.bar * 2), gain=0.6)
    bar += 12
    assert bar == 56, bar
    return tr, mixdown(tr, {"gtr": 1.0, "bass": 0.85, "drums": 0.75, "cym": 0.55, "lead": 0.75, "choir": 2.6, "organ": 1.5, "synth": 1.2},
                       {"choir": ("hall", 0.45), "organ": ("hall", 0.3), "lead": ("hall", 0.3), "synth": ("hall", 0.4), "drums": ("room", 0.15)})


def track_combat_3():
    """'WASTELAND' - C# locrian industrial, 190 BPM blast beats, metal hits, square arps."""
    C = 37  # C#2
    tr = Track(190, 80)
    bar = 0

    def at(b):
        return b * tr.bar
    arp = [0, 12, 6, 12, 1, 12, 6, 13]
    trem = "m0 m0 m0 m0 m1 m1 m1 m1 m0 m0 m0 m0 m6 m6 m5 m5"
    chug = "m0 . m0 m0 . m0 o6 - m0 . m0 m0 . m0 o1 -"
    big = "o0 - - - o1 - - - o6 - - - o5 - o3 -"
    # intro: industrial machine
    for b in range(4):
        for i in range(16):
            tr.add("synth", at(b) + i * tr.step, square_arp(C + 24 + arp[i % 8], tr.step * 0.9, 0.25, 1500 + 400 * b), pan=0.2)
        play_drums(tr, at(b), {"m": "X...x...X...x.x.", "k": "X.......X......." if b >= 2 else "................"})
    tr.add("synth", at(2), riser(tr.bar * 2))
    bar = 4
    for sec in range(4):
        for b in range(16):
            if sec in (0, 3):
                play_riff(tr, at(bar + b), trem, C + (5 if sec == 3 and b >= 8 else 0))
                play_drums(tr, at(bar + b), D_BLAST if b % 4 != 3 else D_FILL)
                if sec == 3:
                    for i in range(16):
                        tr.add("synth", at(bar + b) + i * tr.step, square_arp(C + 24 + arp[i % 8], tr.step * 0.9, 0.25, 3000), pan=0.25, gain=0.7)
            elif sec == 1:
                play_riff(tr, at(bar + b), chug, C)
                play_drums(tr, at(bar + b), dict(D_THRASH, m="....x.......x..."))
                for i in range(0, 16, 2):
                    tr.add("synth", at(bar + b) + i * tr.step, square_arp(C + 24 + arp[(i // 2) % 8], tr.step * 1.8, 0.35, 2600), pan=-0.2, gain=0.8)
            else:
                play_riff(tr, at(bar + b), big if b % 2 == 0 else trem, C)
                play_drums(tr, at(bar + b), D_BLAST if b % 2 == 0 else D_DOUBLE)
                if b % 4 == 0:
                    play_drums(tr, at(bar + b), {"C": "X..............."})
                mel = [(0, 4, 24, 0), (4, 4, 25, 0), (8, 8, 30, 0.6)] if b % 2 == 0 else [(0, 8, 31, 0.4), (8, 8, 24, 0.5)]
                play_lead(tr, at(bar + b), mel, C + 12, gain=0.9)
            if b % 8 == 0:
                play_drums(tr, at(bar + b), {"c": "X..............."})
        bar += 16
    for b in range(12):
        play_riff(tr, at(bar + b), "m0 . . m0 . . m0 . m6 - - - m5 - m1 -", C - 2 if b >= 6 else C)
        play_drums(tr, at(bar + b), dict(D_HALF, m="....X.......X..."), kick_punch=1.4)
    bar += 12
    assert bar == 80, bar
    return tr, mixdown(tr, {"gtr": 1.05, "bass": 0.9, "drums": 0.78, "cym": 0.5, "lead": 0.75, "synth": 1.2},
                       {"lead": ("hall", 0.2), "synth": ("room", 0.25), "drums": ("room", 0.1)}, comp=(-17, 4.0))


def track_boss():
    """'BOSS' - D phrygian dominant, 184 BPM. Choir + organ dread intro, blast-beat tremolo,
    gallop with a screaming lead, half-time breakdown with choir, double-kick climax. ~2 min loop."""
    D = 38  # D2
    tr = Track(184, 92)
    bar = 0

    def at(b):
        return b * tr.bar
    trem = "m0 m0 m0 m0 m1 m1 m1 m1 m0 m0 m0 m0 m4 m4 m3 m3"
    trem2 = "m0 m0 m0 m0 m1 m1 m1 m1 m6 m6 m6 m6 m5 m5 m1 m1"
    gallop = "m0 m0 m0 m0 m0 m0 o1 - m0 m0 o4 - o6 - m0 m0"
    gallop2 = "m0 m0 m0 m0 m0 m0 o8 - m0 m0 o7 - o4 - o1 -"
    brk = "o0 - - . m0 m0 . . o-1 - - . m0 . o6 -"
    big = "o0 - - - o1 - - - o4 - - - o6 - o5 -"
    dread = [[D + 12, D + 13, D + 17], [D + 12, D + 16, D + 19], [D + 13, D + 17, D + 20], [D + 12, D + 15, D + 18]]
    # intro: choir/organ dread + boom + riser (4 bars)
    for b in range(4):
        ch = dread[b]
        tr.add("organ", at(b), organ([n - 12 for n in ch], tr.bar), gain=0.9)
        tr.add("choir", at(b), choir(ch, tr.bar, "o"), gain=1.0)
        play_drums(tr, at(b), {"k": "X..............." if b < 2 else "X.......X...x.x.", "t3": "........x......." if b == 1 else "................"})
    tr.add("synth", at(0), boom(4.0), gain=0.35)
    tr.add("synth", at(2), riser(tr.bar * 2))
    bar = 4
    # A: blast tremolo + choir pads (16)
    for b in range(16):
        play_riff(tr, at(bar + b), trem if b % 4 < 2 else trem2, D)
        play_drums(tr, at(bar + b), D_BLAST if b % 8 != 7 else D_FILL)
        if b % 2 == 0:
            tr.add("choir", at(bar + b), choir(dread[(b // 2) % 4], tr.bar * 2, "a"), gain=0.7)
        if b % 8 == 0:
            play_drums(tr, at(bar + b), {"c": "X...............", "C": "........X......."})
    bar += 16
    # B: gallop + lead (16)
    lead_a = [(0, 4, 24, 0), (4, 2, 25, 0), (6, 2, 28, 0), (8, 8, 30, 0.6)]
    lead_b = [(0, 2, 31, 0), (2, 2, 30, 0), (4, 4, 28, 0.3), (8, 4, 25, 0), (12, 4, 24, 0.5)]
    for b in range(16):
        play_riff(tr, at(bar + b), gallop if b % 2 == 0 else gallop2, D)
        play_drums(tr, at(bar + b), D_GALLOP if b % 4 != 3 else D_THRASH)
        play_lead(tr, at(bar + b), lead_a if b % 2 == 0 else lead_b, D + 12, gain=0.85)
        if b % 4 == 0:
            play_drums(tr, at(bar + b), {"c": "X..............."})
    bar += 16
    # breakdown: half-time, choir swell, organ (8)
    for b in range(8):
        play_riff(tr, at(bar + b), brk, D - 2 if b >= 4 else D)
        play_drums(tr, at(bar + b), dict(D_HALF, m="....X.......X..."), kick_punch=1.5)
        tr.add("choir", at(bar + b), choir(dread[b % 4], tr.bar, "a"), gain=1.0)
        if b % 2 == 0:
            tr.add("organ", at(bar + b), organ([n - 12 for n in dread[b % 4]], tr.bar * 2), gain=0.55)
    tr.add("synth", at(bar + 6), riser(tr.bar * 2))
    bar += 8
    # C: double-kick climax with big chords + bells (16)
    for b in range(16):
        play_riff(tr, at(bar + b), big if b % 2 == 0 else trem, D)
        play_drums(tr, at(bar + b), D_DOUBLE if b % 4 != 3 else D_BLAST)
        if b % 4 == 0:
            tr.add("synth", at(bar + b), fm_bell(D + 36 + (1 if b % 8 else 0), tr.bar * 2, 3.5, 3.0), gain=0.35)
            play_drums(tr, at(bar + b), {"C": "X..............."})
        mel = [(0, 8, 36, 0.7), (8, 8, 37, 0.7)] if b % 2 == 0 else [(0, 4, 34, 0), (4, 4, 33, 0), (8, 8, 30, 0.6)]
        play_lead(tr, at(bar + b), mel, D + 12, gain=0.8)
    bar += 16
    # A' + B' (32)
    for b in range(16):
        play_riff(tr, at(bar + b), trem2 if b % 2 else trem, D + (5 if b >= 8 else 0))
        play_drums(tr, at(bar + b), D_BLAST if b % 8 != 7 else D_FILL)
        if b % 2 == 0:
            tr.add("choir", at(bar + b), choir(dread[(b // 2) % 4], tr.bar * 2, "o"), gain=0.7)
    bar += 16
    for b in range(16):
        play_riff(tr, at(bar + b), gallop2 if b % 2 else gallop, D)
        play_drums(tr, at(bar + b), D_GALLOP if b < 14 else D_FILL)
        play_lead(tr, at(bar + b), lead_b if b % 2 == 0 else lead_a, D + 12, gain=0.85)
    bar += 16
    assert bar == 92, bar
    out = mixdown(tr, {"gtr": 1.05, "bass": 0.9, "drums": 0.8, "cym": 0.55, "lead": 0.75, "choir": 2.2, "organ": 1.3, "synth": 1.1},
                  {"lead": ("hall", 0.22), "choir": ("hall", 0.45), "organ": ("hall", 0.3), "synth": ("hall", 0.3), "drums": ("room", 0.1)},
                  comp=(-20, 5.5))
    # tame isolated transient spikes (wrapped loop seam / stacked accents) so the overall level matches the combat tracks
    c = np.percentile(np.abs(out), 99.99)
    out = np.tanh(out / c) * c
    out = out / (np.max(np.abs(out)) + 1e-9) * 0.89
    return tr, out


def track_menu():
    """Brooding doom intro riff, 76 BPM, ~90 s."""
    E = 40
    tr = Track(76, 28)
    bar = 0

    def at(b):
        return b * tr.bar
    # drone + bells first 4 bars
    tr.add("pad", 0.0, sub_drone(E - 12, tr.bar * 8), gain=0.9)
    for b in range(4):
        tr.add("synth", at(b), fm_bell(E + 24 + [0, 1, 0, 6][b], 4.0, 3.5, 3.0), pan=[-0.4, 0.4][b % 2], gain=0.6)
        tr.add("choir", at(b), choir([E + 12, E + 19], tr.bar, "o"), gain=0.6)
    bar = 4
    doom = "o0 - - - - - - - o1 - - - o0 - o-2 -"
    doom2 = "o0 - - - - - - - o6 - - - o5 - o3 -"
    for b in range(16):
        play_riff(tr, at(bar + b), doom if b % 4 < 2 else doom2, E, gain=0.95)
        play_drums(tr, at(bar + b), D_DOOM if b % 4 != 3 else dict(D_DOOM, t1="........x.x.....", t3="............x.x."), kick_punch=1.2)
        if b % 4 == 0:
            play_drums(tr, at(bar + b), {"c": "X..............."})
            tr.add("choir", at(bar + b), choir([E + 12, E + 15, E + 19], tr.bar * 4, "a"), gain=0.7)
        if b >= 8:
            play_lead(tr, at(bar + b), [(0, 12, 12 + [0, 1, 3, 6][b % 4], 0.6), (12, 4, 12 + [1, 0, 1, 5][b % 4], 0)], E + 12, gain=0.7)
    bar += 16
    for b in range(8):
        tr.add("pad", at(bar + b), sub_drone(E - 12, tr.bar), gain=0.8)
        tr.add("synth", at(bar + b), fm_bell(E + 24 + [0, 3, 1, 0][b % 4], 4.0, 3.5, 3.0), pan=[-0.4, 0.4][b % 2], gain=0.5)
        if b % 2 == 0:
            tr.add("choir", at(bar + b), choir([E + 12, E + 19], tr.bar * 2, "o"), gain=0.6)
        play_drums(tr, at(bar + b), {"t3": "X.......x......."} if b < 7 else {"t1": "x.x.x.x.........", "t2": "........x.x.x.x."})
    bar += 8
    assert bar == 28
    return tr, mixdown(tr, {"gtr": 1.0, "bass": 0.9, "drums": 0.75, "cym": 0.5, "lead": 0.75, "synth": 1.3, "choir": 2.2, "pad": 0.8},
                       {"lead": ("hall", 0.35), "synth": ("hall", 0.5), "choir": ("hall", 0.5), "drums": ("hall", 0.15), "gtr": ("room", 0.08)})


def track_upgrade():
    """Calm dark ambient between rounds (~40 s loop)."""
    A = 33  # A1
    tr = Track(60, 10, tail=6.0)

    def at(b):
        return b * tr.bar
    tr.add("pad", 0.0, sub_drone(A, tr.bar * 10 + 4), gain=0.8)
    chords = [[57, 60, 64], [56, 60, 63], [53, 57, 60], [52, 56, 59]]
    for b in range(0, 10, 2):
        tr.add("choir", at(b), choir(chords[(b // 2) % 4], tr.bar * 2, "o"), gain=0.8)
    for b in range(10):
        for k, off in enumerate([12, 19, 15, 24][: 2 + b % 3]):
            tr.add("synth", at(b) + k * tr.beat * 1.5, fm_bell(A + 24 + off, 4.0, 2.0 + 1.5 * (b % 2), 2.0), pan=rng.uniform(-0.6, 0.6), gain=0.4)
    n = tr.n
    swell = lp(noise(n), 900) * (0.5 + 0.5 * np.sin(2 * np.pi * np.arange(n) / SR / (tr.bar * 5)))
    tr.add("pad", 0.0, swell * 0.15)
    return tr, mixdown(tr, {"pad": 0.8, "choir": 0.7, "synth": 0.7}, {"choir": ("hall", 0.6), "synth": ("hall", 0.6), "pad": ("hall", 0.3)}, comp=(-20, 2.0))


def track_game_over():
    """Sombre 8 s sting (not looped): boom + descending chord hits + choir."""
    E = 40
    tr = Track(80, 3, tail=0.0)
    tr.n = int(8.5 * SR)
    tr.loop_len = tr.n
    tr.add("drums", 0.0, boom(4.0), gain=1.0)
    tr.add("cym", 0.0, crash(1.0, china=True))
    for k, (t, off) in enumerate([(0.0, 0), (1.2, -1), (2.4, -4), (3.6, -6)]):
        for side in (-0.7, 0.7):
            tr.add("gtr", t, guitar_chord([E + off, E + off + 7, E + off + 12], 1.1 if k < 3 else 3.5, False, 1.0, k * 7 + int(side > 0)), pan=side)
        tr.add("drums", t, kick(1.0, 1.4))
    tr.add("choir", 3.6, choir([E + 6, E + 13, E + 18], 3.0, "a"), gain=0.9)
    tr.add("synth", 3.6, fm_bell(E + 30, 4.5, 3.5, 3.0), gain=0.5)
    out = mixdown(tr, {"gtr": 0.9, "drums": 1.0, "cym": 0.6, "choir": 0.8, "synth": 0.6}, {"choir": ("hall", 0.5), "gtr": ("hall", 0.25), "synth": ("hall", 0.5)})
    fade = np.ones(out.shape[1])
    nf = int(1.5 * SR)
    fade[-nf:] = np.linspace(1, 0, nf)
    return tr, out * fade


# calm tracks sit lower so they feel calm next to the combat tracks
TRACK_GAIN = {"upgrade": 0.45, "menu": 0.95}

TRACKS = {
    "menu": track_menu,
    "combat_1": track_combat_1,
    "combat_2": track_combat_2,
    "combat_3": track_combat_3,
    "upgrade": track_upgrade,
    "game_over": track_game_over,
    "boss": track_boss,
}

if __name__ == "__main__":
    names = sys.argv[1:] or list(TRACKS)
    for nm in names:
        tr, audio = TRACKS[nm]()
        audio = audio * TRACK_GAIN.get(nm, 1.0)
        bpm = getattr(tr, "bpm", 0)
        print(f"[{nm}] bpm {bpm}", end="  ")
        write_ogg(nm, audio)
