"""render.py SHOT OUTDIR [--res WxH] [--spp N] [--frames a,b,c | --shard i/n] — resumable"""
import sys,os,argparse,time; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from shots import *
a=argparse.ArgumentParser(); a.add_argument("shot"); a.add_argument("out"); a.add_argument("--res",default="1280x720"); a.add_argument("--spp",type=int); a.add_argument("--frames"); a.add_argument("--shard",default="0/1"); a.add_argument("--noblur",action="store_true"); a.add_argument("--step",type=int,default=1); a.add_argument("--uidir",default="ui"); a=a.parse_args()
s=reset(); d=SHOTS[a.shot](); n=d["n"]; cfg=dict(d["cfg"]); 
if a.spp: cfg["spp"]=a.spp
settings(tuple(map(int,a.res.split("x"))),blur=not a.noblur,**cfg); s.frame_start=0; s.frame_end=n-1
fr=[int(x) for x in a.frames.split(",")] if a.frames else None
i,k=map(int,a.shard.split("/")); fr=fr if fr is not None else list(range(n))[i*n//k:(i+1)*n//k:a.step]
need=sorted({g for f in fr for g in(f-1,f,f+1)}) 
for o in d["mov"]: o.rotation_mode='QUATERNION'
prev={}
for f in need:
    d["xf"](f)
    for o in d["mov"]:
        if o.name in prev and prev[o.name].dot(o.rotation_quaternion)<0: o.rotation_quaternion=-o.rotation_quaternion
        prev[o.name]=o.rotation_quaternion.copy()
        o.keyframe_insert("location",frame=f); o.keyframe_insert("rotation_quaternion",frame=f)
        if o.type=='CAMERA': o.data.dof.keyframe_insert("focus_distance",frame=f)
    for o in d.get("lights",[]): o.data.keyframe_insert("energy",frame=f)
for ac in bpy.data.actions:
    for ly in ac.layers:
        for st in ly.strips:
            for cb in st.channelbags:
                for fc in cb.fcurves:
                    for kp in fc.keyframe_points: kp.interpolation='LINEAR'
os.makedirs(a.out,exist_ok=True)
for f in fr:
    p=f"{a.out}/{a.shot}_{f:04d}.png"
    if os.path.exists(p) and not a.frames: continue
    t=time.time(); s.frame_set(f)
    if d["ui"]: screen(d["phone"],f"{a.uidir}/{a.shot}_{f:04d}.png")
    if d.get("me"): d["me"](f)
    s.render.filepath=p[:-4]+".tmp.png"; bpy.ops.render.render(write_still=True); os.rename(p[:-4]+".tmp.png",p); print("DONE",a.shot,f,round(time.time()-t,1),flush=True)
