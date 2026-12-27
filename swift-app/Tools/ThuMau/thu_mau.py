# Thử màu film ngay trên Linux, không cần máy Mac: dịch phần màu của Shaders.metal bằng clang++ (inc/metal_stdlib giả lập Metal), bảng màu chép từ Grade.swift.
# Đã so với ảnh dựng thật: lệch trung bình 1 tới 5 trên 255, chủ yếu ở nét chi tiết. Cần numpy, Pillow, clang.
#   import thu_mau as t; t.render('anh.png', t.use(t.DEF, 'vang200'), 900, save='ra.png')
# Ảnh vào dùng thẳng mã màu Display P3 như app; đổi công thức trong Grade.swift thì sửa cả ở đây.
import numpy as np, json, ctypes, os, subprocess, tempfile
from PIL import Image
HERE=os.path.dirname(os.path.abspath(__file__));R=os.path.join(HERE,'../../NangFilm/')
def build():
    d=tempfile.mkdtemp();s=open(R+'Engine/Shaders.metal',encoding='utf8').read().split('// ---- Xóa phông')[0]
    open(d+'/mau.metal','w').write('\n'.join(l for l in s.split('\n') if 'discard_fragment' not in l))
    subprocess.run(['clang++','-x','c++','-std=c++17','-O3','-march=native','-ffast-math','-Xclang','-cl-single-precision-constant','-Wno-everything','-I'+HERE+'/inc','-I'+d,'-shared','-fPIC',HERE+'/dung.cpp','-o',d+'/libmau.so','-lpthread'],check=True)
    return ctypes.CDLL(d+'/libmau.so')
lib=build()
F=lambda a: a.ctypes.data_as(ctypes.c_void_p)
f=ctypes.c_float; I=ctypes.c_int
LW=np.array([.2126,.7152,.0722],np.float32)
looks={x['id']:x for x in json.load(open(R+'Resources/looks.json'))}
cams={x['id']:x for x in json.load(open(R+'Resources/cams.json'))}
ID=[0,.25,.5,.75,1]
DEF=dict(cam='nang',look='amban',amt=.85,neg=.45,ana=.45,exp=0,con=0,hi=0,sh=0,wh=0,bk=0,warm=0,tint=0,sat=0,dh=0,nr=0,pop=0,aw=0,smooth=0,bright=0,rosy=0,even=0,heal=0,deep=0,shp=.1,depth=.5,grain=.18,vig=.24,hal=.1,push=0,bm=0,fd=0,gz=.25,leak=0,dust=.2,fringe=0,flash=0,lks=.25,fe=0,pr=0,rx=.5,ry=.45,rr=0,rex=0,rwm=0,rsat=0,rinv=False,qs=[0]*8,qk=[0]*8,ql=[0]*8,sk=0,cvs=dict(m=ID,r=ID,g=ID,b=ID),sc=.6,sa=0,hc=.1,ha2=0,pw=0,fcg=[],mem=0)
HU=np.array([0,30,60,120,170,215,250,310,360],np.float32)
lum=lambda c:c@LW
cl=lambda x:np.clip(x,0,1)
def mixhue(c,hs,hk,hl):
    if len(hk)==0: return c
    top=c.max(-1);ch=top-c.min(-1);s=np.where(ch<1e-4,1,ch);r,g,b=c[...,0],c[...,1],c[...,2]
    h=60*np.where(top==r,(g-b)/s,np.where(top==g,(b-r)/s+2,(r-g)/s+4));h=np.where(h<0,h+360,h)
    at=lambda a:np.interp(h,HU,np.append(a,a[0]))
    y=lum(c);w=np.radians(at(hs));k=at(hk);cb=(b-y)/1.8556*k;cr=(r-y)/1.5748*k
    dr=1.5748*(cb*np.sin(w)+cr*np.cos(w));db=1.8556*(cb*np.cos(w)-cr*np.sin(w));dg=-(.2126*dr+.0722*db)/.7152
    y=cl(y*(1+at(hl)*ch));q=np.ones_like(y)
    for d in (dr,dg,db):
        with np.errstate(all='ignore'):
            q=np.where(y+d>1,np.minimum(q,(1-y)/d),q);q=np.where(y+d<0,np.minimum(q,-y/d),q)
    o=np.stack([y+dr*q,y+dg*q,y+db*q],-1);return np.where((ch<1e-4)[...,None],c,o)
def curve(x,c):
    i=np.minimum(3,(x*4).astype(int));t=x*4-i;c=np.asarray(c,float)
    sl=np.zeros(5);sl[0]=c[1]-c[0];sl[4]=c[4]-c[3]
    for n in (1,2,3):
        a,b=c[n]-c[n-1],c[n+1]-c[n];sl[n]=0 if a*b<=0 else 2*a*b/(a+b)
    u=t*t;v=u*t;return c[i]*(2*v-3*u+1)+sl[i]*(v-2*u+t)+c[i+1]*(3*u-2*v)+sl[i+1]*(v-u)
def js(c,k):
    if k['id']=='goc': return c
    if k['bw']: q=np.repeat((c@np.array([.35,.5,.15]))[...,None],3,-1)
    else:
        v=lum(c)[...,None];s=k['s']*(1-k['m']*np.minimum(1,3*np.maximum(0,c[...,1:2]-np.maximum(c[...,0:1],c[...,2:3]))))
        q=mixhue(v+(c-v)*s,k['hs'],k['hk'],k['hl'])
    x=cl(q);x=x+(x*x*(3-2*x)-x)*k['c'] if not k['cv'] else curve(x,k['cv'])
    l,g=np.array(k['l']),np.array(k['g']);o=l+cl(x)**(1/np.array(k['y']))*(g-l)
    v=cl(lum(o))[...,None];return o+np.array(k['a'])*(1-v)**2+np.array(k['h'])*v*v
def negf(c,a,pp):
    li=np.maximum(1e-4,cl(c))**2.2;y=np.maximum(1e-4,lum(li))[...,None];ly=np.log2(y/.18)*(1+.2*pp);G=np.array([.66,.635,.585])*(1+.12*pp)
    x=ly+(np.log2(li/.18)*(1+.2*pp)-ly)*(1.16+.1*pp);o=.028+.945/(1+np.exp(-x*G*1.1));oy=lum(o)[...,None];ch=(o.max(-1)-o.min(-1))[...,None]
    k=np.where(ch>.42,(.42+.3*(1-np.exp(-(ch-.42)/.3)))/np.maximum(ch,1e-6),1);o=oy+(o-oy)*k;return c+(o-c)*a
def skin(c):
    y=c@np.array([.299,.587,.114]);a=((c[...,0]-y)*.713-.1)/.1;b=((c[...,2]-y)*.564+.08)/.1;return (cl(1.8-a*a-b*b)*cl((y-.12)/.15))[...,None]
def grade(p,c,look=None):
    k=look or looks[p['look']];white=1
    if p['pw']>0: white=max(.6,grade({**p,'pw':0},np.ones((1,3)),k).max())
    lift=max(0,p['pw']/white-1) if p['pw']>0 else 0
    if k['id']=='goc': o=c
    elif k['bw']: y=lum(c)[...,None];o=y+(js(c,k)-y)*max(p['amt'],.5)
    else: o=c+(js(c,k)-c)*(p['amt']*(1-.3*skin(c)))
    if p['neg'] and not k['bw']: o=negf(o,p['neg']*(1-.5*skin(c)),p['push'])
    if p['deep']: o=o*(1-p['deep']*.42*np.maximum(0,o.max(-1)-o.min(-1))[...,None]**1.4)
    if p['sk'] or any(p['qs']+p['qk']+p['ql']): o=mixhue(cl(o),[x*32 for x in p['qs']],[1+x+(p['sk'] if i==1 else 0) for i,x in enumerate(p['qk'])],[x*.7 for x in p['ql']])
    if p['sa'] or p['ha2']:
        def tn(h): 
            v=np.array([.5-.5*max(-1,min((n+h*12)%12-3,9-(n+h*12)%12,1)) for n in (0,8,4)]);return v-lum(v)
        y=cl(lum(o))[...,None];o=o+tn(p['sc'])*p['sa']*.34*(1-y)**2*np.minimum(1,y*6+.25)+tn(p['hc'])*p['ha2']*.34*y*y*np.minimum(1,(1-y)*6+.25)
    if k['bn'] or k['bt'] is not None:
        y=cl(lum(o))[...,None];w=(1-cl(y/.32))**2;o=y+(o-y)*(1-w*k['bn'])+np.array(k['bt'] or [0,0,0])*w
    if lift>0: y=cl(lum(o)/white)[...,None];o=o*(1+lift*y*y)
    return o
_g=np.arange(33)/32;_G=np.stack(np.meshgrid(_g,_g,_g,indexing='ij'),-1)[...,::-1]
def al(a): return np.ascontiguousarray(a,np.float32)
def rgba(a): return al(np.concatenate([a,np.ones(a.shape[:2]+(1,))],-1))
def table(p,look=None): return rgba4(cl(grade(p,_G,look)))
def rgba4(a): return al(np.concatenate([a,np.ones(a.shape[:-1]+(1,))],-1))
def facemap(Fc,W,H):
    k=min(1,384/max(W,H));w,h=int(W*k),int(H*k);G=np.full((h,w),128.);B=np.zeros((h,w));A=B.copy();Y,X=np.mgrid[:h,:w]+.5
    def a(cx,cy,rx,ry,hd):
        d=np.hypot((X-cx)/rx,(Y-cy)/ry);t=np.where(d<hd,1,cl((1-d)/(1-hd)));return t*t*(3-2*t)
    for v in Fc:
        g=128+max(-1.9,min(1.9,v[4]))*64;t=a(v[0]*w,(v[1]+v[3]*.08)*h,v[2]*w*1.55,v[3]*h*1.7,.5);G+=(g-G)*t;B+=(255-B)*t
        if len(v)>10 and v[5]>=0:
            bw=v[2]*2*w
            for x,y,rx,ry in ((v[5],v[6]-v[3]*.03,.2,.15),(v[7],v[8]-v[3]*.03,.2,.15),(v[9],v[10],.27,.14)): A+=(255-A)*a(x*w,y*h,bw*rx,bw*ry,.55)
    return al(np.stack([G*0,G/256,B/255,1-A/255],-1))
_c={}
def base(path,side):
    if (path,side) in _c: return _c[path,side]
    i=Image.open(path).convert('RGB');icc=i.info.get('icc_profile')
    if max(i.size)>side: i=i.resize([round(x*side/max(i.size)) for x in i.size],Image.LANCZOS)
    a=rgba(np.asarray(i)/255.);H,W=a.shape[:2];small=lambda w,h:rgba(np.asarray(i.resize((w,h),Image.BOX if w*2<W else Image.BILINEAR))/255.)
    tw=max(1,round(W/H*64));g=np.empty((576,tw,4),np.float32);lib.grid(F(small(tw,64)),tw,64,f(min(W,H)),f(H),F(g))
    k=min(1,512/max(W,H));w,h=int(W*k),int(H*k);s=small(w,h);br=np.empty_like(s);lib.bright(F(s),w,h,F(br));out=[]
    for z in (.011,.042):
        t=np.empty_like(s);o=np.empty_like(s);q=f(max(.6,min(w,h)*z));lib.blur(F(br),w,h,f(1),f(0),q,F(t));lib.blur(F(t),w,h,f(0),f(1),q,F(o));out.append(o)
    _c[path,side]=(a,g,out[0],out[1],icc);return _c[path,side]
def use(p,id,look=None):
    k=look or looks[id];p=dict(p,look=id,grain=k['gr'],vig=k['v'],hal=k['ha'],depth=k['dp']);return p
def render(path,p,side=900,look=None,mask=None,save=None):
    p={**DEF,**p};k=look or looks[p['look']];a,g,g1,g2,icc=base(path,side);H,W=a.shape[:2]
    U=['zx','zy','a','b','c','d','tx','ty','amt','smooth','bright','rosy','even','exp','con','hi','sh','wh','bk','warm','tint','sat','dh','nr','grain','gz','vig','hal','leak','depth','pop','shp','skp','ana','heal','fringe','fe','pr','fd','bm','rr','rx','ry','rex','rwm','rsat','rinv','headroom','hasMask','hasFace','flash','leakN','hasDust','hasProt','seed','outScale']+['']*24+['hx','hy','hw','hh','cool','','','','mem','','','']
    v=dict(p);v.update({'zx':W,'zy':H,'a':1,'d':1,'b':0,'c':0,'tx':0,'ty':0,'skp':k['skp'],'headroom':1,'heal':0,'hasMask':0,'hasFace':0,'leakN':0,'hasDust':0,'hasProt':0,'seed':0,'outScale':.6,'':0,'hx':0,'hy':0,'hw':1,'hh':1})
    if k['id']=='goc': v['amt']=0
    v['cool']=.85*min(1,p['amt']*1.2) if k['id']=='lamchieu' else 0
    one=np.ones((1,1,4),np.float32);M=one;fm=one
    if mask is not None: M=rgba(np.repeat(np.asarray(Image.open(mask).convert('RGB'))[...,:1],3,-1)/255.);v['hasMask']=1
    else: v['pop']=0
    if p['fcg']: fm=facemap(p['fcg'],W,H);v['hasFace']=1
    u=al(np.array([float(v[x]) for x in U]));assert len(u)==lib.usize(),(len(u),lib.usize())
    o=np.empty_like(a);L=table(p,look)
    lib.color(F(u),F(a),W,H,F(L),F(g),g.shape[1],576,F(g1),F(g2),g1.shape[1],g1.shape[0],F(M),M.shape[1],M.shape[0],F(fm),fm.shape[1],fm.shape[0],F(o))
    r=(cl(o[...,:3])*255+.5).astype(np.uint8)
    if save: Image.fromarray(r).save(save,icc_profile=icc)
    return r
