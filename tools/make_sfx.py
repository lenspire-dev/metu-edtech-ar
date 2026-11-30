#!/usr/bin/env python3
"""Oyun ses efektleri (sentez, harici dosya yok): assets/sfx/*.wav, 22050 Hz mono 16 bit.
Calistirma: python3 tools/make_sfx.py"""
import math, random, struct, wave, os
SR = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")
random.seed(7)

def env(i, n, a=0.005, r=None):
    t = i / SR
    at = min(1.0, t / a) if a > 0 else 1.0
    rel = 1.0 - i / n if r is None else math.exp(-t / r)
    return at * rel

def tone(freq_fn, dur, vol=0.6, a=0.005, r=None, shape="sine", vib=0.0):
    n = int(SR * dur); ph = 0.0; out = []
    for i in range(n):
        t = i / SR
        f = freq_fn(t) * (1 + vib * math.sin(2 * math.pi * 6 * t))
        ph += 2 * math.pi * f / SR
        if shape == "sine": v = math.sin(ph)
        elif shape == "tri": v = 2 / math.pi * math.asin(math.sin(ph))
        elif shape == "square": v = 0.6 if math.sin(ph) > 0 else -0.6
        else: v = math.sin(ph)
        out.append(v * vol * env(i, n, a, r))
    return out

def noise(dur, vol=0.4, r=0.05, lp=0.2):
    n = int(SR * dur); out = []; y = 0.0
    for i in range(n):
        y += lp * ((random.random() * 2 - 1) - y)
        out.append(y * vol * env(i, n, 0.002, r))
    return out

def mix(*parts, offsets=None):
    offsets = offsets or [0] * len(parts)
    n = max(int(o * SR) + len(p) for p, o in zip(parts, offsets))
    out = [0.0] * n
    for p, o in zip(parts, offsets):
        s = int(o * SR)
        for i, v in enumerate(p): out[s + i] += v
    return out

def seq(notes, step, dur, vol=0.5, shape="sine", r=0.12):
    parts = [tone(lambda t, f=f: f, dur, vol, r=r, shape=shape) for f in notes]
    return mix(*parts, offsets=[k * step for k in range(len(notes))])

def save(name, s):
    peak = max(1e-6, max(abs(v) for v in s))
    k = 0.9 / peak if peak > 0.9 else 1.0
    with wave.open(os.path.join(OUT, name + ".wav"), "w") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v * k)) * 32767)) for v in s))
    print("ok", name, round(len(s) / SR, 2), "s")

N = lambda m: 440.0 * 2 ** ((m - 69) / 12)  # MIDI -> Hz
# yuzme: kabarcik "blup" (yukari kayan kisa ton)
save("yuz", mix(tone(lambda t: 280 + 2600 * t, 0.12, 0.5, r=0.04), tone(lambda t: 520 + 3000 * t, 0.08, 0.25, r=0.03), offsets=[0, 0.05]))
# kayaya carpma: tok "bonk"
save("carp", mix(tone(lambda t: 140 * math.exp(-t * 6), 0.3, 0.9, r=0.09), noise(0.12, 0.5, 0.03, 0.3)))
# anahtar: piril piril arpej
save("anahtar", seq([N(84), N(88), N(91), N(96)], 0.07, 0.25, 0.4, r=0.08))
# kapi acilir: yukselen gicirti + tik
save("kapi", mix(tone(lambda t: 180 + 700 * t, 0.5, 0.35, r=0.25, shape="tri", vib=0.03), noise(0.4, 0.25, 0.2, 0.08), tone(lambda t: 1500, 0.04, 0.4, r=0.01), offsets=[0, 0, 0.45]))
# girdap: asagi inen titrek ses
save("girdap", tone(lambda t: 650 * math.exp(-t * 1.8), 0.9, 0.55, r=0.5, shape="tri", vib=0.08))
# kilitli kapi: iki kalin uyari
save("kilit", seq([N(52), N(48)], 0.16, 0.18, 0.5, shape="square", r=0.07))
# kazanma: neseli fanfar + akor
save("kazan", mix(seq([N(72), N(76), N(79)], 0.12, 0.2, 0.45, shape="tri"), tone(lambda t: N(84), 0.9, 0.35, r=0.4, shape="tri"), tone(lambda t: N(76), 0.9, 0.25, r=0.4), tone(lambda t: N(79), 0.9, 0.25, r=0.4), offsets=[0, 0.36, 0.36, 0.36]))
# bloklar bitti: uzgun inen notalar
save("uzgun", seq([N(67), N(65), N(63), N(60)], 0.2, 0.3, 0.4, shape="tri", r=0.15))
# yildiz: parlak zil
save("yildiz", mix(tone(lambda t: N(91), 0.6, 0.4, r=0.18), tone(lambda t: N(91) * 2.01, 0.6, 0.15, r=0.1), tone(lambda t: N(98), 0.4, 0.12, r=0.08)))
# buton tik
save("tik", tone(lambda t: 1900, 0.035, 0.35, r=0.012))
# fotograf cekildi: deklansor
save("foto", mix(noise(0.05, 0.6, 0.015, 0.6), tone(lambda t: 2600, 0.02, 0.3, r=0.006), noise(0.04, 0.4, 0.012, 0.6), offsets=[0, 0, 0.07]))
# okundu / QR bulundu: iki notali cin
save("tamam", seq([N(79), N(86)], 0.1, 0.35, 0.45, r=0.15))
# geri sayim bip
save("bip", tone(lambda t: 880, 0.09, 0.35, r=0.04))
# okunamadi: hafif hata
save("hata", seq([N(60), N(55)], 0.12, 0.14, 0.35, shape="tri", r=0.06))
# bolum degisimi: kisa vuuus
save("vuus", mix(noise(0.22, 0.35, 0.08, 0.15), tone(lambda t: 300 + 900 * t, 0.2, 0.15, r=0.08)))
