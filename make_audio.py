import math, random, struct, wave
R = 32000
TAU = 2 * math.pi
rnd = random.Random(11)

def noise(n): return [rnd.random() * 2 - 1 for _ in range(n)]

def lowpass(x, cut):
    a = 1 - math.exp(-TAU * cut / R); y = 0.0; out = []
    for v in x:
        y += a * (v - y); out.append(y)
    return out

def highpass(x, cut): return [a - b for a, b in zip(x, lowpass(x, cut))]

def bandpass(x, f, q):
    k = 2 * math.sin(math.pi * f / R); low = band = 0.0; out = []
    for v in x:
        low += k * band; high = v - low - band / q; band += k * high; out.append(band / q)
    return out

def save(name, left, right=None, drive=1.1):
    right = right or left
    peak = max(1e-6, max(max(map(abs, left)), max(map(abs, right))))
    norm = math.tanh(drive)
    with wave.open('assets/' + name, 'wb') as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(R)
        w.writeframes(b''.join(
            struct.pack('<hh', int(math.tanh(a / peak * drive) / norm * 29000), int(math.tanh(b / peak * drive) / norm * 29000))
            for a, b in zip(left, right)))

def reverb(x, delays, fb=.72, damp=.35):
    out = [0.0] * len(x)
    for d in delays:
        n = int(R * d); buf = [0.0] * n; y = 0.0
        # dua putaran supaya ekor gema menyambung saat musik diulang
        for turn in range(2):
            for i, v in enumerate(x):
                j = i % n; echo = buf[j]; y += (echo - y) * (1 - damp); buf[j] = v + y * fb
                if turn: out[i] += echo / len(delays)
    return out

# ---------- instrumen ----------
def hz(m): return 440 * 2 ** ((m - 69) / 12)

def kick():
    p = 0.0; out = []
    for i in range(int(R * .45)):
        t = i / R; p += TAU * (44 + 110 * math.exp(-t * 34)) / R
        out.append(math.tanh(2.2 * math.sin(p)) * math.exp(-t * 7) + (rnd.random() - .5) * math.exp(-t * 400))
    return out

def snare():
    n = bandpass(noise(int(R * .35)), 1900, .9)
    return [n[i] * math.exp(-i / R * 15) * 1.6 + math.sin(TAU * 185 * i / R) * math.exp(-i / R * 28) * .6 for i in range(len(n))]

def hat(length, decay):
    n = highpass(highpass(noise(int(R * length)), 7000), 7000)
    return [v * math.exp(-i / R * decay) for i, v in enumerate(n)]

def bass(m, sec, slide=0):
    f = hz(m); p = 0.0; out = []
    for i in range(int(R * sec)):
        t = i / R; g = f * 2 ** (slide * max(0, t - sec * .5) / sec / 12)
        p += TAU * g / R
        env = min(1, t * 200) * min(1, (sec - t) * 30) * math.exp(-t * 1.3)
        out.append(math.tanh(1.8 * math.sin(p) + .35 * math.sin(2 * p)) * env)
    return out

def keys(m, sec):
    # piano elektrik FM: lembut, bukan bunyi chiptune
    f = hz(m); out = []
    for i in range(int(R * sec)):
        t = i / R
        mod = math.sin(TAU * f * t) * (1.6 * math.exp(-t * 3) + .25)
        env = min(1, t * 120) * math.exp(-t * 1.8) * min(1, (sec - t) * 8)
        out.append((math.sin(TAU * f * t + mod) + .5 * math.sin(TAU * f * 1.004 * t + mod * .7)) * env)
    return out

def pad(m, sec):
    f = hz(m); x = []
    for i in range(int(R * sec)):
        t = i / R
        x.append(sum((t * f * d) % 1 - .5 for d in (.994, 1.0, 1.007)) * min(1, t * 1.6) * min(1, (sec - t) * 2.5))
    return lowpass(lowpass(x, 900), 1400)

# ---------- lagu ----------
def reese(m, sec):
    # bass tebal khas drum and bass: gergaji sedikit sumbang, difilter
    f = hz(m); x = []
    for i in range(int(R * sec)):
        t = i / R
        x.append(sum((t * f * d) % 1 - .5 for d in (.988, 1.0, 1.013)) * min(1, t * 80) * min(1, (sec - t) * 25))
    x = lowpass(lowpass(x, 620), 900)
    return [math.tanh(2.5 * v) * .7 + math.sin(TAU * f * i / R) * .6 * min(1, i / R * 80) * min(1, (sec - i / R) * 25) for i, v in enumerate(x)]

def stab(m, sec=.35):
    f = hz(m); x = []
    for i in range(int(R * sec)):
        t = i / R
        x.append(sum((t * f * d) % 1 - .5 for d in (.993, .997, 1.0, 1.004, 1.008)) * min(1, t * 300) * math.exp(-t * 9) * min(1, (sec - t) * 30))
    return highpass(lowpass(x, 4200), 250)

def riser(sec):
    raw = noise(int(R * sec))
    return [v * ((i / len(raw)) ** 2) for i, v in enumerate(highpass(raw, 1500))]

def song(name, bpm, chords, roots, hook, race):
    step = 60 / bpm / 4
    bars = 16
    n = int(R * step * 16 * bars)
    drum = [0.0] * n; low = [0.0] * n; synL = [0.0] * n; synR = [0.0] * n
    cache = {}
    def sample(key, fn):
        if key not in cache: cache[key] = fn()
        return cache[key]
    def put(dst, at, s, vol):
        start = int(at * R)
        for i, v in enumerate(s):
            dst[(start + i) % n] += v * vol
    K = kick(); S = snare(); H = hat(.05, 90); O = hat(.22, 18); UP = riser(step * 16)
    for bar in range(bars):
        t0 = bar * 16 * step
        chord = chords[bar % len(chords)]; root = roots[bar % len(roots)]
        breakdown = bar in (0, 1, 8)
        for k, m in enumerate(chord):
            put(synL if k % 2 else synR, t0, sample(('p', m), lambda: pad(m + 12, step * 16)), .09 if breakdown else .05)
        for s in ((0, 3, 6, 10, 13) if race else (2, 6, 10, 14)):
            for k, m in enumerate(chord):
                put(synL if k % 2 else synR, t0 + s * step, sample(('s', m), lambda: stab(m + 12)), .11 if race else .07)
        for s, note in enumerate(hook[bar % len(hook)]):
            if note is None or bar < 4: continue
            voice = sample(('h', note), lambda: stab(note, .5))
            put(synL, t0 + s * step, voice, .15)
            put(synR, t0 + s * step + step * 3, voice, .08)
        if bar in (1, 8, 15):
            put(synL, t0, UP, .16); put(synR, t0, UP, .16)
        if breakdown:
            continue
        if race:
            for s in (0, 10): put(drum, t0 + s * step, K, .95)
            for s in (4, 12): put(drum, t0 + s * step, S, .8)
            for s in (7, 9, 15): put(drum, t0 + s * step, S, .12)
            for s in range(16): put(drum, t0 + s * step, H, .2 if s % 4 == 2 else .09)
            for s, length, up in ((0, 6, 0), (6, 4, 0), (10, 6, 3 if bar % 4 == 3 else 0)):
                put(low, t0 + s * step, sample(('r', root + 12 + up, length), lambda: reese(root + 12 + up, step * length)), .5)
        else:
            for s in (0, 4, 8, 12): put(drum, t0 + s * step, K, .7)
            for s in (4, 12): put(drum, t0 + s * step, S, .25)
            for s in (2, 6, 10, 14): put(drum, t0 + s * step, O, .14)
            for s in (2, 7, 10, 14):
                put(low, t0 + s * step, sample(('b', root), lambda: bass(root, step * 2, 0)), .55)
    wetL = reverb(synL, (.0297, .0371, .0411, .0437), .78)
    wetR = reverb(synR, (.0313, .0353, .0427, .0461), .78)
    beat = 60 / bpm
    duck = [1 - .5 * math.exp(-((i / R) % beat) * 11) for i in range(n)]
    L = [drum[i] + (low[i] + synL[i] + wetL[i] * .45) * duck[i] for i in range(n)]
    Rr = [drum[i] + (low[i] + synR[i] + wetR[i] * .45) * duck[i] for i in range(n)]
    save(name, L, Rr, 1.6)

_ = None
# Garasi: deep house
song('garasi.wav', 120,
     [[57, 60, 64], [53, 57, 60], [55, 59, 62], [52, 55, 59]],
     [33, 29, 31, 28],
     [[_,_,_,_,_,_,76,_,_,_,_,_,72,_,_,_], [_,_,_,_,_,_,74,_,_,69,_,_,_,_,_,_]], False)
# Balap: drum and bass
song('balap.wav', 174,
     [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]],
     [21, 17, 24, 19],
     [[76,_,_,_,_,_,79,_,_,_,81,_,_,_,79,_], [76,_,_,_,_,_,72,_,_,_,74,_,_,_,_,_]], True)

# ---------- efek ----------
def engine():
    n = R; base = 56
    jitter = [rnd.uniform(.75, 1.25) for _ in range(base)]
    x = [0.0] * n
    period = R / base
    for c in range(base):
        for cyl, amp in ((0, 1.0), (.23, .55), (.5, .85), (.77, .45)):
            start = int((c + cyl) * period)
            for i in range(int(period * 1.6)):
                t = i / R
                x[(start + i) % n] += amp * jitter[c] * math.exp(-t * 190) * (math.sin(TAU * 112 * t) + .6 * math.sin(TAU * 330 * t) + (rnd.random() - .5) * .9)
    body = bandpass(x + x, 190, 1.4)[n:]
    rasp = highpass(lowpass(x + x, 2600), 500)[n:]
    return [math.tanh(2.0 * (x[i] * .45 + body[i] * 1.3 + rasp[i] * .5)) for i in range(n)]
save('mesin.wav', engine())

def squeal():
    n = R; raw = noise(n * 2)
    a = bandpass(raw, 930, 22)[n:]; b = bandpass(raw, 1420, 28)[n:]; c = bandpass(raw, 2300, 8)[n:]
    return [(a[i] + b[i] * .7 + c[i] * .35) * (1 + .25 * math.sin(TAU * 11 * i / n) + .12 * math.sin(TAU * 27 * i / n)) for i in range(n)]
save('decit.wav', squeal())

def nitro():
    n = int(R * 1.6); raw = noise(n)
    hiss = highpass(raw, 2500); roar = bandpass(raw, 420, 1.2)
    out = []
    for i in range(n):
        t = i / R
        out.append(hiss[i] * math.exp(-t * 3) * .8 + roar[i] * min(1, t * 6) * math.exp(-t * 1.6) * 2.2 + math.sin(TAU * (60 + 40 * t) * t) * math.exp(-t * 4) * .5)
    return out
save('nitro.wav', nitro())

def crash():
    n = int(R * .9); raw = noise(n)
    thud = lowpass(raw, 250); glass = highpass(raw, 4000)
    out = []
    for i in range(n):
        t = i / R
        metal = sum(math.sin(TAU * f * t) for f in (311, 523, 877, 1303)) * math.exp(-t * 12) * .18
        out.append(thud[i] * math.exp(-t * 9) * 5 + metal + glass[i] * math.exp(-t * 6) * (1 if rnd.random() < .25 else .1) * .6)
    return out
save('tabrak.wav', crash(), drive=1.6)
