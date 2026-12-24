"""Shared scene kit: phone model, materials, hand, camera helpers. 1 Blender unit = 1 cm."""
import bpy, math, os, numpy as np
from mathutils import Vector, Matrix, Euler
ASSETS=os.environ.get("FILM_ASSETS","assets")
W,H,T=7.2,15.0,0.80           # phone size, cm
RC=1.62; NC=2.45               # corner extent / superellipse exponent
BAND=0.105

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    return bpy.context.scene

# ---------- materials ----------
def mat(name,**k):
    m=bpy.data.materials.new(name); 
    b=m.node_tree.nodes.get("Principled BSDF")
    if b is None:
        m.use_nodes=True; b=m.node_tree.nodes["Principled BSDF"]
    for key,v in k.items():
        n=key.replace("_"," ")
        s=next(i for i in b.inputs if i.name.lower()==n.lower())
        s.default_value=(*v,1) if isinstance(v,(tuple,list)) and len(v)==3 and s.type=='RGBA' else v
    return m
def bsdf(m): return next(n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED')
def node(m,t,**k):
    n=m.node_tree.nodes.new(t)
    for a,v in k.items():
        if a.startswith("i_"): n.inputs[a[2:].replace("_"," ")].default_value=v
        else: setattr(n,a,v)
    return n
def link(m,a,b): m.node_tree.links.new(a,b)
def inp(m,n): return next(i for i in bsdf(m).inputs if i.name==n)
def ramp(m,fac,stops):
    r=node(m,"ShaderNodeValToRGB"); link(m,fac,r.inputs[0])
    e=r.color_ramp.elements
    while len(e)<len(stops): e.new(.5)
    for el,(p,c) in zip(e,stops): el.position=p; el.color=(*c,1)
    return r.outputs[0]
def noise(m,scale,detail=4,rough=.5,stretch=None,coord="Object",dist=0):
    tc=node(m,"ShaderNodeTexCoord"); v=tc.outputs[coord]
    if stretch:
        mp=node(m,"ShaderNodeMapping"); mp.inputs["Scale"].default_value=stretch; link(m,v,mp.inputs[0]); v=mp.outputs[0]
    n=node(m,"ShaderNodeTexNoise"); n.inputs["Scale"].default_value=scale; n.inputs["Detail"].default_value=detail
    n.inputs["Roughness"].default_value=rough; n.inputs["Distortion"].default_value=dist
    link(m,v,n.inputs["Vector"]); return n.outputs["Fac"] if "Fac" in n.outputs else n.outputs[0]
def bump(m,h,strength=.2,dist=.02):
    b=node(m,"ShaderNodeBump"); b.inputs["Strength"].default_value=strength; b.inputs["Distance"].default_value=dist
    prev=inp(m,"Normal")
    if prev.is_linked: link(m,prev.links[0].from_socket,b.inputs["Normal"])
    link(m,h,b.inputs["Height"]); link(m,b.outputs[0],prev)

# ---------- mesh helpers ----------
def obj(name,verts,faces,mats=(),fm=None,smooth=True,parent=None):
    me=bpy.data.meshes.new(name); me.from_pydata([tuple(v) for v in verts],[],faces); 
    for m in mats: me.materials.append(m)
    if fm is not None: me.polygons.foreach_set("material_index",fm)
    if smooth: me.polygons.foreach_set("use_smooth",[True]*len(me.polygons))
    me.update(); o=bpy.data.objects.new(name,me); bpy.context.scene.collection.objects.link(o)
    if parent: o.parent=parent
    return o
def ring(w,h,r,n=NC,k=20,st=8):
    """rounded-rect outline, constant point count"""
    r=max(min(r,w/2-1e-3,h/2-1e-3),1e-3); P=[]
    arcs=[]
    for q in range(4):
        a=np.linspace(0,math.pi/2,k)
        c=np.abs(np.cos(a))**(2/n)*r; s=np.abs(np.sin(a))**(2/n)*r
        cx,cy=w/2-r,h/2-r
        arcs.append([np.c_[cx+c,cy+s],np.c_[-cx-s,cy+c],np.c_[-cx-c,-cy-s],np.c_[cx+s,-cy-c]][q])
    for q in range(4):
        P+=list(arcs[q]); a,b=arcs[q][-1],arcs[(q+1)%4][0]
        P+=[a+(b-a)*t for t in np.linspace(0,1,st+1)[1:-1]]
    return np.array(P)
def loft(name,rings,mats,rm,cap0=True,cap1=True,cm=(0,0),parent=None):
    """rings: list of (outline Nx2, z)"""
    n=len(rings[0][0]); V=[];F=[];M=[]
    for o,z in rings: V+=[(p[0],p[1],z) for p in o]
    for i in range(len(rings)-1):
        for j in range(n):
            a=i*n+j;b=i*n+(j+1)%n; F.append((a,b,b+n,a+n)); M.append(rm[i])
    if cap0: F.append(tuple(range(n-1,-1,-1))); M.append(cm[0])
    if cap1: F.append(tuple(range((len(rings)-1)*n,len(rings)*n))); M.append(cm[1])
    return obj(name,V,F,mats,M,parent=parent)
def rrbox(name,w,h,d,r,bev,mt,z0=0,parent=None,n=2.3,steps=8):
    R=[(ring(w,h,r,n),z0)]
    for t in np.linspace(0,math.pi/2,steps):
        i=bev*(1-math.cos(t)); R.append((ring(w-2*i,h-2*i,r-i,n),z0+d-bev+bev*math.sin(t)))
    if bev>.05: R+=[(ring(w-2*(bev+e),h-2*(bev+e),max(r-bev-e,.05),n),z0+d) for e in(.004,.03,.06)]
    return loft(name,R,[mt],[0]*(len(R)-1),parent=parent)
def lathe(name,prof,mats,rm,seg=72,parent=None,loc=(0,0,0)):
    V=[];F=[];M=[]
    for r,z in prof: V+=[(r*math.cos(2*math.pi*j/seg),r*math.sin(2*math.pi*j/seg),z) for j in range(seg)]
    for i in range(len(prof)-1):
        for j in range(seg):
            a=i*seg+j;b=i*seg+(j+1)%seg;F.append((a,b,b+seg,a+seg));M.append(rm[i] if isinstance(rm,(list,tuple)) else rm)
    o=obj(name,V,F,mats,M,parent=parent);o.location=loc;return o

# ---------- phone ----------
def titanium(name="titanium",col=(.60,.555,.50),rough=.27,stretch=(1,1,60)):
    m=mat(name,Base_Color=col,Metallic=1.0,Roughness=rough)
    f=noise(m,14,3,.6,stretch=stretch)
    mr=node(m,"ShaderNodeMapRange"); link(m,f,mr.inputs[0]); mr.inputs[3].default_value=rough-.07; mr.inputs[4].default_value=rough+.09
    link(m,mr.outputs[0],inp(m,"Roughness")); bump(m,f,.05,.002); return m
class Phone: pass
def phone(name="phone",color=(.012,.030,.085),emit=2.2):
    P=Phone(); root=bpy.data.objects.new(name,None); bpy.context.scene.collection.objects.link(root); P.root=root
    # display: UI image under a clear coat
    disp=mat("display",Base_Color=(.004,.004,.005),Roughness=.25,Coat_Weight=1.0,Coat_Roughness=.015,Coat_IOR=1.52,Specular_IOR_Level=.3)
    tc=node(disp,"ShaderNodeTexCoord"); mp=node(disp,"ShaderNodeMapping"); mp.inputs["Scale"].default_value=(1/W,1/H,1); mp.inputs["Location"].default_value=(.5,.5,0)
    link(disp,tc.outputs["Object"],mp.inputs[0]); im=node(disp,"ShaderNodeTexImage",extension='CLIP',interpolation='Cubic'); link(disp,mp.outputs[0],im.inputs[0])
    link(disp,im.outputs[0],inp(disp,"Emission Color")); inp(disp,"Emission Strength").default_value=emit
    P.im=im; P.emit=inp(disp,"Emission Strength")
    back=mat("backglass",Base_Color=color,Metallic=.55,Roughness=.38,Coat_Weight=1.0,Coat_Roughness=.02,Coat_IOR=1.55)
    ti=titanium(); dark=mat("gap",Base_Color=(.01,.01,.01),Roughness=.6)
    P.back,P.ti=back,ti
    hz=T/2; A=.50; B=hz-BAND; ne=2.15
    def glass(sgn):
        R=[(ring(W-.016,H-.016,RC-.008),sgn*(BAND-.02))]
        for t in np.linspace(0,math.pi/2,22):
            i=A*(1-math.cos(t)**(2/ne)); z=BAND+.006+(B-.006)*math.sin(t)**(2/ne)
            R.append((ring(W-.008-2*i,H-.008-2*i,RC-.004-i*.8),sgn*z))
        for i in (.8,1.4,2.2): R.append((ring(W-2*i,H-2*i,max(RC-i*.8,.3)),sgn*hz))
        return R
    f=loft("front",glass(1),[disp],[0]*40,cap0=False,parent=root)
    b=loft("rear",glass(-1)[::-1],[back],[0]*40,cap1=False,parent=root)
    z=BAND; R=[(ring(W-.06,H-.06,RC-.03),-z),(ring(W-.012,H-.012,RC-.006),-z),(ring(W,H,RC),-z+.012),(ring(W,H,RC),z-.012),(ring(W-.012,H-.012,RC-.006),z),(ring(W-.06,H-.06,RC-.03),z)]
    loft("band",R,[ti],[0]*5,cap0=False,cap1=False,parent=root)
    # solid-state buttons: hairline pill outline, flush pad
    padm=titanium("pad",(.66,.61,.55),.20)
    def pill(x,y,l,rot,w=.125,m=padm):
        o=rrbox("btn",l,w,.012,w/2,.006,m,parent=root,n=2)
        g=rrbox("btng",l+.022,w+.022,.004,(w+.022)/2,.001,dark,parent=root,n=2)
        for q,off in((o,-.001),(g,-.0005)):
            q.matrix_local=Matrix.Translation((x,y,0))@rot@Matrix.Translation((0,0,off))
    RX=Matrix.Rotation(math.pi/2,4,'Y')@Matrix.Rotation(math.pi/2,4,'Z'); LX=Matrix.Rotation(-math.pi/2,4,'Y')@Matrix.Rotation(math.pi/2,4,'Z')
    pill(W/2,2.6,1.75,RX); pill(W/2,-2.7,1.9,RX,m=mat("camctl",Base_Color=(.05,.05,.055),Roughness=.08,Coat_Weight=1.))
    pill(-W/2,4.3,.85,LX); pill(-W/2,2.75,1.25,LX); pill(-W/2,1.2,1.25,LX)
    BT=Matrix.Rotation(math.pi/2,4,'X')
    pill(0,-H/2,.88,BT,w=.12,m=dark)
    for s in(-1,1):
        for i in range(5): pill(s*(1.05+i*.21),-H/2,.075,BT,w=.074,m=dark)
    # antenna breaks
    for x,y,r in((W/2,5.5,RX),(-W/2,5.5,LX),(W/2,-5.5,RX),(-W/2,-5.5,LX)):
        o=rrbox("ant",.055,.2,.004,.004,.001,dark,parent=root); o.matrix_local=Matrix.Translation((x,y,0))@r
    # ---- titanium camera plateau (on the rear, -Z)
    cam=bpy.data.objects.new("cam",None); bpy.context.scene.collection.objects.link(cam); cam.parent=root
    cam.matrix_local=Matrix.Translation((0,H/2-2.42,-hz+.01))@Matrix.Rotation(math.pi,4,'Y')   # local +Z = out of back, +X = phone -X
    pm=titanium("plateau",(.57,.53,.48),.30,(1,60,1))
    plat=rrbox("plateau",6.42,3.98,.20,1.45,.10,pm,parent=cam,n=2.5)
    ringm=mat("ring",Base_Color=(.78,.74,.69),Metallic=1.,Roughness=.12)
    blk=mat("barrel",Base_Color=(.006,.006,.007),Roughness=.35)
    blk2=mat("barrel2",Base_Color=(.02,.02,.022),Metallic=.6,Roughness=.25)
    el=mat("element",Base_Color=(.004,.005,.012),Roughness=.03,Coat_Weight=1.,Coat_Tint=(.45,.5,1.),Specular_IOR_Level=1.,Specular_Tint=(.35,.4,1.))
    el2=mat("element2",Base_Color=(.01,.004,.012),Roughness=.03,Coat_Weight=1.,Specular_IOR_Level=1.,Specular_Tint=(1.,.3,.75))
    gl=bpy.data.materials.new("cover"); gl.use_nodes=True; nt=gl.node_tree; nt.nodes.clear()
    o_=nt.nodes.new("ShaderNodeOutputMaterial"); mx=nt.nodes.new("ShaderNodeMixShader"); fr=nt.nodes.new("ShaderNodeFresnel"); fr.inputs[0].default_value=1.45
    tr=nt.nodes.new("ShaderNodeBsdfTransparent"); gg=nt.nodes.new("ShaderNodeBsdfGlossy"); gg.inputs["Roughness"].default_value=.01
    nt.links.new(fr.outputs[0],mx.inputs[0]);nt.links.new(tr.outputs[0],mx.inputs[1]);nt.links.new(gg.outputs[0],mx.inputs[2]);nt.links.new(mx.outputs[0],o_.inputs[0])
    def lens(x,y,r=.80):
        L=(x,y,.19)
        lathe("lring",[(r+.045,0),(r+.045,.10),(r+.03,.125),(r-.02,.135),(r-.05,.12),(r-.055,.05)],[ringm],0,parent=cam,loc=L)
        lathe("lbar",[(r-.05,.10),(r-.09,.07),(r-.17,.06),(r-.19,.0),(r-.30,-.02),(r-.32,-.08),(r-.42,-.10),(r-.44,-.15)],[blk,blk2],[0,0,1,0,1,0,0],parent=cam,loc=L)
        R=r-.42; prof=[(max(R*math.sin(a),1e-4),-.165+.13*math.cos(a)) for a in np.linspace(math.pi/2,0,12)]
        lathe("lel",prof,[el],0,parent=cam,loc=L)
        R2=R*.45; lathe("lel2",[(max(R2*math.sin(a),1e-4),-.075+.05*math.cos(a)) for a in np.linspace(math.pi/2,0,8)],[el2],0,parent=cam,loc=L)
        lathe("lcov",[(r-.05,.115),(.3,.118),(1e-4,.118)],[gl],0,parent=cam,loc=L)
    for i,(x,y) in enumerate([(2.02,.90),(2.02,-.98),(.22,-.04)]):
        cu=lathe("cut",[(1e-4,-.5),(.765,-.5),(.765,.6),(1e-4,.6)],[dark],0,parent=cam,loc=(x,y,0)); cu.hide_render=True; cu.hide_viewport=True
        b_=plat.modifiers.new("b","BOOLEAN"); b_.object=cu; b_.operation='DIFFERENCE'; b_.solver='EXACT'
    bpy.context.view_layer.update(); me=bpy.data.meshes.new_from_object(plat.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    plat.modifiers.clear(); plat.data=me; me.set_sharp_from_angle(angle=math.radians(35))
    lens(2.02,.90); lens(2.02,-.98); lens(.22,-.04)   # triangle, on phone-left seen from behind
    fl=mat("flash",Base_Color=(.9,.86,.72),Roughness=.25,Coat_Weight=1.)
    bump(fl,noise(fl,30,1),.4,.02)
    lathe("flash",[(.31,0),(.31,.02),(.28,.028),(1e-4,.034)],[ringm,fl],[0,0,1],parent=cam,loc=(-1.75,.95,.19))
    lathe("lidar",[(.31,0),(.31,.02),(.28,.028),(1e-4,.03)],[ringm,mat("lid",Base_Color=(.008,.008,.01),Roughness=.05,Coat_Weight=1.)],[0,0,1],parent=cam,loc=(-1.75,-.98,.19))
    lathe("mic",[(.06,0),(.06,.004),(1e-4,.004)],[dark],0,parent=cam,loc=(-1.75,.0,.20))
    # logo
    before=set(bpy.data.objects)
    bpy.ops.import_curve.svg(filepath=os.path.join(ASSETS,"apple.svg"))
    lg=[o for o in bpy.data.objects if o not in before and o.type=='CURVE'][0]
    lm=mat("logo",Base_Color=(.80,.82,.88),Metallic=1.,Roughness=.24)
    lg.data.materials.clear(); lg.data.materials.append(lm); lg.data.dimensions='2D'; lg.data.fill_mode='BOTH'; lg.data.resolution_u=24
    bpy.context.view_layer.update()
    bb=[Vector(c) for c in lg.bound_box]; lo=Vector(map(min,zip(*bb))); hi=Vector(map(max,zip(*bb))); s=1.55/(hi.y-lo.y); c=(lo+hi)/2
    lg.parent=root; lg.matrix_local=Matrix.Translation((0,-.55,-hz-.0025))@Matrix.Rotation(math.pi,4,'Y')@Matrix.Scale(s,4)@Matrix.Translation(-c)
    P.logo=lg
    return P
_cache={}
def screen(P,path):
    if path is None: P.emit.default_value=0; return
    old=P.im.image
    P.im.image=bpy.data.images.load(path,check_existing=False); P.im.image.colorspace_settings.name="sRGB"
    if old: bpy.data.images.remove(old)

# ---------- hand (WebXR generic hand, MIT) : numpy linear-blend skinning ----------
FING=["index-finger","middle-finger","ring-finger","pinky-finger"]
class Hand:
    def __init__(s,side="right",skin=(.60,.36,.25)):
        before=set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(ASSETS,side+".glb"))
        new=[o for o in bpy.data.objects if o not in before]
        arm=next(o for o in new if o.type=='ARMATURE'); me=next(o for o in new if o.type=='MESH' and 'hand' in o.name.lower())
        A=arm.matrix_world
        s.J={b.name:np.array(A@b.head_local)*100 for b in arm.data.bones}
        names=[g.name for g in me.vertex_groups]; s.names=names
        s.V=np.array([me.matrix_world@v.co for v in me.data.vertices])*100
        s.Wt=np.zeros((len(s.V),len(names)))
        for i,v in enumerate(me.data.vertices):
            for g in v.groups: s.Wt[i,g.group]=g.weight
        s.Wt/=s.Wt.sum(1,keepdims=True).clip(1e-9)
        faces=[tuple(p.vertices) for p in me.data.polygons]
        uv=me.data.uv_layers.active; uvs=[d.uv[:] for d in uv.data] if uv else None
        for o in new: bpy.data.objects.remove(o)
        # weld seams
        key={};mp=[];keep=[]
        for i,v in enumerate(np.round(s.V,4)):
            k=tuple(v)
            if k not in key: key[k]=len(keep);keep.append(i)
            mp.append(key[k])
        F=[tuple(mp[j] for j in f) for f in faces]; s.F=[f for f in F if len(set(f))==len(f)]
        s.V=s.V[keep]; s.Wt=s.Wt[keep]
        s.root=np.array(s.J["wrist"])
        # canonical frame: origin wrist, +Y toward fingers, +Z back of hand, +X toward thumb side
        y=s.J["middle-finger-phalanx-proximal"]-s.root; y/=np.linalg.norm(y)
        x=s.J["index-finger-phalanx-proximal"]-s.J["pinky-finger-phalanx-proximal"]; x-=y*(x@y); x/=np.linalg.norm(x)
        z=np.cross(x,y); s.R=np.stack([x,y,z]); s.V=(s.V-s.root)@s.R.T
        s.J={k:s.R@(v-s.root) for k,v in s.J.items()}
        s.side=side; s.mat=skinmat(skin)
        s.o=obj("hand_"+side,s.V,s.F,[s.mat]); m=s.o.modifiers.new("ss","SUBSURF"); m.levels=2; m.render_levels=2
        s.nails()
    def nails(s):
        from mathutils.bvhtree import BVHTree
        bpy.context.view_layer.update(); dg=bpy.context.evaluated_depsgraph_get(); bv=BVHTree.FromObject(s.o,dg)
        nm=mat("nail",Base_Color=(.74,.45,.36),Roughness=.3,Coat_Weight=.35,Coat_Roughness=.15)
        V=[];F=[];s.nj=[]
        for f in FING+["thumb"]:
            d0=s.J[f+"-phalanx-distal"]; tip=s.J[f+"-tip"]; y=tip-d0; y/=np.linalg.norm(y)
            up=np.array((0,0,-1.)) if f!="thumb" else np.array((.80,-.25,-.55))
            up=up-y*(up@y); up/=np.linalg.norm(up); x=np.cross(y,up)
            k=1.25 if f=="thumb" else (.82 if "pinky" in f else 1.)
            NU,NV=13,13; b=len(V)
            for i in range(NV):
                for j in range(NU):
                    u=j/(NU-1)*2-1; v=i/(NV-1)*2-1
                    # superellipse disc map
                    r=max(abs(u),abs(v)); 
                    if r>0:
                        n=2.8; l=(abs(u)**n+abs(v)**n)**(1/n); u,v=u*r/l,v*r/l
                    p=tip+y*(v*.62*k+.02)+x*(u*.50*k); h,_,_,_=bv.ray_cast(Vector(p+up*2),Vector(-up))
                    e=1-min(1,r)**6
                    q=(np.array(h) if h else p)+up*(.022*e-.012); V.append(q); s.nj.append(f+"-phalanx-distal")
            for i in range(NV-1):
                for j in range(NU-1): a=b+i*NU+j; F.append((a,a+1,a+NU+1,a+NU))
        s.NV=np.c_[np.array(V),np.ones(len(V))]
        s.no=obj("nails",V,F,[nm]); s.no.parent=s.o; m=s.no.modifiers.new("s","SUBSURF"); m.levels=1; m.render_levels=1
    def solve(s,pose):
        """pose: {finger:(mcp,pip,dip,spread)}, thumb:(flex_cmc,opp_cmc,mcp,ip) degrees; returns joint transforms"""
        D={n:np.eye(4) for n in s.names}
        def rot(M,p,axis,deg):
            R=np.array(Matrix.Rotation(math.radians(deg),4,Vector(axis))); A=np.eye(4);A[:3,3]=p;B=np.eye(4);B[:3,3]=-np.array(p)
            return M@A@R@B
        # palm lies on whichever side of +Z the thumb curls to
        sg=s.palm
        for f in FING:
            a,b,c,sp=pose.get(f.split("-")[0],(5,8,5,0))
            j=[s.J[f"{f}-phalanx-{k}"] for k in("proximal","intermediate","distal")]
            d=s.J[f+"-tip"]-j[0]; d/=np.linalg.norm(d); ax=np.cross(d,(0,0,sg)); ax/=np.linalg.norm(ax)
            M=rot(np.eye(4),j[0],(0,0,1),sp); M=rot(M,j[0],ax,a); D[f+"-phalanx-proximal"]=M
            M=rot(M,j[1],ax,b); D[f+"-phalanx-intermediate"]=M
            M=rot(M,j[2],ax,c); D[f+"-phalanx-distal"]=M; D[f+"-tip"]=M
        a,o,b,c=pose.get("thumb",(0,0,5,5))
        j=[s.J["thumb-metacarpal"],s.J["thumb-phalanx-proximal"],s.J["thumb-phalanx-distal"]]; t=s.J["thumb-tip"]
        d=t-j[1]; d/=np.linalg.norm(d); ax=np.cross(d,(-1,.25,.35*sg)); ax/=np.linalg.norm(ax)
        M=rot(np.eye(4),j[0],(0,1,0),o*sg); M=rot(M,j[0],ax,a); D["thumb-metacarpal"]=M
        M=rot(M,j[1],ax,b); D["thumb-phalanx-proximal"]=M
        M=rot(M,j[2],ax,c); D["thumb-phalanx-distal"]=M; D["thumb-tip"]=M
        return D
    palm=1
    def verts(s,pose):
        D=s.solve(pose); Vh=np.c_[s.V,np.ones(len(s.V))]
        out=np.zeros((len(s.V),3))
        for i,n in enumerate(s.names): out+=s.Wt[:,i:i+1]*(Vh@D[n].T)[:,:3]
        return out
    def set(s,pose):
        s.o.data.vertices.foreach_set("co",s.verts(pose).ravel()); s.o.data.update()
        D=s.solve(pose); q=np.array([(D[n]@v)[:3] for n,v in zip(s.nj,s.NV)]); s.no.data.vertices.foreach_set('co',q.ravel()); s.no.data.update()
def lerp_pose(a,b,t): return {k:tuple(x+(y-x)*t for x,y in zip(a[k],b[k])) for k in a}
def skinmat(col):
    m=mat("skin",Base_Color=col,Roughness=.47,Subsurface_Weight=.22,Subsurface_Scale=.35,Specular_IOR_Level=.42)
    inp(m,"Subsurface Radius").default_value=(1,.32,.16)
    c=tuple(col); r=ramp(m,noise(m,.9,4,.6),[(.3,(c[0]*.86,c[1]*.72,c[2]*.70)),(.55,c),(.8,(min(1,c[0]*1.1),c[1]*1.08,c[2]*1.06))])
    link(m,r,inp(m,"Base Color"))
    bump(m,noise(m,22,5,.7),.22,.03); bump(m,noise(m,5,3,.6,stretch=(1,2.6,1)),.16,.06)
    return m

# ---------- camera / light / render ----------
def camera(lens=50,fstop=2.8,sensor=36):
    c=bpy.data.cameras.new("cam"); o=bpy.data.objects.new("Camera",c); bpy.context.scene.collection.objects.link(o)
    c.lens=lens; c.sensor_width=sensor; c.clip_start=.05; c.clip_end=5000; c.dof.use_dof=True; c.dof.aperture_fstop=fstop/100
    c.dof.aperture_blades=9; bpy.context.scene.camera=o; return o
def look(o,pos,tgt,roll=0,focus=None):
    pos,tgt=Vector(pos),Vector(tgt); q=(tgt-pos).to_track_quat('-Z','Y').to_matrix().to_4x4()
    o.matrix_world=Matrix.Translation(pos)@q@Matrix.Rotation(math.radians(roll),4,'Z')
    f=Vector(focus) if focus is not None else tgt
    o.data.dof.focus_distance=abs((q.inverted().to_3x3()@(f-pos)).z)
def area(loc,tgt,size,power,col=(1,1,1),sizey=None,cam=False):
    l=bpy.data.lights.new("area",'AREA'); l.energy=power; l.color=col; l.size=size
    if sizey: l.shape='RECTANGLE'; l.size_y=sizey
    o=bpy.data.objects.new("area",l); bpy.context.scene.collection.objects.link(o)
    o.matrix_world=Matrix.Translation(loc)@(Vector(tgt)-Vector(loc)).to_track_quat('-Z','Y').to_matrix().to_4x4()
    o.visible_camera=cam; return o
def world(hdri=None,strength=1.,rot=0,col=(0,0,0)):
    w=bpy.data.worlds.new("w"); bpy.context.scene.world=w; w.use_nodes=True; nt=w.node_tree; bg=nt.nodes["Background"]
    bg.inputs[0].default_value=(*col,1); bg.inputs[1].default_value=strength
    if hdri:
        e=nt.nodes.new("ShaderNodeTexEnvironment"); e.image=bpy.data.images.load(os.path.join(ASSETS,hdri+".exr")); e.interpolation='Cubic'
        t=nt.nodes.new("ShaderNodeTexCoord"); m=nt.nodes.new("ShaderNodeMapping"); m.inputs["Rotation"].default_value=(0,0,math.radians(rot))
        nt.links.new(t.outputs["Generated"],m.inputs[0]); nt.links.new(m.outputs[0],e.inputs[0]); nt.links.new(e.outputs[0],bg.inputs[0])
    return w
def settings(res=(1280,720),spp=48,blur=True,look_="AgX - Medium High Contrast",exposure=0):
    s=bpy.context.scene; r=s.render; r.engine='CYCLES'; r.resolution_x,r.resolution_y=res; r.fps=24
    c=s.cycles; c.samples=spp; c.use_adaptive_sampling=True; c.adaptive_threshold=.05; c.use_denoising=True; c.denoiser='OPENIMAGEDENOISE'
    c.use_light_tree=False; c.max_bounces=4; c.diffuse_bounces=2; c.glossy_bounces=3; c.transmission_bounces=4; c.transparent_max_bounces=8; c.caustics_reflective=False; c.caustics_refractive=False
    c.sample_clamp_indirect=4; r.use_persistent_data=True; r.use_motion_blur=blur; r.motion_blur_shutter=.5
    s.view_settings.view_transform='AgX'; s.view_settings.look=look_; s.view_settings.exposure=exposure
    r.image_settings.file_format='PNG'; return s
