#include <mau.metal>
#include <thread>
#include <atomic>
using T2=texture2d<float>;
static T2 T(const float*d,int w,int h){T2 t;t.m.push_back({d,w,h});return t;}
template<class F>static void par(int h,F f){std::atomic<int>n{0};std::vector<std::thread>v;for(int i=0;i<4;i++)v.emplace_back([&]{int y;while((y=n++)<h)f(y);});for(auto&t:v)t.join();}
template<class F>static void pass(float*o,int w,int h,F f){par(h,[&](int y){for(int x=0;x<w;x++){VOut v;v.pos=mk4(x+.5f,y+.5f,0,1);v.uv=mk2((x+.5f)/w,(y+.5f)/h);*(float4*)(o+4*(y*(size_t)w+x))=f(v);}});}
extern "C"{
void grid(const float*th,int tw,int H,float mn,float h,float*out){T2 t=T(th,tw,H);texture2d<float,access::write> o;o.m.push_back({out,tw,H*9});o.wr=out;texture2d<float,access::sample> s;s.m=t.m;GridU g{mn,h};par(H*9,[&](int y){for(int x=0;x<tw;x++)gridCS(s,o,g,(uint2){(uint)x,(uint)y});});}
void bright(const float*a,int w,int h,float*o){T2 t=T(a,w,h);pass(o,w,h,[&](VOut v){return brightFS(v,t);});}
void blur(const float*a,int w,int h,float dx,float dy,float s,float*o){T2 t=T(a,w,h);BlurU b{dx,dy,s,0};pass(o,w,h,[&](VOut v){return blurFS(v,b,t);});}
int usize(){return sizeof(ColorU)/4;}
void color(const float*u,const float*a,int w,int h,const float*lut,const float*g,int gw,int gh,const float*g1,const float*g2,int sw,int sh,const float*mask,int mw,int mh,const float*face,int fw,int fh,float*o){
 T2 t=T(a,w,h),G=T(g,gw,gh),A=T(g1,sw,sh),B=T(g2,sw,sh),M=T(mask,mw,mh),F=T(face,fw,fh);texture3d<float> L3;L3.d=lut;static float4 one=mk4(1);T2 W=T((float*)&one,1,1);const ColorU&U=*(const ColorU*)u;
 pass(o,w,h,[&](VOut v){return colorFS(v,U,t,L3,G,A,B,M,F,W,W,W,W,W);});}
}
