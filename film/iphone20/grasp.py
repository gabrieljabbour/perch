"""Solve a phone grip: fingers touch the glass, nothing penetrates it. Writes grasp.npz."""
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from kit import *
from scipy.optimize import least_squares
reset(); h=Hand(); BND=np.array([W/2,H/2,T/2]); r=.34
def sdf(p):
    q=np.abs(p)-(BND-r); return np.linalg.norm(np.maximum(q,0),axis=1)+np.minimum(q.max(1),0)-r
idx={n:i for i,n in enumerate(h.names)}
def pad(f):   # palm-side fingertip vertices
    w=h.Wt[:,idx[f+"-phalanx-distal"]]+h.Wt[:,idx[f+"-tip"]]; c=(h.J[f+"-tip"]+h.J[f+"-phalanx-distal"])/2
    s=np.where(w>.6)[0]; n=np.array((0,0,1.)) if f!="thumb" else np.array((-.8,.25,.55))
    return s[np.argsort(-(h.V[s]-c)@n)[:12]]
def grp(n):
    if 'thumb' in n: return 1 if 'metacarpal' in n else 2
    return 0 if ('metacarpal' in n or 'wrist' in n or 'proximal' in n) else (3 if 'intermediate' in n else 4)
GR=np.array([grp(h.names[i]) for i in h.Wt.argmax(1)])
def topo(p):
    '''depth past the side of the phone each hand part is allowed to occupy'''
    m=.04; back=p[:,2]+T/2+m; front=T/2+m-p[:,2]; right=W/2+m-p[:,0]; left=p[:,0]+W/2+m; low=p[:,1]+H/2
    d=np.select([GR==0,GR==1,GR==2,GR==3],[back,np.minimum(back,right),np.minimum(right,front),np.minimum(left,back)],np.minimum(left,front))
    d=np.minimum(np.minimum(d,right),np.minimum(left,low)); return np.maximum(d,0)
PAD={f:pad(f) for f in FING+["thumb"]}
palm=np.where((h.V[:,1]>1.5)&(h.V[:,1]<8)&(h.V[:,2]>.5)&(h.Wt[:,[idx[n] for n in h.names if 'thumb' in n]].sum(1)<.2))[0]
N0=np.array([4.6,-7.4,-3.2, 0,-.15,.72]+[35,45,25,0, 40,50,28,0, 45,50,28,0, 45,50,28,0]+[10,10,15,20],float)
SC=np.array([1,1,1,.25,.25,.3]+[18,18,12,5]*4+[14,14,14,16],float)
LO=np.array([-6,-13,-6,-.5,-.6,.2]+[-5,5,2,-9]*4+[-50,-45,-15,-10],float); HI=np.array([8,2,-1,.6,.6,1.35]+[85,105,62,9]*4+[45,45,50,65],float)
def M(x): return np.array(Matrix.Translation(x[:3])@Euler(x[3:6]).to_matrix().to_4x4())
def pose(x): return {"index":x[6:10],"middle":x[10:14],"ring":x[14:18],"pinky":x[18:22],"thumb":x[22:26]}
def wv(x): m=M(x); return h.verts(pose(x))@m[:3,:3].T+m[:3,3]
def fit(tg,x0,free,wt=1.):
    def res(y):
        x=x0.copy(); x[free]=y; v=wv(x); d=sdf(v); R=[5*topo(v)]
        for f_,(p,w) in tg.items():
            f=f_ if f_=="thumb" else f_+"-finger"
            c=v[PAD[f]].mean(0); R+=[w*(c-np.where(np.isnan(p),c,p)),2.5*np.sort(np.abs(d[PAD[f]]))[:4]]
        R.append([1.2*(np.sort(d[palm])[:20].mean())]); R.append(.10*wt*(x-N0)/SC); return np.concatenate([np.ravel(a) for a in R])
    s=least_squares(res,x0[free],bounds=(LO[free],HI[free]),diff_step=1e-3,x_scale=SC[free],max_nfev=60); x=x0.copy(); x[free]=s.x
    v=wv(x); print("cost",round(s.cost,3),"pen",round(topo(v).max(),3),{f:v[PAD[f]].mean(0).round(1).tolist() for f in PAD}); return x
n=np.nan
side=lambda y:(np.array([-W/2-.08,y,.05]),.7)
g=fit({"index":side(2.6),"middle":side(.7),"ring":side(-1.2),"pinky":side(-3.0),"thumb":(np.array([2.3,.5,T/2+.1]),.5)},N0.copy(),np.arange(26))
th=np.arange(22,26); LO[th]=(-60,-80,-25,-20); HI[th]=(60,60,70,85); out={"grip":g}
for k,p in {"lo":(1.3,-2.4,T/2+.05),"hi":(1.9,.9,T/2+.05),"mid":(1.4,0.,T/2+.05),"lift_hi":(2.1,.7,T/2+1.0),"lift_lo":(1.5,-2.0,T/2+1.0),"rest":(W/2-.1,1.2,T/2+.15)}.items(): out[k]=fit({"thumb":(np.array(p),3.)},g.copy(),th,.12)
np.savez(os.path.join(ASSETS,"grasp.npz"),**out)
