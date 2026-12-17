"""Original procedural orchestration and Foley stems, no samples or external inputs."""
from pathlib import Path
import numpy as np
from scipy.signal import butter, sosfilt
from scipy.io.wavfile import write

out=Path("Assets/Sounds/Finale")
out.mkdir(exist_ok=True,parents=True)
R=44100
rng=np.random.default_rng(1861)
OLD_FINALE=[0,1.1,2,3.2,4.5,5.3,6.5,7.4,8.5,9.5,10.5,11.5,13,14.5,15.5,16.5,17.5,19.5,22]
NEW_FINALE=[0,1.6,3.0,4.6,6.3,7.7,9.3,10.7,12.2,13.7,15.1,16.6,18.6,20.6,22.1,23.6,25.1,27.4,30.0]
def map_t(old_t):
    return float(np.interp(old_t,OLD_FINALE,NEW_FINALE)) if old_t<=22 else 30.0+(old_t-22)
def map_d(old_t,old_d):
    return max(0.05,map_t(old_t+old_d)-map_t(old_t))
def start(seconds):
    global bus
    bus=np.zeros(round(R*seconds))
def note(at,f,d,v,kind="bell",end=None):
    i=round(at*R)
    if i>=len(bus):return
    x=np.arange(min(len(bus)-i,round(d*R)))/R
    u=x/d
    a=2*np.pi*(f*x+((end or f)-f)*x*u/2)
    env=np.sin(np.pi*u)**.65
    if kind=="pad":
        y=sum(np.sin(a*k+.12*np.sin(30*x)+w*x)/k**1.65 for k in range(1,6) for w in (-2.2,2.2))*.5
    elif kind=="bell":
        y=np.sin(a)+.32*np.sin(a*2.004)+.14*np.sin(a*3.01)+.05*np.sin(a*5.2)
        env=(1-np.exp(-x/.009))*np.exp(-4*u)*(1-u)
    else:
        z=sosfilt(butter(3,min(f*6+200,12000),fs=R,output="sos"),rng.normal(size=len(x)))
        z/=np.std(z)
        y=z if kind=="air" else np.tanh(1.4*np.sin(a+1.6*np.sin(a*.47))+.55*z)
        if kind=="hit": env=(1-np.exp(-x/.003))*np.exp(-6*u)*(1-u)
        if kind=="roar": y*=.77+.23*np.sin(x*95)
    bus[i:i+len(x)]+=y*v*env
def chord(t,notes,d,v):
    for k,m in enumerate(notes):
        f=440*2**((m-69)/12)
        note(t,f,d,v,"pad")
        note(t+k*.106,2*f,d*.86,v*.54)
def finish(name,quiet=False):
    y=bus.copy()
    for lag,gain in ((.067,.18),(.148,.13),(.287,.08)):
        k=int(R*lag)
        y[k:]+=bus[:-k]*gain
    t=np.arange(len(y))/R
    if quiet:
        duck_t=[map_t(x) for x in [0,3.32,3.55,4.15,4.32,8.09,8.22,8.49,8.51,9.74,10.4,11,22]]
        y*=np.interp(t,duck_t,[1,1,.04,.04,1,1,0,0,1,1,.05,.55,1])
    y*=np.clip((len(y)/R-t)/.16,0,1)
    y=np.tanh(.165*y/y.std())*.91
    assert np.isfinite(y).all() and .06<y.std()<.22 and abs(y).max()<.93
    write(out/("Finale"+name+".wav"),R,(32767*y).astype("<i2"))
    print(name,len(y)/R,round(y.std(),3))
start(30)
for at,p,d,g in [(0,[33,40,45],3.5,.4),(1.9,[57,64,71],1.7,.45),(4.17,[29,36,41,47],2.7,.48),(6,[28,35,41,44],2.4,.62),(8.5,[33,45,52,59,64],1.94,.88),(10.6,[48,55,64],2.6,.25),(12.5,[41,48,57,64],2.7,.28),(14.5,[43,50,59,62],2.53,.41),(16.5,[45,52,60,64],2.2,.5),(18.23,[41,48,57,60],1.8,.52),(19.53,[43,50,59],1,.5),(20.32,[36,48,55,64,67,72],1.68,.79)]:
    chord(map_t(at),p,map_d(at,d),g)
for j in range(12):
    t0=6+.17*j
    note(map_t(t0),[110,164.81,116.54,138.59][j%4],map_d(t0,.24),.38)
for j,f in enumerate([220,329.63,440,523.25,659.26,987.77,880,1318.5,1046.5,880,784,659,587,523,659,784,880,988,1175,1318]):
    t0=10.65+j*.46
    note(map_t(t0),f,map_d(t0,1.85),.38)
for j in range(16):
    t0=16.5+.235*j
    note(map_t(t0), [130.81,196,261.63,329.63,174.61,220,293.66,392][j%8],map_d(t0,.5),.52)
finish("Score",True)
start(32)
for j,c in enumerate([[48,55,64,71],[43,50,59,67],[45,52,60,64],[41,48,57,64],[48,55,62,67],[40,47,55,64],[41,48,57,60],[43,50,59,62]]):
    chord(j*4,c,4,.38)
    for i,k in enumerate([0,2,3,1,2,0]):
        note(4*j+i*.58,880*2**((c[k]-69)/12),2.2,.22)
finish("VictoryLoop")
start(2)
chord(0,[48,55,64,72],2,.5)
finish("Resolve")
start(30)
for at,f,e,d,v,k in [(0,152,40,1.98,.3,'roar'),(1.78,180,47,.53,.79,'hit'),(2,92,755,1.16,.32,'air'),(3.23,780,40,.4,.4,'hit'),(3.54,130,45,.5,.64,'roar'),(4.2,150,38,.79,.83,'hit'),(4.5,61,143,.65,.5,'roar'),(5.35,85,39,1.37,.53,'roar'),(6.5,270,60,1.75,.27,'roar'),(7.36,102,670,.91,.49,'roar'),(8.5,200,32,1.43,1,'hit'),(8.53,85,50,1.2,.48,'air'),(9.5,590,93,.69,.48,'air'),(10.45,450,143,1.2,.22,'air'),(12.65,85,330,1.02,.21,'air'),(14.5,130,100,1.8,.38,'air'),(16.44,90,343,1.5,.32,'roar'),(18.9,445,70,1.23,.44,'air'),(20.32,161,31,1.3,.83,'hit')]:
    note(map_t(at),f,map_d(at,d) if k in ('roar','air') else d,v,k,e)
for a in [4.43,6.54,8.59,9.54]:
    for j in range(12):note(map_t(a+j*.037),rng.uniform(140,1700),.21,.19,'hit',80)
for a in [1,13.19,14.31]:
    for delta in [0,.17]:note(map_t(a)+delta,76,.43,.73,'hit',36)
run_start,run_end=map_t(17.3),map_t(19.5)
for j in range(int((run_end-run_start)/.19)):note(run_start+.19*j,86,.22,.39,'hit',58)
for a in [2,10.5,13.1,16.64,20.32,21.06]:
    for i,f in enumerate([659,988,1318,1760]):note(map_t(a)+i*.065,f,1.24,.18)
finish("Foley",True)
start(30)
for a,d,f in [(0,3.6,56),(4.2,4,22),(8.5,2,80),(10.6,4,48),(14.4,7.5,165)]:
    note(map_t(a),f,map_d(a,d),.25,"air")
for a in (15.16,15.44,16.31,17.15):
    note(map_t(a),2150,.17,.14,"bell",3400)
finish("Air",True)
