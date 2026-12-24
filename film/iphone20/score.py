"""Original score + foley, synthesized. 30 s, 120 bpm grid (cuts land on beats). usage: score.py out.wav"""
import numpy as np, sys, wave
from scipy.signal import butter,sosfilt,fftconvolve
sr=48000; N=sr*30; rng=np.random.default_rng(4); L=np.zeros((N+sr*4,2)); WET=np.zeros_like(L)
fq=lambda m:440*2**((m-69)/12)
def filt(x,f,kind,o=2): return sosfilt(butter(o,np.array(f)/(sr/2),kind,output='sos'),x)
def add(x,t,g=1.,pan=0.,wet=.2):
    i=int(t*sr); j=min(len(L),i+len(x)); x=x[:j-i]*g; s=np.c_[x*np.cos((pan+1)*np.pi/4),x*np.sin((pan+1)*np.pi/4)]*1.3; L[i:j]+=s*(1-wet*.4); WET[i:j]+=s*wet
def T(d): return np.arange(int(d*sr))/sr
def pad(ms,t,d,g,cut=900,a=.8,r=1.2):
    x=T(d+r); e=np.minimum(1,x/a)*np.clip((d+r-x)/r,0,1)
    for m in ms:
        for dt,p in((-.06,-.7),(.05,.7),(0,0)):
            s=sum(np.sin(2*np.pi*fq(m+dt)*k*x+rng.uniform(0,6))/k**1.25 for k in range(1,9)); add(filt(s,cut,'low')*e,t,g/len(ms),p,.55)
def pluck(m,t,g=.12,pan=0): x=T(1.4); add((np.sin(2*np.pi*fq(m)*x+1.6*np.exp(-x*14)*np.sin(4*np.pi*fq(m)*x))*np.exp(-x*4.2))*np.minimum(1,x*400),t,g,pan,.6)
def kick(t,g=.6): x=T(.5); add(np.sin(2*np.pi*(46*x+ (110/28)*(1-np.exp(-28*x))))*np.exp(-x*8.5)+.12*np.exp(-x*400),t,g,0,.05)
def sub(m,t,d,g=.25): x=T(d); add(np.tanh(1.5*np.sin(2*np.pi*fq(m)*x))*np.minimum(1,x*60)*np.clip((d-x)*18,0,1),t,g,0,0)
def hat(t,g=.05,d=60): x=T(.12); add(filt(rng.normal(size=len(x)),7500,'high')*np.exp(-x*d),t,g,rng.uniform(-.4,.4),.1)
def clap(t,g=.16): x=T(.3); n=filt(rng.normal(size=len(x)),[900,4200],'band'); add(n*(np.exp(-x*22)+.6*np.exp(-np.abs(x-.012)*300)),t,g,.05,.45)
def boom(t,g=.9): x=T(3.); add(np.sin(2*np.pi*(30*x+(60/6)*(1-np.exp(-6*x))))*np.exp(-x*1.7)+.25*filt(rng.normal(size=len(x)),220,'low')*np.exp(-x*4),t,g,0,.5)
def riser(t,d,g=.22): x=T(d); n=rng.normal(size=len(x)); y=filt(n,[600,5000],'band')*(x/d)**3; add(y,t,g,0,.4)
def whoosh(t,d,g=.2,p0=-.7,p1=.7,f=(300,2400)): 
    x=T(d); n=filt(rng.normal(size=len(x)),f,'band')*np.sin(np.pi*np.clip(x/d,0,1))**2.2; k=8; c=len(x)//k
    for i in range(k): 
        w=np.zeros_like(n); w[i*c:(i+1)*c]=1; w=np.convolve(w,np.ones(480)/480,'same'); add(n*w,t,g,p0+(p1-p0)*i/k,.2)
def thud(t,g,f=70,n=.5,d=16): x=T(.4); add(np.sin(2*np.pi*(f*x+1.2*(1-np.exp(-30*x))))*np.exp(-x*d)+n*filt(rng.normal(size=len(x)),700,'low')*np.exp(-x*30),t,g,0,.12)
def tick(t,g=.1,f=2600): x=T(.05); add(np.sin(2*np.pi*f*x)*np.exp(-x*170)+.4*filt(rng.normal(size=len(x)),2500,'high')*np.exp(-x*300),t,g,0,.15)
def chime(t,g=.12): pluck(83,t,g,.2); pluck(88,t+.09,g,.3)
C=[(38,[57,62,66,69]),(35,[54,59,62,66]),(43,[55,59,62,69]),(33,[52,57,61,64])]  # D  Bm  G  A
# --- cold open (0-5.5): dark drone, light sweeps
pad([38,45,50],0,5.2,.20,420,1.5,.5); pad([62,69],1.5,3.6,.07,1400,1.5,.5)
boom(0,.55); whoosh(.4,2.4,.10,-.8,.8,(900,6000)); boom(3.0,.65); whoosh(3.1,2.,.09,.8,-.8,(900,6000)); [tick(3.0+k*.5,.05,1800) for k in range(5)]; riser(3.9,1.6,.22)
# --- groove (5.5-25.5)
boom(5.5,.7); t0=5.5; mel=[74,78,81,78,86,81,78,74,73,78,81,85,83,81,78,76]
for b in range(40):
    t=t0+b*.5; half=16<=t<18.6
    r,ch=C[(b//4)%4]
    if b%4==0: pad(ch,t,1.9,.15 if not half else .2,1500 if not half else 700,.15,.5)
    if not half:
        kick(t,.55 if b%2==0 else .40); hat(t+.25,.055,45); hat(t+.125,.02);hat(t+.375,.025)
        if b%2: clap(t)
        sub(r,t+.02,.22,.2); sub(r,t+.27,.2,.16)
        for q in(0,.25): 
            if (b*2+int(q*4))%16 not in(3,6,11,14): pluck(mel[(b*2+int(q*4))%16],t+q,.075,.5*(-1)**b)
# --- foley, synced to picture (24 fps)
F=lambda s,f:s/24+f/24
tick(F(132,0),.06); chime(F(132,14),.10); thud(F(132,46),.10,180,.3,40); whoosh(F(132,46),.5,.05,0,.2,(1500,6000))
for f in(9,39): tick(F(228,f),.05,1500); whoosh(F(228,f),.4,.035,0,0,(2500,8000))
for k in range(6): thud(13.0+k*.526,.13,95,.9,30)                    # footsteps
E2=dict(hit=[float(a) for a in sys.argv[2].split(",")] if len(sys.argv)>2 else [32/24,52/24,56/24])
whoosh(16.0,1.3,.20,-.8,.1,(200,1400))
for i,h in enumerate(E2["hit"]): thud(16+h,[.62,.30,.16,.1][min(i,3)],62,.9,13); whoosh(16+h,.25,.05,0,0,(300,1500))
chime(F(384,74),.12); riser(18.0,.7,.10)
whoosh(20.5,1.4,.17,.8,0,(500,3000)); x=T(1.45); add(filt(rng.normal(size=len(x)),[700,2600],'band')*(1-x/1.45)**1.5,20.5,.05,.3,.1); tick(21.93,.07,900)
tick(23.0,.04); riser(24.3,1.2,.2)
# --- hero (25.5-30)
boom(25.5,.95); pad([38,45,50,57,62,66],25.5,3.3,.27,1700,.25,1.); pluck(74,25.5,.12);pluck(78,26.5,.1,.3);pluck(81,27.,.1,-.3)
chime(25.5+54/24,.13); boom(27.75,.45); pluck(86,28.25,.09,.2); pluck(90,28.75,.07,-.2)
ir=rng.normal(size=(int(sr*2.6),2))*np.exp(-np.arange(int(sr*2.6))/sr*2.4)[:,None]; ir=np.c_[filt(ir[:,0],5200,'low'),filt(ir[:,1],5200,'low')]; ir/=np.sqrt((ir**2).sum(0))
M=(L+.55*np.c_[fftconvolve(WET[:,0],ir[:,0]),fftconvolve(WET[:,1],ir[:,1])][:len(L)])[:N]
M=np.c_[filt(M[:,0],28,'high'),filt(M[:,1],28,'high')]; M=np.tanh(M/np.abs(M).max()*2.0)*.86; M[-int(.7*sr):]*=np.linspace(1,0,int(.7*sr))[:,None]**1.5
w=wave.open(sys.argv[1],"wb"); w.setnchannels(2); w.setsampwidth(2); w.setframerate(sr); w.writeframes((M*32767).astype('<i2').tobytes())
print("rms per 2.5s",[round(float(np.sqrt((M[i:i+int(2.5*sr)]**2).mean())),3) for i in range(0,N,int(2.5*sr))])
