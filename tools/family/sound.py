"""Render original paper, brass and wax UI cues. Requires libsndfile, no samples."""
import ctypes as c
from ctypes.util import find_library
from math import exp, sin, tau
from pathlib import Path
from random import Random

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / 'Project/project-keynes/assets/audio/native/ui'


class Info(c.Structure):
    _fields_ = [('frames', c.c_int64)] + [(name, c.c_int) for name in
                                         ('rate', 'channels', 'format', 'sections', 'seekable')]


def render(name, notes, duration, paper=False, seal=False):
    noise = Random(name)
    samples = []
    low = 0.0
    for i in range(round(duration * RATE)):
        t = i / RATE
        s = noise.uniform(-1, 1)
        low += 0.24 * (s - low)
        y = 0.0
        if paper:
            brush = exp(-((t - .041) / .024) ** 2) + .6 * exp(-((t - .089) / .013) ** 2)
            y += .37 * (s - low) * brush * (.6 + .4 * sin(tau * 82 * t))
        if seal:
            y += .78 * exp(-33*t) * sin(tau * (92*t + 1.65*(1-exp(-65*t)))) + low * exp(-44*t)
        for delay, hz, strength in notes:
            x = t - delay
            if x < 0:
                continue
            tone = sin(tau*hz*x) + .28*sin(tau*hz*2.013*x) + .12*sin(tau*hz*3.85*x)
            y += strength * tone * min(1, 600*x) * exp(-x*(19 if paper else 8))
        samples.append(y * min(1, t*800, (duration-t)*80))
    assert max(map(abs, samples)) < 1
    data = (c.c_float * len(samples))(*samples)
    lib = c.CDLL(find_library('sndfile'))
    lib.sf_open.restype = c.c_void_p
    info = Info(0, RATE, 1, 0x200060, 0, 0)  # Ogg Vorbis
    handle = c.c_void_p(lib.sf_open(bytes(OUT / (name + '.ogg')), 0x20, c.byref(info)))
    if not handle:
        raise OSError(name)
    try:
        n = lib.sf_writef_float(handle, data, c.c_int64(len(samples)))
        if n != len(samples):
            raise OSError(f'{name}: only wrote {n} frames')
    finally:
        lib.sf_close(handle)


if __name__ == '__main__':
    for index, frequency in enumerate((392, 493.88, 587.33)):
        render(f'family_turn_{index}', [(.085, frequency, .20)], .30, paper=True)
    render('family_link', [(0, 783.99, .19), (.08, 1174.66, .16)], .59)
    render('family_seal', [(.026, 196, .22), (.07, 392, .10)], .48, seal=True)
