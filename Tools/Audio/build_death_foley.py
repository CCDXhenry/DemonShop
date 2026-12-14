"""Build two vocal-free Foley stems from original modal synthesis and project recordings."""
import hashlib
import json
from pathlib import Path

import numpy as np
import scipy
from scipy import signal
from scipy.io import wavfile

from audio_qa import evaluate_audio

SR = 44100
SOURCE = Path("Assets/Sounds/Commercial")
OUT = Path(".cache/audio/bc_death")
ledger = json.loads((SOURCE / "provenance.json").read_text("utf8"))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def time(seconds):
    return np.arange(round(seconds * SR)) / SR


def norm(x):
    return x / np.max(abs(x))


class Foley:
    def __init__(self, duration, seed):
        self.seed = seed
        self.rng = np.random.default_rng(seed)
        self.mix = np.zeros(round(SR * duration))
        self.inputs = {}

    def put(self, start, x, gain, attack=.0007, release=.006):
        i = round(SR * start)
        y = self.mix[i:i + len(x)]
        t = np.arange(len(y)) / SR
        env = np.minimum(1, t / attack) * np.minimum(1, t[::-1] / release)
        y += gain * env * norm(x)[:len(y)]

    def sample(self, start, name, rate, gain, length=None):
        src = SOURCE / (name + ".wav")
        assert digest(src) == ledger[name]["sha256"] and not ledger[name]["model"]
        self.inputs[name] = digest(src)
        sr, x = wavfile.read(src)
        assert sr == SR
        if x.ndim > 1:
            x = x.mean(axis=1)
        x = signal.resample(x, round(len(x) / abs(rate)))
        if length:
            x = x[:round(length * SR)]
        self.put(start, x if rate > 0 else x[::-1], gain, release=.015)

    def body(self, start, gain, hz, decay):
        t = time(decay * 6)
        phase = 2*np.pi*hz*(t + .035*(1-np.exp(-90*t)))
        x = np.tanh(1.45*np.sin(phase) + .32*np.sin(phase*2.04))
        self.put(start, x*np.exp(-t/decay), gain, .003)

    def chip(self, start, hz, gain, decay, metal=False):
        # Free modes of irregular fragments. Shorten the higher modes independently.
        t = time(decay * 5)
        modes = [1, 1.48, 2.61, 3.92, 5.47] if metal else [1, 1.83, 2.96, 4.28]
        x = sum(np.sin(2*np.pi*hz*r*t)*np.exp(-t*r**.56/decay)/r**.38
                for r in modes if hz*r < 15500)
        x += self.rng.normal(size=t.size)*.88*np.exp(-t/.002)
        self.put(start, x, gain, .00015)

    def wet(self, start, duration, count, gain):
        # Air pockets under changing pressure, with a short contact transient.
        u = self.rng.uniform
        for _ in range(count):
            t = time(.085)
            f = np.exp(u(np.log(190), np.log(2650)))
            d = u(.003, .017)
            x = np.sin(2*np.pi*f*t*(1+u(.07,.55)*t/d))*np.exp(-t/d)
            x = .35*x + self.rng.normal(size=t.size)*np.exp(-t/.0038)
            self.put(start+u(0,duration), x, gain*u(.22,1), .0003)

    def rush(self, start, length, gain, low, high):
        t = time(length)
        x = signal.sosfilt(signal.butter(3, [low,high], fs=SR, btype="band", output="sos"),
                           self.rng.normal(size=t.size))
        self.put(start, x*(t/length)**1.65, gain, release=.009)

    def master(self, name, stop):
        dry = self.mix
        t = time(.78)
        ir = self.rng.normal(size=t.size)*np.exp(-t/.136)
        ir[t < .024] = 0
        ir = signal.lfilter([.25], [1,-.75], ir)
        wet = signal.fftconvolve(dry, ir)[:len(dry)] / np.linalg.norm(ir)
        x = dry + .24*wet
        t = np.arange(len(x))/SR
        x *= np.interp(t, [stop-.018,stop,stop+.095,stop+.1], [1,.008,.008,1])
        x = signal.sosfilt(signal.butter(3,[38,13200],fs=SR,btype="band",output="sos"), x)
        x = norm(np.tanh(1.48*x)) * .70
        x *= np.minimum(1,t[::-1]/.075)
        path = OUT / (name + ".wav")
        wavfile.write(path,SR,np.rint(x*32767).astype("<i2"))
        qa = evaluate_audio(path,target_duration=len(t)/SR,loop=False,expected_channels=1,
                            tone_preset="dark_realistic").to_dict()
        print(name, qa)
        assert qa["passed"]
        return dict(name=name, status="passed", outputFile=path.as_posix(), qa=qa,
                    masterSha256=digest(path), template="ReplicatedStorage.Sounds.Horror."+name,
                    provenance=dict(source="Tools/Audio/build_death_foley.py", seed=self.seed,
                                    license="Original DSP and local synthesis per Commercial/provenance.json",
                                    inputs=self.inputs, numpy=np.__version__, scipy=scipy.__version__))


def contract():
    b = Foley(2.8, 38176)
    u = b.rng.uniform
    b.sample(0,"HitImpact",.76,.38)
    b.body(0,.4,73,.085)
    b.rush(.025,.352,.33,135,2050)
    for start, strength in [(.31,.25),(.38,.65),(.62,.24),(.84,.32),(1.16,.29),(1.34,.24)]:
        for i in range(7):
            b.chip(start+i*u(.005,.015),u(685,2020),strength*u(.32,1),u(.012,.047),True)
        b.sample(start,"HitImpact",u(.64,1.2),strength*.56,.125)
    b.chip(.38,438,.32,.17,True)
    b.body(.38,.55,92,.087)
    b.sample(.415,"AltarLoop",-.78,.22,1.065)
    b.rush(.85,.63,.25,90,730)
    b.rush(1.58,.177,.57,105,3800)
    b.sample(1.58,"HitImpact",-1.24,.39)
    b.sample(1.76,"ExplosionSound",.72,.81)
    b.body(1.76,.8,58,.155)
    for i in range(66):
        dt = u(0,1)**2*.73
        b.chip(1.76+dt,u(980,4100),.33*np.exp(-dt/.27),u(.015,.097),True)
    b.chip(1.77,611,.23,.21,True)
    return b.master("MonsterBDeathFX",1.48)


def hatch():
    c = Foley(4, 90280)
    u = c.rng.uniform
    c.sample(0,"BodyDrop",.66,.40)
    c.body(.015,.34,68,.12)
    c.wet(.1,.55,57,.115)
    c.sample(.68,"PoolRetrieve",-.53,.18)
    c.wet(.9,.94,225,.172)
    for offset in (.90,1.08,1.31,1.55):
        c.sample(offset,"PaintStroke",u(.34,.65),.165,.29)
        c.rush(offset,.19,.14,310,3100)
    c.rush(.9,.96,.285,86,680)
    c.sample(1.845,"PoolDeposit",.83,.46)
    c.body(1.85,.45,108,.047)
    for beat in (1.99,2.35):
        c.body(beat,.71,66,.061)
        c.body(beat+.073,.30,88,.035)
        c.sample(beat,"BodyDrop",1.65,.21,.122)
    c.rush(2.60,.196,.55,79,1800)
    c.sample(2.6,"PoolDeposit",-1.9,.34)
    c.body(2.8,.88,55,.152)
    c.sample(2.8,"HitImpact",.59,.72)
    c.sample(2.807,"PoolDeposit",.63,.47)
    c.wet(2.8,.22,118,.29)
    for start in (2.94,3.055,3.23):
        c.rush(start-.043,.044,.19,650,4200)
        c.wet(start,.058,18,.22)
    for i in range(35):
        dt = u(0,.085) if i < 17 else u(.28,1.02)
        f = u(640,1950)
        for bounce in (0,1,2):
            c.chip(2.8+dt+bounce*u(.023,.052),f,.35*np.exp(-dt*1.6)*.52**bounce,u(.003,.011))
    return c.master("MonsterCDeathFX",2.48)


if __name__ == "__main__":
    OUT.mkdir(parents=True,exist_ok=True)
    report = dict(items=[contract(),hatch()])
    (OUT/"generation_report.json").write_text(json.dumps(report,indent=2)+"\n","utf8")
