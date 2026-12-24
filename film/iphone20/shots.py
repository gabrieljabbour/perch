"""The nine shots. Each returns dict(n, xf(f) transforms, me(f) mesh edits, ui(f), cfg). 24 fps, units = cm."""
import sys,os; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from kit import *
import sim
R=math.radians
def sm(x,a=0.,b=1.):
    x=min(1,max(0,(x-a)/(b-a))); return x*x*x*(x*(6*x-15)+10)
def mix(a,b,t): return tuple(x+(y-x)*t for x,y in zip(a,b))
def shake(f,amp,sp=1.,seed=0):
    t=f/24*sp; s=seed*7.3
    return Vector([amp*(.6*math.sin(t*2.1+s+i*1.9)+.3*math.sin(t*4.7+s*2+i*.7)+.12*math.sin(t*9.1+s+i*3.1)) for i in range(3)])
def G(): 
    g=np.load(os.path.join(ASSETS,"grasp.npz")); return {k:g[k] for k in g.files}
def gpose(x): return {"index":tuple(x[6:10]),"middle":tuple(x[10:14]),"ring":tuple(x[14:18]),"pinky":tuple(x[18:22]),"thumb":tuple(x[22:26])}
def gmat(x): return Matrix.Translation(x[:3])@Euler(x[3:6]).to_matrix().to_4x4()

# ---------- props ----------
def wood(name,a,b,c,scale=1.,rough=.38):
    m=mat(name,Roughness=rough,Coat_Weight=.12,Coat_Roughness=.25)
    tc=node(m,"ShaderNodeTexCoord"); mp=node(m,"ShaderNodeMapping"); mp.inputs["Scale"].default_value=(.018*scale,.30*scale,.3*scale); link(m,tc.outputs["Object"],mp.inputs[0])
    n1=node(m,"ShaderNodeTexNoise"); n1.inputs["Scale"].default_value=1.; n1.inputs["Detail"].default_value=5; n1.inputs["Distortion"].default_value=.9; link(m,mp.outputs[0],n1.inputs["Vector"])
    mu=node(m,"ShaderNodeMath",operation='MULTIPLY'); link(m,n1.outputs[0],mu.inputs[0]); mu.inputs[1].default_value=9
    fr=node(m,"ShaderNodeMath",operation='PINGPONG'); link(m,mu.outputs[0],fr.inputs[0]); fr.inputs[1].default_value=1.
    g=noise(m,1.,6,.7,stretch=(.10*scale,4.5*scale,4.5*scale))
    ad=node(m,"ShaderNodeMath",operation='ADD'); m1=node(m,"ShaderNodeMath",operation='MULTIPLY'); m1.inputs[1].default_value=.55; m2=node(m,"ShaderNodeMath",operation='MULTIPLY'); m2.inputs[1].default_value=.55
    link(m,fr.outputs[0],m1.inputs[0]); link(m,g,m2.inputs[0]); link(m,m1.outputs[0],ad.inputs[0]); link(m,m2.outputs[0],ad.inputs[1])
    link(m,ramp(m,ad.outputs[0],[(.15,a),(.5,b),(.85,c)]),inp(m,"Base Color"))
    mr=node(m,"ShaderNodeMapRange"); link(m,g,mr.inputs[0]); mr.inputs[3].default_value=rough+.14; mr.inputs[4].default_value=rough-.08; link(m,mr.outputs[0],inp(m,"Roughness"))
    bump(m,g,.10,.02); return m
WALNUT=((.045,.019,.009),(.13,.058,.027),(.25,.125,.062)); OAK=((.30,.165,.08),(.47,.29,.155),(.60,.41,.245))
def fabric(name,col,scale=9.,rough=.92,b=.5,sheen=.4):
    m=mat(name,Roughness=rough,Sheen_Weight=sheen,Sheen_Roughness=.45,Specular_IOR_Level=.2)
    tc=node(m,"ShaderNodeTexCoord")
    hs=[]
    for ax in((1,.0,.0),(0,1,.35)):
        mp=node(m,"ShaderNodeMapping"); mp.inputs["Scale"].default_value=ax; link(m,tc.outputs["Object"],mp.inputs[0])
        w=node(m,"ShaderNodeTexWave",wave_type='BANDS',bands_direction='DIAGONAL'); w.inputs["Scale"].default_value=scale*.35; w.inputs["Distortion"].default_value=1.2; w.inputs["Detail Scale"].default_value=2.; link(m,mp.outputs[0],w.inputs["Vector"]); hs.append(w.outputs[1])
    mx=node(m,"ShaderNodeMath",operation='MULTIPLY'); link(m,hs[0],mx.inputs[0]); link(m,hs[1],mx.inputs[1])
    n=noise(m,scale*.9,4,.7); ad=node(m,"ShaderNodeMath",operation='ADD'); link(m,mx.outputs[0],ad.inputs[0]); link(m,n,ad.inputs[1])
    c=col; link(m,ramp(m,ad.outputs[0],[(.35,tuple(x*.62 for x in c)),(.7,c),(1.,tuple(min(1,x*1.18) for x in c))]),inp(m,"Base Color"))
    bump(m,ad.outputs[0],b,.06); bump(m,noise(m,.12,3,.5),.5,.9); return m
def cushion(name,sx,sy,sz,m,loc=(0,0,0),r=5.,crown=1.2,res=1.,puff=0.):
    """rounded box as displaced grid-cube, z=0 at the top centre"""
    nx,ny,nz=[max(4,int(s/res)) for s in(sx,sy,sz)]; V={};F=[];L=[]
    def vid(i,j,k):
        if (i,j,k) not in V:
            V[(i,j,k)]=len(L); p=np.array([(i/nx-.5)*sx,(j/ny-.5)*sy,(k/nz-.5)*sz]); h=np.array([sx,sy,sz])/2; c=np.clip(p,-(h-r),h-r); d=p-c; l=np.linalg.norm(d)
            if l>0: 
                li=np.abs(d).max(); p=c+d/l*min(li,r)
            u,v=p[0]/h[0],p[1]/h[1]; bl=(1-u*u)*(1-v*v); p[2]+=np.sign(p[2])*crown*(bl-1)*(abs(p[2])/h[2]); p[2]-=sz/2
            if puff: p[2]=(p[2]+sz/2)*(1-puff*(1-max(bl,0)**.42))-sz/2
            L.append(p)
        return V[(i,j,k)]
    for i in range(nx):
        for j in range(ny): F+=[(vid(i,j,nz),vid(i+1,j,nz),vid(i+1,j+1,nz),vid(i,j+1,nz)),(vid(i,j+1,0),vid(i+1,j+1,0),vid(i+1,j,0),vid(i,j,0))]
    for i in range(nx):
        for k in range(nz): F+=[(vid(i,0,k),vid(i+1,0,k),vid(i+1,0,k+1),vid(i,0,k+1)),(vid(i,ny,k+1),vid(i+1,ny,k+1),vid(i+1,ny,k),vid(i,ny,k))]
    for j in range(ny):
        for k in range(nz): F+=[(vid(0,j,k+1),vid(0,j+1,k+1),vid(0,j+1,k),vid(0,j,k)),(vid(nx,j,k),vid(nx,j+1,k),vid(nx,j+1,k+1),vid(nx,j,k+1))]
    o=obj(name,L,F,[m]); o.location=loc; return o
def tabletop(m,sx=160,sy=80,z=0): 
    o=cushion("desk",sx,sy,3.,m,(0,0,z),r=.35,crown=0,res=8); return o
def mug(loc,col=(.78,.74,.67),rz=0,level=7.4):
    m=mat("ceramic",Base_Color=col,Roughness=.32,Coat_Weight=.6,Coat_Roughness=.08); bump(m,noise(m,1.2,3),.10,.12)
    cf=mat("coffee",Base_Color=(.018,.007,.003),Roughness=.04,Coat_Weight=1.)
    r=4.; o=lathe("mug",[(1e-4,.0),(3.2,0),(3.55,.15),(r,1.0),(r,9.0),(r-.06,9.18),(r-.18,9.24),(r-.30,9.18),(r-.36,9.0),(r-.36,1.2),(3.2,.6),(1e-4,.5)],[m],0,loc=loc); o.rotation_euler=(0,0,R(rz))
    lathe("cof",[(1e-4,level),(r-.37,level)],[cf],0,parent=o)
    c=bpy.data.curves.new("h",'CURVE'); c.dimensions='3D'; c.bevel_depth=.48; c.bevel_resolution=6; sp=c.splines.new('BEZIER'); pts=[(3.8,0,7.6),(6.6,0,6.4),(6.2,0,3.4),(3.7,0,2.4)]; sp.bezier_points.add(3)
    for b_,p in zip(sp.bezier_points,pts): b_.co=p; b_.handle_left_type=b_.handle_right_type='AUTO'
    h=bpy.data.objects.new("handle",c); bpy.context.scene.collection.objects.link(h); h.parent=o; h.scale=(1,1,1); c.materials.append(m); return o
def book(w,h,d,col,loc,rz=0):
    m=fabric("cover",col,22,.75,.15,.1); pg=mat("pages",Base_Color=(.80,.75,.64),Roughness=.9); bump(pg,noise(pg,3,2,stretch=(.05,.05,14)),.6,.05)
    a=rrbox("bk",w,h,d*.10,.25,.03,m,0); b=rrbox("bk",w,h,d*.10,.25,.03,m,d*.9); c=rrbox("pg",w-.5,h-.5,d*.8,.1,.01,pg,d*.1); s=rrbox("sp",.25,h,d*.98,.1,.02,m,.0); s.location=(-w/2+.12,0,0)
    e=bpy.data.objects.new("book",None); bpy.context.scene.collection.objects.link(e)
    for o in(a,b,c,s): o.parent=e
    e.location=loc; e.rotation_euler=(0,0,R(rz)); return e
def pen(loc,rz):
    m=mat("pen",Base_Color=(.02,.02,.022),Metallic=.6,Roughness=.3); g=mat("penm",Base_Color=(.75,.6,.4),Metallic=1,Roughness=.2)
    o=lathe("pen",[(1e-4,0),(.10,.02),(.16,.5),(.40,1.8),(.42,2.0),(.42,7.),(.44,7.02),(.44,7.25),(.42,7.27),(.42,13.4),(.36,13.7),(1e-4,13.75)],[m,g],[1,1,1,0,0,1,1,1,0,0,0],32,loc=loc); o.rotation_euler=(R(90),0,R(rz)); return o
def sleeve(col=(.055,.062,.075)):
    """knit cuff + forearm, in hand space (wrist at origin, arm toward -Y)"""
    m=fabric("knit",col,16,.95,.75,.5); seg=96; prof=[(2.55,.95),(3.05,1.05),(3.25,.6),(3.28,-.5),(3.25,-2.2),(3.12,-3.0),(3.55,-3.7),(3.95,-5.0),(4.05,-7.5),(4.3,-11),(4.6,-16),(5.0,-24),(5.4,-34),(5.7,-46)]
    P=[]; 
    for (a,b),(c,d) in zip(prof,prof[1:]): P+=[(a+(c-a)*t,b+(d-b)*t) for t in np.linspace(0,1,6)[:-1]]
    V=[];F=[]
    for r,y in P:
        for j in range(seg):
            a=2*math.pi*j/seg; rib=.055*math.cos(a*32) if -3.<y<.9 else 0; k=max(0,min(1,(-y-3)/3)); wr=k*(.26*math.sin(y*1.15+1.8*math.sin(a+.6))+.14*math.sin(y*2.3+2.2*math.cos(2*a)))
            q=r+rib+wr; V.append((q*1.06*math.cos(a)-.25,y,q*.86*math.sin(a)+.15))
    for i in range(len(P)-1):
        for j in range(seg): a=i*seg+j;b=i*seg+(j+1)%seg; F.append((b,a,a+seg,b+seg))
    o=obj("sleeve",V,F,[m]); s=o.modifiers.new("s","SUBSURF"); s.levels=1; s.render_levels=1; return o
def bokeh_wall(n,box,cols,seed,size=(.8,2.2),power=(6,30)):
    rng=np.random.default_rng(seed); ms=[]
    for i,c in enumerate(cols):
        m=bpy.data.materials.new("bk"); m.use_nodes=True; b=bsdf(m); inp(m,"Emission Color").default_value=(*c,1); inp(m,"Emission Strength").default_value=float(rng.uniform(*power)); inp(m,"Base Color").default_value=(0,0,0,1); ms.append(m)
    V=[];F=[];M=[]
    for i in range(n):
        p=[rng.uniform(a,b) for a,b in box]; s=rng.uniform(*size); k=len(V)
        for d in((1,0,0),(-1,0,0),(0,1,0),(0,-1,0),(0,0,1),(0,0,-1)): V.append([p[q]+d[q]*s for q in range(3)])
        F+=[(k+a,k+b,k+c) for a,b,c in((0,2,4),(2,1,4),(1,3,4),(3,0,4),(2,0,5),(1,2,5),(3,1,5),(0,3,5))]; M+=[i%len(cols)]*8
    return obj("bokeh",V,F,ms,M,False)
def blinds(loc,tgt,power,col,size=2.,slats=14,gap=7.,w=140,ang=18):
    """hard sun through slats -> graphic light on the set"""
    l=bpy.data.lights.new("sun",'SUN'); l.energy=power; l.color=col; l.angle=R(size*.35); o=bpy.data.objects.new("sun",l); bpy.context.scene.collection.objects.link(o)
    q=(Vector(tgt)-Vector(loc)).to_track_quat('-Z','Y').to_matrix().to_4x4(); o.matrix_world=Matrix.Translation(loc)@q
    bm=mat("slat",Base_Color=(.7,.68,.64),Roughness=.6); c=Vector(loc)*.62+Vector(tgt)*.38
    e=[]
    for i in range(slats):
        s=obj("slat",[(-w/2,-gap*.27,0),(w/2,-gap*.27,0),(w/2,gap*.27,0),(-w/2,gap*.27,0)],[(0,1,2,3)],[bm]); s.matrix_world=Matrix.Translation(c)@q@Matrix.Rotation(R(ang),4,'Z')@Matrix.Translation((0,(i-slats/2)*gap,0)); s.visible_camera=False; s.visible_glossy=False; e.append(s)
    return o,e
def upright(rz=0,tilt=0,roll=0): return Matrix.Rotation(R(rz),4,'Z')@Matrix.Rotation(R(90+tilt),4,'X')@Matrix.Rotation(R(roll),4,'Z')
def flash_img(): return None

# ---------- 1 edge macro ----------
def s1():
    # view and light are mirrored about the curved edge, so the strip draws a line along the glass
    P=phone(); world(None,0); c=camera(80,5.0); L=area((40,38,16),(3,0,0),3.,9000,(.82,.90,1),sizey=34); L2=area((34,40,-8),(3,0,0),4,3500,(.30,.46,1),sizey=16); L3=area((-16,52,30),(0,0,0),3,5200,(1,.60,.32),sizey=40)
    def xf(f):
        t=f/72; look(c,(15.5-2.2*t,-15+4.0*t,3.6+1.2*t),(2.7,-1.2+4.0*t,.0),roll=-11+5*t,focus=(3.4,-2.4+4.4*t,.2))
        d=Vector((44-56*sm(t,-.1,1.1),38,15+9*t)); L.matrix_world=Matrix.Translation(d)@(Vector((3,0,0))-d).to_track_quat('-Z','Z').to_matrix().to_4x4()
        L.data.energy=9000*sm(t,-.08,.25); L2.data.energy=3500*sm(t,.05,.5); L3.data.energy=5200*sm(t,.45,.95)
    return dict(n=72,xf=xf,mov=[c,L],lights=[L,L2,L3],ui=lambda f:("off",0,0),phone=P,cfg=dict(spp=40))
# ---------- 2 camera macro ----------
def s2():
    P=phone(); world(None,0); c=camera(85,4); L=area((0,0,20),(0,0,0),5.,7500,(1,.93,.85),sizey=24); L2=area((26,10,6),(0,3,0),7,4200,(.35,.55,1),sizey=24); area((-10,-25,16),(0,4,0),4,1500,(1,.75,.5))
    P.root.matrix_world=Matrix.Rotation(R(180),4,'Y')@Matrix.Rotation(R(0),4,'Z')
    def xf(f):
        t=f/60; look(c,(6.2-3.6*t,-10.5+1.8*t,10.5-1.0*t),(.55+.35*t,4.6,.5),roll=12-6*t,focus=(.3+.9*t,4.8,.55))
        a=-1.0+1.75*sm(t,-.1,1.1); d=Vector((20*math.sin(a),6,20*math.cos(a))); L.matrix_world=Matrix.Translation(d)@(Vector((0,4,0))-d).to_track_quat('-Z','Y').to_matrix().to_4x4()
    return dict(n=60,xf=xf,mov=[c,L],ui=lambda f:("off",0,0),phone=P,cfg=dict(spp=40))
# ---------- 3 desk: notification, a finger unlocks it ----------
def tip_pose(k=0): return {"index":(26+k,24,12,0),"middle":(48+k*.5,55,32,0),"ring":(56+k*.4,62,36,0),"pinky":(58,60,34,0),"thumb":(8,0,18,24)}
def s3():
    P=phone(emit=2.6); world('apartment',.55,rot=40); tabletop(wood("oak",*OAK)); 
    mug((-12.5,9.5,0),rz=130); book(14.5,21,1.5,(.10,.17,.145),(15.5,4,0),-9); pen((13.5,10,1.95),163)
    book(15,21,2.2,(.45,.17,.08),(-27,18,0),24)
    sun,_=blinds((-70,75,85),(0,0,0),5.2,(1,.80,.58),ang=9); area((-60,60,50),(0,0,0),50,26000,(.75,.87,1)); area((50,-30,60),(0,0,0),50,6000,(1,.9,.8))
    P.root.matrix_world=Matrix.Translation((0,0,T/2+.235))@Matrix.Rotation(R(-7),4,'Z')
    c=camera(46,3.4); h=Hand(); sl=sleeve(); sl.parent=h.o
    Rh=Matrix.Rotation(R(60),4,'Z')@Matrix.Rotation(R(-24),4,'X')@Matrix.Rotation(R(172),4,'Y')   # palm down
    pw=P.root.matrix_world.copy(); PD=np.argsort(-(h.V@np.array([0,0,1.])))
    ix=[i for i,n in enumerate(h.names) if n in("index-finger-tip","index-finger-phalanx-distal")]; sel=np.where(h.Wt[:,ix].sum(1)>.8)[0]
    def tip(k):  # contact = lowest vertex of posed fingertip in world orientation
        v=h.verts(tip_pose(k))[sel]@np.array(Rh.to_3x3()).T; return v[np.argsort(v[:,2])[:6]].mean(0)
    def key(f):
        on=T/2; A=(1.0,-5.3); B=(1.35,.9)
        ks=[(0,(27,-13,15),10),(24,(17,-9,9),8),(40,(A[0],A[1],on+1.3),4),(46,(A[0],A[1],on),0),(57,(B[0],B[1],on),-6),(62,(B[0]+.3,B[1]+1.4,on+1.6),-4),(78,(12,-4,8),6),(96,(27,-9,14),10)]
        for (a,p,k),(b,q,l) in zip(ks,ks[1:]):
            if f<=b: 
                t=(f-a)/(b-a); t=t if a==46 else sm(t); return mix(p,q,t),k+(l-k)*t
        return ks[-1][1:]
    def xf(f):
        p,k=key(max(0,min(95,f))); w=pw@Vector(p); d=tip(k); h.o.matrix_world=Matrix.Translation(w-Vector(d))@Rh
        t=f/96; look(c,Vector((-13+3*t,-27+4*t,25-2.5*t))+shake(f,.16),(1.2,-.4+.5*t,0),roll=-3,focus=(0,1,.8))
    def ui(f):
        if f<12: return("wake",f/24,f/12)
        if f<47: return("lock",f/24,min(1,max(0,(f-14)/12)))
        return("unlock",f/24,min(1,max(0,(f-47)/16)))
    return dict(n=96,xf=xf,mov=[c,h.o],me=lambda f:h.set(tip_pose(key(f)[1])),ui=ui,phone=P,cfg=dict(spp=44,exposure=-.25))
# ---------- 4 in hand, thumb scrolls ----------
def s4():
    P=phone(emit=2.7); world('lobby',.75,rot=150); g=G(); h=Hand(); sl=sleeve(); sl.parent=h.o; c=camera(50,2.0)
    area((-42,8,45),(0,0,0),22,9000,(1,.86,.70)); area((40,-25,10),(0,0,0),26,3200,(.66,.80,1))
    bokeh_wall(46,((-130,130),(150,230),(-40,95)),[(1,.62,.28),(1,.78,.5),(.6,.8,1),(1,.45,.2)],3,(1.4,3.2),(5,16))
    m=mat("wall",Base_Color=(.035,.028,.024),Roughness=.9); o=cushion("bg",420,6,260,m,(0,250,130),r=1,crown=0,res=40)
    tb=cushion("table",180,70,3,wood("wal",(.02,.01,.006),(.05,.024,.012),(.09,.045,.024)),(10,70,-26),r=.4,crown=0,res=10); mug((-24,58,-26),rz=20)
    th=[(0,"lift_lo"),(9,"lo"),(17,"hi"),(23,"lift_hi"),(34,"lift_lo"),(39,"lo"),(47,"hi"),(53,"lift_hi"),(68,"rest"),(90,"rest")]
    def pose(f):
        for (a,p),(b,q) in zip(th,th[1:]):
            if f<=b: return gpose(g[p]+(g[q]-g[p])*sm((f-a)/(b-a)))
        return gpose(g["rest"])
    def scroll(f):
        def fl(x,a,b,D,co): # drag then inertial coast
            if x<a: return 0
            if x<b: return D*sm((x-a)/(b-a)*.62)/sm(.62)
            v=D/(b-a)*1.5; return D+v*co*(1-math.exp(-(x-b)/co))
        return fl(f,9,17,360,9)+fl(f,39,47,360,11)
    def xf(f):
        t=f/84; M=Matrix.Translation(shake(f,.22,.8,1))@Matrix.Rotation(R(4+2*math.sin(f/19)),4,'Z')@Matrix.Rotation(R(90-17+1.4*math.sin(f/23)),4,'X')@Matrix.Rotation(R(4),4,'Z')
        P.root.matrix_world=M; h.o.matrix_world=M@gmat(g["grip"])
        look(c,Vector((-7+5*t,-33+5*t,9.5-1*t))+shake(f,.10,1.2,3),(.9,0,-.2),roll=-2,focus=(0,-1,0))
    return dict(n=84,xf=xf,mov=[c,h.o,P.root],me=lambda f:h.set(pose(f)),ui=lambda f:("feed",f/24,scroll(f)),phone=P,cfg=dict(spp=44))
# ---------- 5 walking, seen from the front ----------
def s5():
    P=phone(emit=3.2); world('sunset',1.0,rot=115); g=G(); h=Hand(); sl=sleeve((.035,.040,.052)); sl.parent=h.o; c=camera(52,2.2)
    area((-45,-30,40),(0,0,0),22,19000,(1,.74,.48)); area((44,34,26),(0,0,0),20,26000,(1,.52,.22)); area((35,-45,18),(0,0,0),30,7000,(.60,.76,1))
    # torso, out of focus behind the phone
    co=fabric("coat",(.030,.035,.046),7,.9,.8,.5); tee=fabric("tee",(.62,.60,.56),10,.9,.4,.2)
    def torso():
        V=[];F=[];seg=72;zs=np.linspace(-48,30,60)
        for z in zs:
            for j in range(seg):
                a=2*math.pi*j/seg; w=19+3.2*math.sin((z+20)/22)+(-max(0,z-16)**1.35*.35); d=12+1.2*math.sin(z/12)
                k=.55*math.sin(z*.33+2.2*math.sin(a*2+.5))+.35*math.sin(z*.71+3*math.cos(a)); V.append(((w+k)*math.cos(a),(d+k)*math.sin(a),z))
        for i in range(len(zs)-1):
            for j in range(seg): a=i*seg+j;b=i*seg+(j+1)%seg; F.append((a,b,b+seg,a+seg))
        o=obj("torso",V,F,[co,tee]); 
        for p in o.data.polygons:
            x,y,z=p.center
            if y<0 and abs(x)<3.2+max(0,z+30)*.07: p.material_index=1
        return o
    T_=torso(); arm=[]
    bg=bokeh_wall(230,((-60,360),(110,420),(-45,110)),[(1,.55,.2),(1,.72,.4),(1,.36,.14),(1,.85,.62),(.5,.7,1)],8,(1.0,2.9),(8,30))
    bl=[]; rng=np.random.default_rng(5)
    for i in range(0):
        m=mat("bld",Base_Color=tuple(rng.uniform(.05,.22)*np.array((1,.85,.74))),Roughness=.8); w=rng.uniform(60,120); H_=rng.uniform(260,620); s=-1 if i%2 else 1
        bl.append(cushion("b",w,90,H_,m,(s*rng.uniform(170,260),260+i*85,H_-150),r=1,crown=0,res=60))
    gr=cushion("ground",1600,1600,4,mat("asph",Base_Color=(.06,.055,.055),Roughness=.6),(0,600,-105),r=1,crown=0,res=200)
    world_m=[bg]+bl; base=[o.location.copy() for o in world_m]
    def xf(f):
        ph=f/24*2*math.pi*.95; bob=.62*abs(math.sin(ph))-.3; sw=.75*math.sin(ph)
        M=Matrix.Translation((sw*.55+.6,-0,bob+.4))@Matrix.Translation(shake(f,.10,1,5))@Matrix.Rotation(R(192+3.0*math.sin(ph+.6)),4,'Z')@Matrix.Rotation(R(90-20+2.0*math.sin(2*ph)),4,'X')@Matrix.Rotation(R(-5+1.6*math.sin(ph)),4,'Z')
        P.root.matrix_world=M; h.o.matrix_world=M@gmat(g["grip"]); T_.location=(4+sw*.9,30,bob*1.3+2); T_.rotation_euler=(0,0,R(3*math.sin(ph)))
        t=f/72; look(c,Vector((-15+7*t,-36+1.5*t,3.5+1.5*t))+shake(f,.30,1.7,2),(.6,0,1.0),roll=1.5*math.sin(ph*.5),focus=(0,-.5,2))
        for o,b in zip(world_m,base): o.location=b+Vector((0,f*5.2,0))
    def pose(f): 
        a=g["rest"]+(g["mid"]-g["rest"])*sm((f-20)/10)*(1-sm((f-34)/12)); return gpose(a)
    return dict(n=72,xf=xf,mov=[c,h.o,P.root,T_]+world_m,me=lambda f:h.set(pose(f)),ui=lambda f:("feed",0,900),phone=P,cfg=dict(spp=48,exposure=.25))
# ---------- 6 tossed on the couch ----------
CR=lambda x,y:0*x
_sim=None
def toss():
    global _sim
    if _sim is None:
        from scipy.spatial.transform import Rotation as Ro
        q=Ro.from_euler('xyz',(75,-20,-60),degrees=True).as_quat()
        _sim=sim.run((-34,-6,30),(60,8,110),np.r_[q[3],q[:3]],(14,4,1.5),CR,c=16,tmax=3.2)
    return _sim
def stime(f):  # slow -> real time
    t=0.
    for i in range(int(max(f,0))):
        r=.30+.70*sm((i-42)/14); t+=r/24
    return t+(f if f<0 else 0)*.3/24
def s6():
    O=toss(); P=phone(emit=3.0); world('apartment',.30,rot=200); fb=fabric("boucle",(.62,.55,.45),7,.95,.9,.5)
    seat=cushion("seat",92,72,17,fb,(12,4,0),r=5.5,crown=0,res=.8); sb=np.array([v.co for v in seat.data.vertices])+np.array(seat.location)
    cushion("seat2",92,72,17,fb,(-81,4,0),r=5.5,crown=0,res=3); 
    for x in(12,-81):
        b=cushion("back",91,20,52,fb,(0,0,0),r=8,crown=2,res=2.); b.matrix_world=Matrix.Translation((x,43,44))@Matrix.Rotation(R(-10),4,'X')
    a=cushion("arm",20,86,38,fb,(68,6,16),r=7,crown=1,res=2)
    p1=cushion("pil",44,44,17,fabric("rust",(.50,.145,.05),9,.9,.6,.4),(0,0,0),r=8.,crown=0,res=1.4,puff=.72); p1.matrix_world=Matrix.Translation((40,26,25))@Matrix.Rotation(R(-14),4,'Z')@Matrix.Rotation(R(66),4,'X')
    p2=cushion("pil",40,40,16,fabric("teal",(.045,.10,.105),9,.9,.6,.4),(0,0,0),r=8.,crown=0,res=1.6,puff=.72); p2.matrix_world=Matrix.Translation((-30,29,23))@Matrix.Rotation(R(17),4,'Z')@Matrix.Rotation(R(68),4,'X')
    wl=cushion("wall",500,4,300,mat("paint",Base_Color=(.20,.25,.24),Roughness=.95),(0,95,200),r=.5,crown=0,res=50)
    lp=mat("shade",Base_Color=(.9,.75,.5),Roughness=.9); inp(lp,"Emission Color").default_value=(1,.62,.28,1); inp(lp,"Emission Strength").default_value=7; lathe("lamp",[(1e-4,1),(17,0),(12,24)],[lp],0,loc=(-88,78,62))
    area((-85,60,75),(0,0,0),18,60000,(1,.60,.30)); area((90,-60,70),(0,0,0),45,52000,(.70,.83,1)); area((-20,-60,90),(0,0,0),30,26000,(1,.85,.7))
    c=camera(38,3.5); g_=lambda f:np.array([np.interp(stime(f),O[:,0],O[:,k]) for k in range(1,8)])
    def pm(f):
        v=g_(f); q=v[3:]/np.linalg.norm(v[3:]); return Matrix.Translation(v[:3])@Matrix(sim.q2m(q)).to_4x4()@Matrix.Rotation(math.pi,4,'Z')
    end=pm(200).translation
    def xf(f):
        P.root.matrix_world=Matrix.Translation((0,0,.002*math.sin(f*1.7)))@pm(f); t=f/108; p=P.root.matrix_world.translation; k=sm((f-46)/56)
        tg=Vector((p.x*.72+end.x*.28,p.y*.7+end.y*.3,max(p.z,0)*.80)); cam=Vector((14,-58,27)).lerp(Vector((7.5,-22,20)),k)
        look(c,cam+shake(f,.35,1.3,4),tg,roll=-2+2*t,focus=p)
    peak=[0.]
    def me(f):
        M=np.array(pm(f)); q=sb.copy(); near=(np.abs(sb[:,0]-M[0,3])<22)&(np.abs(sb[:,1]-M[1,3])<22)&(sb[:,2]>-3); p=sb[near]
        # signed outline distance in the phone plane, underside height below each vertex
        l=(p-M[:3,3])@M[:3,:3]; nz=M[2,2]; e=np.maximum(np.abs(l[:,:2])-np.array([W/2-.25,H/2-.25]),0); d=np.linalg.norm(e,axis=1); cl=np.clip(l[:,:2],-np.array([W/2-.25,H/2-.25]),np.array([W/2-.25,H/2-.25]))
        zs=np.minimum(*[(np.c_[cl,np.full(len(cl),s*T/2-(.215 if s<0 else 0))]@M[:3,:3].T+M[:3,3])[:,2] for s in(-1,1)])
        dep=np.maximum(0,p[:,2]-zs+.03); dep=np.minimum(dep,5)+.25*(zs.min()<.6)*np.exp(-d/2.); 
        q[near,2]-=dep*np.exp(-(d/2.6)**1.3); seat.data.vertices.foreach_set("co",(q-np.array(seat.location)).ravel()); seat.data.update()
    return dict(n=108,xf=xf,mov=[c,P.root],me=me,ui=lambda f:("couch",f/24,min(1,max(0,(f-74)/12))),phone=P,cfg=dict(spp=44))
# ---------- 7 slides to a stop ----------
def s7():
    P=phone(); screen(P,None); world('apartment',.6,rot=90); cushion('wall',500,4,300,mat('paint',Base_Color=(.30,.25,.20),Roughness=.95),(0,130,120),r=.5,crown=0,res=60); area((20,64,25),(0,0,0),84,9500,(1,.86,.70),sizey=26); tabletop(wood("wal",*WALNUT,rough=.30),220,160)
    blinds((85,95,60),(0,0,0),6.5,(1,.76,.50),ang=-12,gap=8); area((60,70,40),(0,0,0),40,16000,(1,.86,.7)); area((-50,-20,40),(0,0,0),34,6000,(.6,.76,1))
    mug((-21,34,0),(.16,.19,.20),rz=60); book(15,21,2,(.42,.30,.16),(22,40,0),-20); c=camera(52,2.6)
    def xf(f):
        t=min(1,max(0,f/34)); e=1-(1-t)**2.0; x=30*(1-e); y=26*(1-e); rz=150-205*(1-(1-t)**2.0)+205-150
        P.root.matrix_world=Matrix.Translation((x,y+1,T/2+.002+.002*math.sin(f*1.7)))@Matrix.Rotation(R(207+165*(1-e)),4,'Z')@Matrix.Rotation(R(180),4,'Y')
        k=f/60; look(c,Vector((-9+3.6*k,-31+3.5*k,9.5+1.2*k))+shake(f,.10,1,7),(.6+x*.35,.6+y*.3,.4),roll=0,focus=Vector((x+2.2*e,y-3.0*e,.8)))
    return dict(n=60,xf=xf,mov=[c,P.root],ui=None,phone=P,cfg=dict(spp=44,exposure=-.15))
# ---------- 8 night desk ----------
def s8():
    P=phone(emit=2.3); world('night',.35,rot=30); tabletop(wood("wal",*WALNUT,rough=.28),200,110)
    book(15,22,2.6,(.05,.09,.13),(1.0,8.2,0),4); book(14,20.5,2.2,(.35,.10,.05),(.6,8.6,2.6),-5); book(13.5,20,1.9,(.42,.34,.22),(1.3,8.3,4.8),8)
    mug((-14.5,3.5,0),(.55,.50,.44),rz=215); pen((12,-3.5,.44),200)
    area((-38,18,34),(0,0,2),9,5200,(1,.56,.24)); area((30,-26,26),(0,0,0),24,900,(.35,.5,1)); area((24,30,22),(0,0,6),12,1700,(.45,.55,1))
    bokeh_wall(120,((-190,190),(190,260),(-25,120)),[(1,.55,.2),(1,.75,.45),(.45,.65,1),(1,.3,.18),(.9,.9,1)],12,(.7,1.9),(5,26))
    c=camera(50,2.2); al=20
    P.root.matrix_world=Matrix.Translation((0,-5.3,0))@Matrix.Rotation(R(-6),4,'Z')@Matrix.Rotation(R(90-al),4,'X')@Matrix.Translation((0,H/2,T/2-.0))
    def xf(f): t=f/60; look(c,Vector((-11+8*t,-37+3*t,8.6-.6*t))+shake(f,.07,.8,9),(-.6+.4*t,-2,6.7),focus=(0,-3.4,7))
    return dict(n=60,xf=xf,mov=[c],ui=lambda f:("music",f/24,0),phone=P,cfg=dict(spp=48,exposure=.15))
# ---------- 9 hero ----------
def s9():
    P=phone(emit=2.4); world(None,0); c=camera(56,6.3); L=area((0,0,0),(1,0,0),5,3600,(.80,.89,1),sizey=40); L2=area((-26,20,8),(0,0,0),6,3400,(1,.60,.34),sizey=34); L3=area((28,16,-2),(0,0,0),5,2600,(.36,.52,1),sizey=34); L4=area((0,-10,34),(0,0,0),22,300,(1,1,1),sizey=5)
    def xf(f):
        t=f/108; e=1-(1-min(1,t/.80))**2.6; rz=-196+196*e+ (4-8*t); M=Matrix.Translation((0,0,.15*math.sin(f/20)))@Matrix.Rotation(R(rz+9),4,'Z')@Matrix.Rotation(R(90-3),4,'X'); P.root.matrix_world=M
        look(c,(0,-52+3*t,1.2),(6.8*sm(t,.25,.75),0,-.1),focus=(0,-1,0))
        L.data.energy=3600-2700*sm(t,.44,.62); a=-1.5+1.9*sm(t,0,.8); d=Vector((26*math.sin(a),-22*math.cos(a),7)); L.matrix_world=Matrix.Translation(d)@(-d).to_track_quat('-Z','Y').to_matrix().to_4x4()
    return dict(n=108,xf=xf,mov=[c,P.root,L],lights=[L],ui=lambda f:("off",0,0) if f<54 else ("wake",f/24,min(1,(f-54)/20)),phone=P,cfg=dict(spp=40))
SHOTS=dict(s1=s1,s2=s2,s3=s3,s4=s4,s5=s5,s6=s6,s7=s7,s8=s8,s9=s9)
