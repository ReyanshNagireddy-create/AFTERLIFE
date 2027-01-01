#!/usr/bin/env python3
"""Makes Afterlife's reminder bell from scratch: one soft struck tone that fades in about 1.6 s."""
import math, struct, sys, wave

RATE = 44_100
LENGTH = 1.7
# Partials of a small bowl: frequency ratio, loudness, how fast it fades.
PARTIALS = [(1.0, 1.0, 2.6), (2.005, 0.32, 3.6), (2.76, 0.22, 5.0), (4.1, 0.10, 8.0), (5.43, 0.05, 12.0)]
BASE = 659.25  # E5

samples = []
for i in range(int(RATE * LENGTH)):
    t = i / RATE
    attack = min(1.0, t / 0.006)
    release = min(1.0, (LENGTH - t) / 0.12)
    value = sum(a * math.exp(-d * t) * math.sin(2 * math.pi * BASE * r * t) for r, a, d in PARTIALS)
    # A second, slightly flat copy gives it a slow, warm beat.
    value += 0.35 * math.exp(-2.4 * t) * math.sin(2 * math.pi * BASE * 0.9965 * t)
    samples.append(value * attack * release)
peak = max(abs(s) for s in samples)
with wave.open(sys.argv[1], "wb") as out:
    out.setnchannels(1); out.setsampwidth(2); out.setframerate(RATE)
    out.writeframes(b"".join(struct.pack("<h", int(s / peak * 0.62 * 32767)) for s in samples))
