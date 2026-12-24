"""Rigid phone thrown onto a soft cushion: penalty contacts, RK-free semi-implicit Euler."""
import numpy as np
W,H,T=7.2,15.,.8
def q2m(q):
    w,x,y,z=q; return np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
def qmul(a,b):
    w,x,y,z=a;W_,X,Y,Z=b; return np.array([w*W_-x*X-y*Y-z*Z,w*X+x*W_+y*Z-z*Y,w*Y-x*Z+y*W_+z*X,w*Z+x*Y-y*X+z*W_])
def run(p,v,q,w,h,tmax=2.4,dt=1/6000,m=210.,k=5200.,c=62.,mu=.55,g=981.):
    a=np.linspace(0,2*np.pi,28,endpoint=False); e=lambda x:np.sign(x)*np.abs(x)**.35
    P=np.array([(e(np.cos(t))*(W/2-.15)*s,e(np.sin(t))*(H/2-.15)*s,z) for t in a for s in(1,.55) for z in(-T/2,T/2)])
    I=m/12*np.array([H*H+T*T,W*W+T*T,W*W+H*H]); p,v,q,w=[np.array(x,float) for x in(p,v,q,w)]; q/=np.linalg.norm(q); O=[]
    for i in range(int(tmax/dt)):
        R=q2m(q); r=P@R.T; x=p+r; d=h(x[:,0],x[:,1])-x[:,2]; F=np.array([0,0,-m*g]); L=np.zeros(3); hit=d>0
        if hit.any():
            vv=v+np.cross(w,r[hit]); dd=d[hit]; fn=np.maximum(k*dd*(1+dd*.9)*1.+c*-vv[:,2]*np.minimum(dd*3,1)*6,0)
            vt=vv.copy(); vt[:,2]=0; s=np.linalg.norm(vt,axis=1,keepdims=True); ft=-mu*fn[:,None]*vt/np.maximum(s,6.)
            f=ft; f[:,2]=fn; F=F+f.sum(0); L=np.cross(r[hit],f).sum(0)-w*m*2.0
        v=v+F/m*dt; Ii=R@np.diag(1/I)@R.T; w=w+Ii@(L-np.cross(w,R@(I*(R.T@w))))*dt
        p=p+v*dt; q=q+.5*dt*qmul(np.r_[0,w],q); q/=np.linalg.norm(q)
        if i%10==0: O.append(np.r_[i*dt,p,q])
    return np.array(O)
