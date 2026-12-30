# Nướng bảng màu cho từng màu film từ số liệu công bố của hãng phim (spectral-film-lut 0.20.1, MIT, Jan Lohse).
# pip install spectral-film-lut==0.20.1 ; python nuong_phim.py NangFilm/Resources
import numpy as np,sys
import spectral_film_lut as S
from spectral_film_lut.film_spectral import FilmSpectral as F
from spectral_film_lut.core.utils import film_conversion
n=33;g=np.linspace(0,1,n);r=np.stack(np.meshgrid(g,g,g,indexing='ij'),-1).reshape(-1,1,3)
LW=np.array([.2126,.7152,.0722]);M=np.array([[.4124564,.3575761,.1804375],[.2126729,.7151522,.0721750],[.0193339,.1191920,.9503041]])
lin=np.where(r<=.04045,r/12.92,((r+.055)/1.055)**2.4)
P,C,V=S.KODAK_PORTRA_ENDURA,S.FUJI_CA_MAXIMA,S.KODAK_2383
# id: âm bản, giấy, tương phản, phơi sáng, nhiệt màu cảnh, đèn in đỏ/lục/lam, độ rực, trắng giấy, đen nhấc
T=dict(
 hanoi=(S.FUJI_C200,C,.68,.48,7000,(0,0,0),.92,.998,.010),
 phoco=(S.KODAK_GOLD_200,P,.76,.36,7500,(0,0,0),.95,.98,.0),
 vang200=(S.KODAK_GOLD_200,P,.82,.34,8400,(0,2,0),1.05,.98,.0),
 cangay400=(S.KODAK_ULTRAMAX_400,P,.98,.10,6900,(0,0,0),1.14,.998,.0),
 mem160=(S.KODAK_PORTRA_160,P,.56,1.0,6700,(0,0,0),.84,.998,.012),
 chandung=(S.KODAK_PORTRA_400,P,.72,.34,6800,(0,0,0),.92,.998,.0),
 dem800=(S.KODAK_PORTRA_800,P,.74,.48,5300,(0,0,0),.98,.98,.022),
 amban=(S.KODAK_VERICOLOR_III,P,.62,.62,7300,(0,0,0),.90,.975,.030),
 thiennhien=(S.KODAK_EKTAR_100,P,.88,.16,6000,(0,0,0),1.24,.998,.0),
 xanh400=(S.FUJI_SUPERIA_XTRA_400,C,.82,.20,6100,(0,0,0),1.0,.998,.012),
 xanh200=(S.FUJI_SUPERIA_REALA,C,.66,.52,6500,(0,0,0),.88,.998,.012),
 pho=(S.AGFA_VISTA_100,P,.92,.08,5900,(0,0,0),.76,.965,.016),
 nauam=(S.KODAK_5207,V,.76,.16,10200,(0,0,0),.95,.985,.026),
 lamchieu=(S.KODAK_5219,V,.76,.24,4000,(0,0,0),1.0,.985,.022),
 demngoc=(S.KODAK_5219,V,.80,.35,5500,(0,0,0),1.0,.985,.008),
 phimtruong=(S.KODAK_5213,V,.62,.50,6300,(0,0,0),.70,.965,.040),
 dienanh50=(S.KODAK_5203,V,.92,.22,7600,(0,0,0),1.02,.985,.0),
 hophach=(S.KODAK_ULTRAMAX_400,P,.88,.12,8300,(0,0,0),.95,.965,.0),
 he98=(S.FUJI_NATURA_1600,C,.90,.28,6800,(0,0,0),1.08,.985,.006),
 dem=(S.KODAK_5207,V,.94,.12,6100,(0,0,0),1.14,.985,.008),
 duongban=(S.FUJI_PROVIA_100F,None,.74,-.05,6500,(0,0,0),.92,.998,.0),
 hn88=(S.KODAK_5247_II,V,.58,.42,6400,(0,0,0),.74,.985,.035),     # đoán mù máy ảnh vòng 21 đến 23: đen L 10,6 và b +16 (film 4 và +3) làm lộ ảnh lọc; bớt nhấc đen, trắng sáng hơn, bớt vàng
 xua=(S.KODAK_5250,V,.70,.34,13500,(0,0,0),.80,.94,.075),
 lien=(S.FUJI_INSTAX_COLOR,None,.68,.08,6300,(0,0,0),.80,.95,.035),
 nangtat=(S.KODAK_EKTAR_100,P,.92,.05,9000,(0,0,0),1.0,.97,.0),
 rungngoc=(S.FUJI_SUPERIA_REALA,C,.90,.08,5500,(0,0,0),1.18,.98,.0),
 chieu=(S.KODAK_ULTRAMAX_400,P,.80,.24,8600,(0,0,0),.95,.975,.0),
)
DAM=.7   # stop
XL=dict(rungngoc=28,hophach=26,he98=10,duongban=12,hn88=18,hanoi=16,xanh200=16,lamchieu=7,mem160=4,phoco=10,vang200=9,chieu=2,nauam=4)   # xoay lá về lục ngọc (độ)
def goi(T,f):
    import lzma
    D=T.copy(); D[:,1:]-=T[:,:-1]; open(f,'wb').write(lzma.compress(D.tobytes(),check=lzma.CHECK_CRC32,preset=6))

def la(o,d,va):
    # sắc lá theo ảnh film thật (góc Lab 120 đến 140); lam và đỏ rất rực thì bớt, như lớp nhuộm chặn lại
    f=lambda t:np.where(t>.008856,np.cbrt(np.maximum(t,1e-9)),7.787*t+16/116);W=M.sum(1)
    li=np.where(o<=.04045,o/12.92,((o+.055)/1.055)**2.4);X=f((li@M.T)/W);L=116*X[...,1]-16;a=500*(X[...,0]-X[...,1]);b=200*(X[...,1]-X[...,2])
    h=np.degrees(np.arctan2(b,a))%360;C=np.hypot(a,b);dd=lambda c,w:np.exp(-(((h-c+180)%360-180)/w)**2)
    h2=np.radians(h+d*dd(118,22)-14*dd(292,20)+va*dd(80,13)*np.clip((C-34)/20,0,1));C=C*(1-.18*dd(32,22)*np.clip((C-25)/30,0,1))*(1-.28*dd(285,32)*np.clip((C-14)/22,0,1))*(1+.14*dd(82,16)*np.clip((C-34)/16,0,1));a,b=C*np.cos(h2),C*np.sin(h2)
    # da sáng: kéo về sắc da đo trên ảnh film thật (khoảng 57 độ), không ngả vàng
    G=lambda x,u,v:(lambda z:z*z*(3-2*z))(np.clip((x-u)/(v-u),0,1));w=G(L,50,68)*G(C,5,10)*(1-G(C,30,42))*G(h,25,40)*(1-G(h,88,104));h2=h2+np.radians((57-h)*.6*w);a,b=C*np.cos(h2),C*np.sin(h2)
    y=(L+16)/116;g=lambda t:np.where(t>.206893,t**3,(t-16/116)/7.787);q=np.stack([g(y+a/500),g(y),g(y-b/200)],-1)*W@np.linalg.inv(M).T;q=np.clip(q,0,1)
    return np.where(q<=.0031308,q*12.92,1.055*q**(1/2.4)-.055)
def sang_lab(l):
    f=lambda t:np.where(t>.008856,np.cbrt(np.maximum(t,1e-9)),7.787*t+16/116);X=f((l@M.T)/M.sum(1))
    return 116*X[...,1]-16,500*(X[...,0]-X[...,1]),200*(X[...,1]-X[...,2])
def giu(o,K):
    # khóa sắc theo màu thật của vật: hoa vàng vẫn vàng, áo đỏ vẫn đỏ, lá vẫn lục; độ sáng và độ mềm vẫn của phim
    G=lambda x,u,v:(lambda z:z*z*(3-2*z))(np.clip((x-u)/(v-u),0,1));dg=lambda x,y:(x-y+180)%360-180
    Li,a,b=sang_lab(lin);hi=np.degrees(np.arctan2(b,a))%360;Ci=np.hypot(a,b)
    li=np.where(o<=.04045,o/12.92,((o+.055)/1.055)**2.4);L,a,b=sang_lab(li);h=np.degrees(np.arctan2(b,a))%360;C=np.hypot(a,b)
    dd=lambda c,w:np.exp(-(dg(hi,c)/w)**2);am=.9 if K>=8000 else 1.
    wv=dd(90,22)*G(Ci,32,54)*am;wd=dd(32,24)*G(Ci,36,58)*am;wl=dd(130,26)*G(Ci,8,20)*am
    L=L-wv*.8*np.maximum(L-Li-1,0)-wd*.4*np.maximum(L-Li-4,0)      # chỗ rực mà sáng quá thì hết chỗ cho màu
    h=h+wv*.92*dg(hi+1,h);C=C+wv*np.maximum(.9*Ci*np.clip((111-L)/30,.4,1)-C,0)
    # trời xanh nhạt và hoa hồng, đỏ không được bạc thành xám
    wb=dd(258,34)*G(Ci,9,22)*G(Li,38,55);h=h+wb*.85*dg(np.clip(hi-6,225,262),h)*(1-.6*G(C,22,42));C=C+wb*np.maximum(.48*Ci*np.clip((104-L)/26,.15,1)-C,0)
    C=C+wd*np.maximum(.86*Ci*np.clip((104-L)/30,.4,1)-C,0)
    h=h+wd*.8*np.minimum(dg(hi+4,h),0);h=h+wl*(.85*np.maximum(dg(126,h),0)+.7*np.minimum(dg(140,h),0))*(C>4)
    C=C+wl*np.maximum(np.minimum((.8 if K>5000 else .62)*Ci,24 if K>5000 else 17)*np.clip((104-L)/40,.2,1)-C,0)   # lá trên film thật: độ rực giữa 22, góc 126 đến 148
    a,b=C*np.cos(np.radians(h)),C*np.sin(np.radians(h));y=(L+16)/116;g=lambda t:np.where(t>.206893,t**3,(t-16/116)/7.787)
    q=np.stack([g(y+a/500),g(y),g(y-b/200)],-1)*M.sum(1)@np.linalg.inv(M).T
    # màu vượt khung thì bớt rực, giữ nguyên độ sáng
    Y=(q@LW)[...,None];d=q-Y;r=np.where(d>1e-9,(1-Y)/np.maximum(d,1e-9),np.where(d<-1e-9,Y/np.maximum(-d,1e-9),9.)).min(-1,keepdims=True);q=np.clip(Y+d*np.clip(r,0,1),0,1)
    return np.where(q<=.0031308,q*12.92,1.055*q**(1/2.4)-.055)
# nét riêng của từng máy: ám nhẹ theo độ sáng (a, b tại L 0, 20, 45, 70, 88, 100), nằm trong khoảng đo được trên 48 ảnh film thật
NET=dict(
 amban=((2,4),(2,5),(0,5),(0,4),(0,2),(0,.5)),
 he98=((-4,-1),(-8,0),(-7,1),(-3,0),(-1,0),(0,0)),
 dem=((-2,-6),(-3,-7),(-1,-2),(-1,-3),(0,-2),(0,0)),
 hn88=((2,2),(3,4),(2,3),(1,3),(0,2),(0,1)),
 phimtruong=((-3,-3),(-5,-5),(-2,-1),(1,2),(1,3),(0,2)),
)
def net(o,k):
    if k not in NET: return o
    G=lambda x,u,v:(lambda z:z*z*(3-2*z))(np.clip((x-u)/(v-u),0,1))
    li=np.where(o<=.04045,o/12.92,((o+.055)/1.055)**2.4);L,a,b=sang_lab(li);t=np.array(NET[k],float);X=[0,20,45,70,88,100]
    h=np.degrees(np.arctan2(b,a))%360;C=np.hypot(a,b);da=np.exp(-(((h-55+180)%360-180)/34)**2)*G(C,3,12)*G(L,18,36)   # da thì ám ít hơn
    lc=np.exp(-(((h-125+180)%360-180)/32)**2)*G(C,6,16)   # lá cũng vậy
    w=(1-.75*da)*(1-.75*lc)*(1-.6*G(C,30,60));a=a+np.interp(L,X,t[:,0])*w;b=b+np.interp(L,X,t[:,1])*w
    y=(L+16)/116;g=lambda t:np.where(t>.206893,t**3,(t-16/116)/7.787);q=np.clip(np.stack([g(y+a/500),g(y),g(y-b/200)],-1)*M.sum(1)@np.linalg.inv(M).T,0,1)
    return np.where(q<=.0031308,q*12.92,1.055*q**(1/2.4)-.055)
def mot(k):
    ne,pr,ga,ex,K,li,ps,wh,bk=T[k];mx=.3*lin.max(-1,keepdims=True)+.7*(lin@LW)[...,None];l2=lin/(1-.55*mx**1.5)*2**ex;y=np.maximum(l2@LW,1e-5)[...,None];l2=l2*(y/.18)**(ga-1)
    # đồ vật càng rực thì ăn sáng càng ít: hoa đỏ, hoa vàng giữ đậm chứ không nhạt thành kem
    t=lin.max(-1,keepdims=True);q=np.clip(((t-lin.min(-1,keepdims=True))/np.maximum(t,1e-6)-.62)/.33,0,1);do=np.clip(1-2.5*(np.maximum(lin[...,1:2],lin[...,2:3])-lin[...,:1])/np.maximum(t-lin.min(-1,keepdims=True),1e-6),0,1);rg=np.clip((lin[...,:1]-lin[...,1:2])/np.maximum(t-lin.min(-1,keepdims=True),1e-6),0,1);l2=l2*2**(-(.32+(DAM-.32)*np.clip(rg*1.4,0,1))*q*q*(3-2*q)*do)   # vàng thì chỉ bớt nhẹ
    o=film_conversion((l2@M.T).astype(np.float32),F(ne),F(pr) if pr else None,gamma_func='sRGB',exp_kelvin=6500,red_light=li[0],green_light=li[1],blue_light=li[2])
    # sắc ấm lạnh của cảnh: lệch nhiệt màu trước khi vào phim
    if K!=6500:
        from spectral_film_lut.core.color_processing import CCT_to_XYZ
        w=np.linalg.inv(M)@(CCT_to_XYZ(6500*6500/K,1.)/CCT_to_XYZ(6500,1.)*M.sum(1));w=w/(w@LW)
        o=film_conversion(((l2*w)@M.T).astype(np.float32),F(ne),F(pr) if pr else None,gamma_func='sRGB',exp_kelvin=6500)
    o=np.clip(np.asarray(o,float),0,1);v=(o@LW)[...,None];o=np.clip(v+(o-v)*ps,0,1);o=la(o,XL.get(k,8),0 if K>=8000 else 10);d0=o[0,0]@LW;o=np.maximum(o-d0*.72*(1-o)**5,0);w=o[-1,0];wy=w@LW
    y=np.clip((o@LW)[...,None]/wy,0,1);ch=(o.max(-1)-o.min(-1))[...,None];pl=1-np.clip(ch/.3,0,1)
    # vùng sáng của giấy in rạp và giấy ảnh hơi ngả vàng: máy scan cân lại, nên gỡ sắc ám của trục xám ở nửa sáng
    tx=o.reshape(n,n,n,3)[range(n),range(n),range(n)];ly=tx@LW;cx=tx-ly[:,None];y0=o@LW;cs=np.stack([np.interp(y0,ly,cx[:,i]) for i in range(3)],-1);z=np.clip((y-.5)/.35,0,1);z=z*z*(3-2*z)
    o=o-cs*z*pl*(1.05 if k=='vang200' else 1.05 if k=='nauam' else .35 if K>=8000 and k!='nauam' else .8);w=o[-1,0];wy=w@LW
    o=o-(w-wy)*.95*y**2.2*pl;o=o*(1+(wh/wy-1)*y**1.5);o=np.maximum(o,0)
    o=net(giu(np.clip(o,0,1),K),k);o=o+(bk*(1-np.clip(o,0,1))**6 if bk else 0);return np.clip(o,0,1).reshape(n,n,n,3).astype(np.float32)
if __name__=='__main__':
    # ghi phim.bin (lam, lục, đỏ; đỏ chạy nhanh nhất) theo số thứ tự "ph" trong looks.json
    import json,os
    R=sys.argv[1];L=sorted((x for x in json.load(open(R+'/looks.json')) if 'ph' in x),key=lambda x:x['ph'])
    # nén cho app nhẹ đi 2 MB: mỗi lớp lam chỉ ghi phần chênh so với lớp trước, rồi nén xz. Đọc lại ở Catalog.film.
    T=np.stack([(mot(x['id']).transpose(2,1,0,3)*255+.5).astype(np.uint8) for x in L]); goi(T,R+'/phim.bin')
