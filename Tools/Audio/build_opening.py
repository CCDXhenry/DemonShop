"""Deterministic original opening score and foley. Run from the project root."""
from pathlib import Path
import numpy as np
from scipy.io.wavfile import write
from scipy.signal import butter, sosfilt

out = Path("Assets/Sounds/Opening")
out.mkdir(exist_ok=True)
rng = np.random.default_rng(391)
rate = 44100


def cue(name, length, notes=(), strikes=(), wind=0):
    t = np.arange(round(length * rate)) / rate
    def air(hz):
        v = sosfilt(butter(3, hz, fs=rate, output="sos"), rng.normal(size=len(t)))
        return v / np.std(v)
    signal = wind * air(570) * np.sin(np.pi*t/length)**2
    for start, hz, decay, level in notes:
        x = np.maximum(t-start, 0)
        phase = 2*np.pi*x*hz + .13*np.sin(23*x)
        wave = np.sin(phase) + .32*np.sin(2.002*phase) + .15*np.sin(3.01*phase)
        signal += level*wave*np.exp(-x/decay)*(1-np.exp(-x/min(.16,decay*.13)))
    for start, hz, end, decay, grit in strikes:
        x = np.maximum(t-start, 0)
        phase = 2*np.pi*(end*x+(hz-end)*decay*(1-np.exp(-x/decay)))
        signal += (np.sin(phase)+grit*air(1900))*np.exp(-x/decay)*(1-np.exp(-x/.004))
    for lag, gain in [(.071,.18),(.123,.16),(.231,.12),(.349,.09)]:
        n = int(rate*lag)
        signal[n:] += gain*signal[:-n]
    signal *= np.clip((length-t)/min(length*.24,.65),0,1)**2
    signal = np.tanh(signal / np.std(signal)*.18)
    assert np.isfinite(signal).all() and .06 < np.std(signal) < .24
    write(out / f"Opening{name}.wav",rate,(signal*28000).astype("<i2"))


cue("DarkDrone",9,[(0,55,5,1),(0,82.41,5,.65),(.5,110.6,6,.4),(1.5,116.54,3,.25),(3,164.8,4,.4),(4.2,174.6,2,.33)],wind=.09)
cue("SoulTheme",7,[(i*.45,h,2.1,.7) for i,h in enumerate([110,164.81,220,261.63,329.63,493.88,440,659.26,523.25])],wind=.035)
cue("EscapePulse",4,[(i*.22,h,.16,.7) for i,h in enumerate([110,220,164,110,116,220,164,110,123,185,247,123,146,220,293,110])])
cue("DemonEyes",1.8,strikes=[(0,175,36,.4,.17),(.06,310,61,.19,.14)])
cue("SoulExtract",2.2,[(0,440,1,.3),(.6,662,.8,.28)],[(0,100,690,1,.12)],.4)
cue("SoulThreadBreak",.65,[(0,1318,.19,.65),(.03,2093,.11,.4)],[(0,950,220,.035,.8)])
cue("SoulMerge",1.8,[(i*.1,h,.55,.7) for i,h in enumerate([330,494,659,988])],wind=.1)
cue("SoulDive",.95,strikes=[(0,780,60,.32,.22)],wind=.4)
cue("SoulImpact",1.7,[(.04,440,.5,.25)],[(0,220,42,.31,.32),(.18,100,38,.24,.12)])
cue("DollAwaken",1.6,strikes=[(i,h,70,.039,.65) for i,h in [(0,220),(.21,302),(.56,142),(1,180)]])
cue("DollEscape",3.1,strikes=[(i*.24,160+i%2*41,48,.056,.7) for i in range(12)])
cue("SoulFade",1.2,[(0,494,.35,.6),(0,330,.4,.6)],[(0,440,70,.35,.14)])
cue("TitleReveal",3.5,[(i*.19,h,1,.8) for i,h in enumerate([146.83,220,293.66,440,554.37,659.26,880,1174.66])],wind=.04)