# Bakes CC0 MakeHuman data (makehumancommunity/mpfb2) into small game meshes.
import gzip, json, struct, math, numpy as np
D='/tmp/mh/repo/src/mpfb/data/'
V=[]; groups={}; faces={}; g=None
for line in open(D+'3dobjs/base.obj'):
    p=line.split()
    if not p: continue
    if p[0]=='v': V.append([float(x) for x in p[1:4]])
    elif p[0]=='g': g=p[1]
    elif p[0]=='f':
        f=[int(x.split('/')[0])-1 for x in p[1:]]
        faces.setdefault(g,[]).append(f); groups.setdefault(g,set()).update(f)
V=np.array(V)
W=json.load(open(D+'rigs/standard/weights.default.json'))['weights']
def weight(*keys):
    w=np.zeros(len(V))
    for bone,pairs in W.items():
        if any(bone.startswith(k) for k in keys):
            for i,x in pairs: w[i]+=x
    return np.clip(w,0,1)

for female in (False,True):
    sex='female' if female else 'male'
    P=V.copy()
    for name in (f'caucasian-{sex}-young', f'universal-{sex}-young-averagemuscle-averageweight'):
        for line in gzip.open(D+f'targets/macrodetails/{name}.target.gz','rt'):
            p=line.split()
            if len(p)==4 and p[0].isdigit(): P[int(p[0])]+=[float(x) for x in p[1:]]
    joint=lambda n: P[list(groups['joint-'+n])].mean(0)
    ground=joint('ground')[1]
    armW={s:weight(*[b+'.' for b in ()], *[f'{b}' for b in ()]) for s in 'LR'}
    def side(names,s):
        w=np.zeros(len(V))
        for bone,pairs in W.items():
            if bone.endswith('.'+s) and any(bone.startswith(k) for k in names):
                for i,x in pairs: w[i]+=x
        return np.clip(w,0,1)
    arm_names=('upperarm','lowerarm','wrist','finger','metacarpal'); leg_names=('upperleg','lowerleg','foot','toe')
    # lower the arms from the A-pose to the sides
    for s,n in (('L','l'),('R','r')):
        a=side(arm_names,s); sh=joint(n+'-shoulder'); hand=joint(n+'-hand')
        d=hand-sh; now=math.atan2(d[0],-d[1]); want=math.copysign(0.09,d[0])
        for i in np.nonzero(a)[0]:
            t=(want-now)*a[i]; x,y=P[i,0]-sh[0],P[i,1]-sh[1]
            P[i,0]=sh[0]+x*math.cos(t)-y*math.sin(t); P[i,1]=sh[1]+x*math.sin(t)+y*math.cos(t)
    hand=weight('wrist','finger','metacarpal'); fore=weight('lowerarm'); upper=weight('upperarm')
    foot=weight('foot','toe'); legs=weight('upperleg','lowerleg','pelvis'); headw=weight('head','jaw','oris','levator','orbicularis','temporalis','risorius','special','tongue','eye','oculi')
    lips=weight('oris')
    body=faces['body']; used=sorted(groups['body'])
    nb=[set() for _ in range(len(V))]
    for f in body:
        for k in range(len(f)):
            nb[f[k]].add(f[(k+1)%len(f)]); nb[f[(k+1)%len(f)]].add(f[k])
    neck=joint('neck'); waist=joint('spine-3')[1]*0.35+joint('pelvis')[1]*0.65; head=joint('head')
    ankle=joint('l-ankle')[1]; elbow=joint('l-elbow')[1]
    def kind(f):
        c=P[f].mean(0); m=lambda w: float(w[f].mean())
        if m(foot)>0.5 or c[1]<ankle+0.25: return 'shoes'
        if m(hand)>0.3: return 'skin'
        if m(fore)>0.5: return 'shirt' if female else 'skin'
        if m(upper)>0.4: return 'shirt'
        if c[1]>neck[1]-0.15-(0.25 if female else 0.1)*max(0,1-abs(c[0])/0.6)*(c[2]>neck[2]) or m(headw)>0.3: return 'skin'
        return 'trousers' if c[1]<waist else 'shirt'
    kinds=[kind(f) for f in body]
    # smooth clothing and shoes so no body detail shows through
    cloth=set(i for f,k in zip(body,kinds) if k!='skin' for i in f)
    skinv=set(i for f,k in zip(body,kinds) if k=='skin' for i in f)
    inner=list(cloth-skinv)
    for it in range(24):
        Q=P.copy()
        for i in inner:
            if foot[i]>0.3 or it<12: Q[i]=P[i]*0.4+P[list(nb[i])].mean(0)*0.6
        P=Q
    armsW=weight(*arm_names)
    front=[i for i in cloth if i not in skinv and neck[1]-3.6<P[i,1]<neck[1]-0.7 and P[i,2]>neck[2]+0.3 and abs(P[i,0])<1.8 and armsW[i]<0.3]
    print('chest vertices',len(front))
    for it in range(60):
        Q=P.copy()
        for i in front: Q[i]=P[list(nb[i])].mean(0)
        P=Q
    for i in front: P[i,2]+=0.04
    # straighten ragged edges between materials and along the hairline
    def straighten(sets,rounds=14):
        for fs in sets:
            count={}
            for f in fs:
                for k in range(len(f)):
                    e=tuple(sorted((f[k],f[(k+1)%len(f)]))); count[e]=count.get(e,0)+1
            loop={}
            for (a,b),n in count.items():
                if n==1: loop.setdefault(a,[]).append(b); loop.setdefault(b,[]).append(a)
            for it in range(rounds):
                Q=P.copy()
                for i,n in loop.items():
                    if len(n)==2: Q[i]=P[i]*0.4+(P[n[0]]+P[n[1]])*0.3
                P[:]=Q
    straighten([[f for f,k in zip(body,kinds) if k==want] for want in ('shirt','trousers')])
    def normals_of(Q,tris):
        N=np.zeros_like(Q)
        for a,b,c in tris:
            n=np.cross(Q[b]-Q[a],Q[c]-Q[a]); N[a]+=n; N[b]+=n; N[c]+=n
        return N/np.maximum(np.linalg.norm(N,axis=1),1e-9)[:,None]
    def normals(tris):
        N=np.zeros_like(P)
        for a,b,c in tris:
            n=np.cross(P[b]-P[a],P[c]-P[a]); N[a]+=n; N[b]+=n; N[c]+=n
        return N/np.maximum(np.linalg.norm(N,axis=1),1e-9)[:,None]
    tri=lambda f: [(f[0],f[1],f[2])]+([(f[0],f[2],f[3])] if len(f)==4 else [])
    N=normals([t for f in body for t in tri(f)])
    pad={'shirt':0.12,'trousers':0.11,'shoes':0.14}
    off=np.zeros(len(V))
    for f,k in zip(body,kinds):
        for i in f: off[i]=max(off[i],pad.get(k,0))
    B=P+N*off[:,None]
    # fit one smooth surface over the front of the shirt, so no body detail can remain
    y0,y1=neck[1]-3.3,neck[1]-0.8
    ids=[i for i in cloth if i not in skinv and y0<B[i,1]<y1 and B[i,2]>neck[2]+0.35 and abs(B[i,0])<1.6 and armsW[i]<0.3]
    X=np.abs(B[ids,0]); Y=B[ids,1]-(y0+y1)/2
    A=np.stack([X**p*Y**q for p in range(5) for q in range(5-p)],1)
    fit=A@np.linalg.lstsq(A,B[ids,2],rcond=None)[0]
    def ramp(v): return np.clip(v,0,1)
    blend=ramp((B[ids,1]-y0)/0.5)*ramp((y1-B[ids,1])/0.4)*ramp((1.6-X)/0.35)*ramp((B[ids,2]-neck[2]-0.35)/0.3)
    before=float(np.abs(B[ids,2]-fit).max())
    B[ids,2]+=(fit-B[ids,2])*blend
    N=normals_of(B,[t for f in body for t in tri(f)])
    print('shirt front vertices',len(ids),'largest bump removed',round(before,3))
    arm={s:side(arm_names,s) for s in 'LR'}; leg={s:side(leg_names,s) for s in 'LR'}
    shin={s:side(('lowerleg','foot','toe'),s) for s in 'LR'}
    out={}
    def add(surface,pos,nor,col,cus,tris):
        s=out.setdefault(surface,[[],[],[],[],[]]); base=len(s[0])
        s[0]+=list(pos); s[1]+=list(nor); s[2]+=list(col); s[3]+=list(cus)
        s[4]+=[base+i for t in tris for i in t]
    def custom(i):
        sd=1.0 if leg['L'][i]+arm['L'][i]>=leg['R'][i]+arm['R'][i] else -1.0
        return (arm['L'][i]+arm['R'][i], leg['L'][i]+leg['R'][i], shin['L'][i]+shin['R'][i], sd)
    eye={n:P[list(groups[f'helper-{n}-eye'])] for n in 'lr'}
    def tone(surface,i):
        p=P[i]
        if surface!='skin': return (1,1,1)
        c=np.array([1.0,1.0,1.0])
        if lips[i]>0.35:
            mouth=joint('mouth')
            if abs(p[1]-mouth[1])<0.14 and abs(p[0])<0.26 and p[2]>mouth[2]-0.1: c=np.array([0.82,0.55,0.55] if female else [0.86,0.68,0.64])
        for n in 'lr':
            e=eye[n].mean(0); dx=abs(p[0]-e[0]); dy=p[1]-(e[1]+0.24+0.04*(1-(dx/0.25)**2))
            if dx<0.27 and abs(dy)<0.04 and p[2]>e[2]: c=np.array([0.25,0.17,0.12])
        return tuple(c)
    for k in ('skin','shirt','trousers'):
        idx={}; tris=[]; order=[]
        for f,kk in zip(body,kinds):
            if kk!=k: continue
            for i in f:
                if i not in idx: idx[i]=len(order); order.append(i)
            tris+=[tuple(idx[i] for i in t) for t in tri(f)]
        add(k,[B[i] for i in order],[N[i] for i in order],[tone(k,i) for i in order],[custom(i) for i in order],tris)
    # shoes: a smooth shell around each foot, so no toes show
    from scipy.spatial import ConvexHull
    for sgn in (1,-1):
        ids=[i for i in used if P[i,1]<ankle+0.3 and P[i,0]*sgn>0]
        pts=P[ids]; centre=pts.mean(0)
        pts=centre+(pts-centre)*np.array([1.14,1.05,1.06])
        pts[:,1]=np.maximum(pts[:,1],ground)
        hull=ConvexHull(pts)
        order=sorted(set(hull.vertices)); idx={v:n for n,v in enumerate(order)}
        tris=[]; nor=np.zeros((len(order),3))
        for simplex,eq in zip(hull.simplices,hull.equations):
            a,b,c=(idx[v] for v in simplex)
            if np.dot(np.cross(pts[order[b]]-pts[order[a]],pts[order[c]]-pts[order[a]]),eq[:3])<0: b,c=c,b
            tris.append((a,b,c))
            for v in (a,b,c): nor[v]+=eq[:3]
        nor/=np.maximum(np.linalg.norm(nor,axis=1),1e-9)[:,None]
        add('shoes',[pts[v] for v in order],list(nor),[(1,1,1)]*len(order),[custom(ids[v]) for v in order],tris)
    # hair: the scalp, pushed outwards
    brow=max(eye['l'][:,1])+0.42; mid=head[1]
    def scalp(f):
        c=P[f].mean(0)
        if headw[f].mean()<0.5: return False
        front=c[2]-eye['l'].mean(0)[2]
        low=brow if front>-0.25 else (eye['l'].mean(0)[1] if front>-0.75 else neck[1]+(0.35 if not female else 0.15))
        return c[1]>low+0.12*(front>-0.25)
    hf=[f for f in body if scalp(f)]
    order=sorted(set(i for f in hf for i in f)); idx={i:n for n,i in enumerate(order)}
    keep=P.copy(); straighten([hf],30)
    rng=np.random.default_rng(3)
    lift=0.13 if female else 0.08
    H={i:P[i]+N[i]*(lift+rng.random()*0.012) for i in order}
    add('hair',[H[i] for i in order],[N[i] for i in order],[(1,1,1)]*len(order),[(0,0,0,0)]*len(order),[tuple(idx[i] for i in t) for f in hf for t in tri(f)])
    P[:]=keep
    if female:  # long hair falling behind the shoulders
        top=eye['l'].mean(0)[1]+0.3; bottom=neck[1]-0.9; back=min(P[i,2] for i in order)
        rows,cols=10,18; pos=[]; nor=[]; tris=[]
        for r in range(rows+1):
            t=r/rows
            for c in range(cols+1):
                a=math.pi*(0.04+0.92*c/cols)
                rad=0.9+0.12*math.sin(t*2.6)+0.03*math.sin(c*2.3+r)
                z=back+0.85-math.sin(a)*(1.0+0.25*t)
                pos.append(np.array([-math.cos(a)*rad*(1-0.15*t*t), top+(bottom-top)*t, z]))
                nor.append(np.array([-math.cos(a),0.1,-math.sin(a)]))
        for r in range(rows):
            for c in range(cols):
                a=r*(cols+1)+c; b=a+cols+1
                tris+=[(a,b,a+1),(a+1,b,b+1)]
        add('hair',pos,nor,[(1,1,1)]*len(pos),[(0,0,0,0)]*len(pos),tris)
    for n in 'lr':
        order=sorted(groups[f'helper-{n}-eye']); idx={i:k for k,i in enumerate(order)}
        e=P[order].mean(0)
        nor=[(P[i]-e)/np.linalg.norm(P[i]-e) for i in order]
        add('eyewhite',[P[i] for i in order],nor,[(1,1,1)]*len(order),[(0,0,0,0)]*len(order),[tuple(idx[i] for i in t) for f in faces[f'helper-{n}-eye'] for t in tri(f)])
        front=max(P[order][:,2])
        for surface,rad,z in (('iris',0.062,front+0.006),('pupil',0.028,front+0.012)):
            pos=[np.array([e[0],e[1],z])]+[np.array([e[0]+rad*math.cos(a*math.tau/16),e[1]+rad*math.sin(a*math.tau/16),z-0.008]) for a in range(16)]
            add(surface,pos,[np.array([0,0,1.0])]*17,[(1,1,1)]*17,[(0,0,0,0)]*17,[(0,1+a,1+(a+1)%16) for a in range(16)])
    def m(p): return ((-p[0])*0.1,(p[1]-ground)*0.1,(-p[2])*0.1)   # metres, facing -Z
    blob=bytearray()
    def put(fmt,*a): blob.extend(struct.pack('<'+fmt,*a))
    for v in (joint('l-upper-leg'),joint('l-knee'),joint('l-shoulder')):
        q=m(v); put('2f',q[1],q[2])
    put('i',len(out))
    for name,(pos,nor,col,cus,ind) in out.items():
        put('i',len(name)); blob.extend(name.encode()); put('2i',len(pos),len(ind))
        for p in pos: put('3f',*m(p))
        for n in nor: put('3f',-n[0],n[1],-n[2])
        for c in col: put('3f',*c)
        for c in cus: put('4f',*c)
        for k in range(0,len(ind),3): put('3i',ind[k],ind[k+2],ind[k+1])  # Godot winding
    open(f'/home/claude/hide-and-seek/{sex}.bin','wb').write(blob)
    top=max(m(P[i])[1] for i in used); print(sex,len(blob),'height',round(top,2))
