"""Turns logo.svg (AxOS-project/Sleex, docs/assets) into mesh.blood: gradient triangles and outlines."""
import re,sys,math
svg=open(sys.argv[1]).read()
svg=re.sub(r'base64,[^"]*','',svg)
paths=re.findall(r'<path d="([^"]*)" style="fill:url\(#(_Linear\d)\)',svg)
def M(s): return [float(x) for x in s.split(',')]
grads={}
for i,m,body in re.findall(r'<linearGradient id="(\w+)"[^>]*gradientTransform="matrix\(([^)]*)\)">(.*?)</linearGradient>',svg,re.S):
    st=[(float(o),tuple(int(v) for v in (c.split(',') if ',' in c else (255,255,255)))) for o,c in re.findall(r'offset="([\d.]+)" style="stop-color:(?:rgb\(([\d,]+)\)|white)',body) for c in [c or 'w']]
    grads[i]=(M(m),st)
# the wing alone has an extra stretch
def place(k,p):
    x,y=p
    if k=='_Linear3': x=1.02193*x-9.26607
    y-=1116.53
    return ((1.75237*x-379.326-500)/500,(1.75237*y-400.802-500)/500)
def color(k,p):
    (a,b,c,d,e,f),st=grads[k]
    x,y=p[0]-e,p[1]-f; t=(x*a+y*b)/(a*a+b*b)
    t=min(1,max(0,t)); lo=st[0]
    for s in st:
        if s[0]>=t:
            if s[0]==lo[0]: return s[1]
            u=(t-lo[0])/(s[0]-lo[0]); return tuple(l+(h-l)*u for l,h in zip(lo[1],s[1]))
        lo=s
    return st[-1][1]
def flatten(d):
    tok=re.findall(r'[MCLZ]|-?[\d.]+',d); i=0; cur=None; loops=[]; cmd=None
    while i<len(tok):
        if tok[i].isalpha(): cmd=tok[i]; i+=1
        if cmd=='Z': continue
        n={'M':1,'L':1,'C':3}[cmd]
        q=[(float(tok[i+2*j]),float(tok[i+2*j+1])) for j in range(n)]; i+=2*n
        if cmd=='M': loops.append([q[0]]); cmd='L'
        elif cmd=='L': loops[-1].append(q[0])
        else:
            L=math.dist(cur,q[0])+math.dist(q[0],q[1])+math.dist(q[1],q[2]); k=max(1,min(9,int(L/16)))
            chord=math.dist(cur,q[2])
            if L-chord<.3: k=1
            for s in range(1,k+1):
                t=s/k;u=1-t
                loops[-1].append(tuple(u**3*cur[a]+3*u*u*t*q[0][a]+3*u*t*t*q[1][a]+t**3*q[2][a] for a in(0,1)))
        cur=q[-1]
    out=[]
    for l in loops:
        r=[]
        for p in l:
            if not r or math.dist(p,r[-1])>1.2: r.append(p)
        if math.dist(r[0],r[-1])<1.2: r.pop()
        out.append(r)
    return out
def cr(a,b,c): return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
def ears(p):
    if sum(p[i-1][0]*p[i][1]-p[i][0]*p[i-1][1] for i in range(len(p)))<0: p=p[::-1]
    p=p[:]; out=[]
    while len(p)>3:
        best=None
        for i in range(len(p)):
            a,b,c=p[i-1],p[i],p[(i+1)%len(p)]
            if cr(a,b,c)<=1e-9: continue
            if any(q not in(a,b,c) and cr(a,b,q)>=0 and cr(b,c,q)>=0 and cr(c,a,q)>=0 for q in p): continue
            s=math.dist(a,c)
            if best is None or s<best[0]: best=(s,i,(a,b,c))
        if best is None: print('stuck',len(p),file=sys.stderr); break
        out.append(best[2]); p.pop(best[1])
    out.append(tuple(p)); return out
def split(t,lim):
    a,b,c=t; e=[(math.dist(a,b),a,b,c),(math.dist(b,c),b,c,a),(math.dist(c,a),c,a,b)]
    l,p,q,r=max(e)
    if l<lim: return [t]
    # sorted ends give both neighbours the same midpoint
    m=((p[0]+q[0])/2,(p[1]+q[1])/2)
    return split((p,m,r),lim)+split((m,q,r),lim)
V=[];T=[];tv=[0];O=[];ov=[0]
for d,k in paths:
    loops=flatten(d); print(k,[len(l) for l in loops],file=sys.stderr)
    idx={}
    for l in loops[:1] if len(loops)==1 else loops:
        for t in ears(l):
            for s in split(t,62):
                for p in s:
                    if p not in idx:
                        idx[p]=len(V); V.append(place(k,p)+color(k,p))
                    T.append(idx[p])
        O+= [idx[p] for p in l+[l[0]]]
    tv.append(len(T)); ov.append(len(O))
f=lambda x:f'{x:.4f}'
print(len(V),'verts',len(T)//3,'tris',len(O),'outline',file=sys.stderr)
w=open('mesh.blood','w')
w.write('/// Made by mesh.py from the Sleex logo. Points are centred, -1 to 1.\nnamespace logolab\n\n')
def arr(n,ty,xs): w.write(f'const {n}: [{ty}; {len(xs)}] = [{", ".join(xs)}]\n')
arr('VX','f32',[f(v[0]) for v in V]);arr('VY','f32',[f(v[1]) for v in V])
arr('VC','u32',['0x%02x%02x%02x'%tuple(round(c) for c in v[2:]) for v in V])
arr('TRI','u64',[str(i) for i in T]);arr('TRI_AT','u64',[str(i) for i in tv])
arr('OUT','u64',[str(i) for i in O]);arr('OUT_AT','u64',[str(i) for i in ov])
# preview
s='<svg xmlns="http://www.w3.org/2000/svg" viewBox="-1 -1 2 2" width="500" height="500"><rect x="-1" y="-1" width="2" height="2" fill="#111113"/>'
for i in range(0,len(T),3):
    t=[V[j] for j in T[i:i+3]]; c='#%02x%02x%02x'%tuple(round(sum(v[n] for v in t)/3) for n in(2,3,4))
    s+=f'<polygon points="{" ".join(f"{v[0]},{v[1]}" for v in t)}" fill="{c}" stroke="{c}" stroke-width=".004"/>'
open('mesh.svg','w').write(s+'</svg>')
