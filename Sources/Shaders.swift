import simd

/// Must match `U` in the shader source, field for field.
struct Uniforms {
    static let one = SIMD4<Float>(repeating: 1), none = SIMD4<Float>(0, 9, 0, 0)
    var c = (one, one, one, one)
    /// The last beats: direction from the album (radians), age in seconds, strength, a random number.
    var kicks = (none, none, none, none, none, none)
    var mood = SIMD4<Float>(repeating: 0.5)
    var size = SIMD2<Float>(1, 1), notch = SIMD2<Float>(0, 0)
    var flow: Float = 0, pulse: Float = 0, energy: Float = 0, bass: Float = 0
    var intensity: Float = 0, thickness: Float = 14, glow: Float = 0.7, wrapNotch: Float = 0
    var edgeA: Float = 0, edgeB: Float = 0, edgeMix: Float = 0, edgePos: Float = 0
    var edgeBright: Float = 0.85, card: Float = 1, hue: Float = 0, artMix: Float = 1
    var voice: Float = 0, light: Float = 1, style: Float = 0, sat: Float = 1
    var spread: Float = 1, coverSize: Float = 1, corner: Float = 0.09, bounce: Float = 1
}

// Compiled at launch, so building does not need the separate Metal toolchain.
let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct U { float4 c[4]; float4 kicks[6]; float4 mood; float2 size,notch;
  float flow,pulse,energy,bass, intensity,thickness,glow,wrapNotch, edgeA,edgeB,edgeMix,edgePos, edgeBright,card,hue,artMix, voice,light,style,sat, spread,coverSize,corner,bounce; };
struct V { float4 pos [[position]]; float2 uv; };
constant float TAU=6.2831853;
vertex V vmain(uint i [[vertex_id]]) {
  float2 p = float2((i<<1)&2, i&2); V o; o.pos = float4(p*2-1,0,1); o.uv = float2(p.x,1-p.y); return o;
}
float hash(float2 p){ p=fract(p*float2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
float noise(float2 p){ float2 i=floor(p),f=fract(p); f=f*f*f*(f*(f*6-15)+10);
  return mix(mix(hash(i),hash(i+float2(1,0)),f.x),mix(hash(i+float2(0,1)),hash(i+1),f.x),f.y); }
// The cover's four colours as an endless ring, in linear light.
float3 tone(constant U& u,float x){
  x=fract(x+u.hue)*4; int i=int(x)&3; float f=smoothstep(0.0,1.0,fract(x));
  float3 a=u.c[i].rgb,b=u.c[(i+1)&3].rgb; return mix(a*a,b*b,f);
}
float3 pure(float3 c,float k){ float g=dot(c,float3(0.30,0.59,0.11)); return max(mix(float3(g),c,k),0.0); }   // keeps mixed colours from going grey
// How a beat swells and fades.
float life(float age){ return smoothstep(0.0,0.16,age)*exp(-1.5*age)*(1-smoothstep(1.1,1.9,age)); }
constant float2 ALBUM=float2(0.0,-0.13);                                // where the cover sits, in screen heights from the middle

constexpr sampler S(filter::linear,mip_filter::linear,address::mirrored_repeat);
constexpr sampler C(filter::linear,address::clamp_to_edge);

// The backgrounds. All soft, on black, without shapes or lines. Drawn small.
float3 fades(float2 p,constant U& u){ float3 c=0;                        // colours resting behind the album, drifting slowly
  for(int i=0;i<3;i++){ float a=u.flow*(0.5+0.17*i)*(i==1?-1.0:1.0)+i*2.1+u.mood[i]*2.5; float2 at=float2(cos(a)*0.27,sin(a)*0.17);
    float w=0.17+0.05*u.mood[i]+0.045*u.pulse+0.03*u.bass; float2 d=p-at;
    c+=tone(u,a/TAU)*exp(-dot(d,d)/(w*w))*(0.13+0.12*u.energy+0.24*u.pulse+0.10*u.voice); }
  return c; }
float3 aurora(float2 p,constant U& u){ float3 c=0;                       // northern lights: veils rising and folding
  for(int i=0;i<3;i++){ float bend=noise(float2(p.x*1.7+i*5.2,u.flow*0.9+i*3.1))-0.5, y=p.y-bend*0.55-(i-1)*0.17-0.10;
    float up=max(-y,0.0)/(0.20+0.10*u.pulse), down=max(y,0.0)/0.12, fold=0.25+0.75*noise(float2(p.x*4.4+bend*4.0+i*9.0,u.flow*1.6));
    c+=tone(u,p.x*0.22+i*0.27)*exp(-up*up-down*down)*fold*fold*(0.13+0.09*u.energy+0.22*u.pulse+0.06*u.voice)*(1-0.8*smoothstep(0.35,1.0,abs(p.x))); }
  return c; }
float3 liquid(float2 p,constant U& u){ float2 q=p*1.35;                  // ink moving in dark water
  q+=0.8*(float2(noise(q*1.2+u.flow*0.9),noise(q*1.2+5.3-u.flow*0.8))-0.5); q+=0.35*(float2(noise(q*2.0-u.flow),noise(q*2.0+9.1+u.flow))-0.5);
  float body=smoothstep(0.20,1.0,noise(q*1.5+17.0+u.flow*0.5)); body*=body;
  return tone(u,noise(q*1.6+3.0)*1.1+0.1*p.x)*body*(0.24+0.18*u.energy+0.40*u.pulse+0.08*u.voice)*(1-smoothstep(0.30,1.0,length(p*float2(0.75,1.0)))); }
float3 blurred(float2 p,constant U& u,texture2d<float> now,texture2d<float> old){   // the cover itself, far out of focus
  float2 uv=p/(1.55-0.05*u.pulse)+0.5+0.10*float2(sin(u.flow*0.7),cos(u.flow*0.5)); float3 a=0,b=0;
  for(int i=0;i<16;i++){ float2 o=0.045*sqrt(i+0.5)*float2(cos(i*2.4),sin(i*2.4)); a+=now.sample(S,uv+o,level(5.0)).rgb; if(u.artMix<1) b+=old.sample(S,uv+o,level(5.0)).rgb; }
  a=(u.artMix<1?mix(b,a,u.artMix):a)/16; return a*a*(0.30+0.18*u.energy+0.34*u.pulse+0.08*u.voice)*(1-0.8*smoothstep(0.30,1.0,length(p*float2(0.7,1.0)))); }
fragment float4 sceneMain(V in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> now [[texture(0)]], texture2d<float> old [[texture(1)]]) {
  float2 p=((in.uv*u.size-u.size*0.5)/u.size.y-ALBUM)/u.spread;
  if(u.style>3.5) return float4(0,0,0,1);
  float3 c; float side=0.40;
  if(u.style<0.5||u.style>2.5) p+=(float2(noise(p*2.1+u.flow),noise(p*2.1+7.7-u.flow))-0.5)*0.22;     // smoke-like, so no glow is ever a clean circle
  if(u.style<0.5){ c=fades(p,u); side=1.05; } else if(u.style<1.5) c=aurora(p,u); else if(u.style<2.5) c=liquid(p,u); else c=blurred(p,u,now,old);
  for(int i=0;i<6;i++){ float4 k=u.kicks[i]; if(k.y>1.9) continue;       // each beat blooms on a new side and drifts outwards
    float2 to=float2(cos(k.x),sin(k.x)*0.72); float2 d=p-to*(0.20+0.13*k.y); float w=0.13+0.13*k.y+0.05*k.w;
    c+=tone(u,k.x/TAU)*exp(-dot(d,d)/(w*w))*life(k.y)*k.z*side; }
  return float4(pure(c,(u.style>2.5?1.15:1.55)*u.sat)*mix(0.25,1.0,u.intensity),1);
}

fragment float4 stageMain(V in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> now [[texture(0)]], texture2d<float> old [[texture(1)]], texture2d<float> world [[texture(2)]]) {
  float3 c=world.sample(C,in.uv).rgb;
  c*=u.light;
  if(u.card>0.001){                                                  // the cover floats, always straight and sharp
    float2 p=(in.uv*u.size-u.size*0.5)/u.size.y-ALBUM;
    float h=0.225*u.coverSize*(1+0.016*u.bounce*u.pulse*u.intensity), r=h*u.corner; float2 q=abs(p)-(h-r);
    float d=length(max(q,0.0))+min(max(q.x,q.y),0.0)-r, px=1/u.size.y;
    c*=1-0.35*u.card*exp(-max(d,0.0)*30);                              // a thin shadow lifts it off the colour
    if(d<px){ float2 uv=p/(2*h)+0.5; float3 a=now.sample(S,uv).rgb; if(u.artMix<1) a=mix(old.sample(S,uv).rgb,a,u.artMix);
      a=a*a*1.02; a*=0.80; c=mix(c,a,(1-smoothstep(-px*0.5,px*0.5,d))*u.card); }
  }
  c=sqrt(1-exp(-c*1.25)); c=max(c-0.012,0.0);                          // true black between the lights
  c*=smoothstep(-0.01,0.05,in.uv.y)*(1-0.35*smoothstep(0.78,1.0,in.uv.y));
  return float4(clamp(c+(hash(in.uv*u.size+fract(u.flow))-0.5)/170.0,0.0,1.0),1);
}

// MARK: edge light
float comet(float y,float tail){ float t=exp(-tail*y), f=smoothstep(0.86,1.0,y); return t+f*f*(1-t); }
float behind(float pos,float s,float way){ return fract(way>0?pos-s:s-pos); }
// Light answering each beat on the side where its colour bloomed behind the album.
float answer(float a,constant U& u){ float v=0; for(int i=0;i<6;i++){ float4 k=u.kicks[i]; float age=k.y-0.10; if(age<0||k.y>1.9) continue;
    float x=abs(fract((a-k.x)/TAU+0.5)-0.5), w=0.055+0.085*age; v+=exp(-x*x/(w*w))*life(age)*k.z*1.9; } return min(v,1.2); }
float moveOf(float k,float s,float a,constant U& u){
  if(k<0.5) return comet(fract(2*(u.edgePos-s)),3.6);                     // two lights running after each other
  if(k<1.5) return comet(fract(u.edgePos-s),2.4);                         // one long ribbon
  if(k<2.5) return answer(a,u)*1.1;                                       // stepping from side to side on the beat
  float2 q=float2(cos(s*TAU),sin(s*TAU))*1.4; return smoothstep(0.38,0.80,noise(q+float2(u.edgePos*3.0,u.flow*2.0)))*(0.35+0.85*u.bass);   // a tide swelling with the bass
}
fragment float4 glowMain(V in [[stage_in]], constant U& u [[buffer(0)]]) {
  float2 p=in.uv*u.size, h=u.size*0.5;
  float r = u.notch.x<0 ? -u.notch.x : p.y<h.y ? 12.0 : 0.0;                                     // MacBook displays round only the top corners
  float2 q=abs(p-h)-(h-r);
  float d=max(-(length(max(q,0.0))+min(max(q.x,q.y),0.0)-r),0.0);
  float e=min(min(p.x,u.size.x-p.x),min(p.y,u.size.y-p.y));
  if(u.wrapNotch>0.5 && u.notch.x>0){
    float2 n=abs(p-float2(h.x,0))-float2(u.notch.x*0.5,u.notch.y);
    d=min(d,max(length(max(n,0.0))+min(max(n.x,n.y),0.0),0.0));
  }
  float reach=u.thickness*(6.0+13.0*u.glow);
  if(d>reach*1.6) return float4(0);
  // Distance travelled around the screen, 0 to 1, continuous through every corner.
  float W=u.size.x,H=u.size.y,L=2*(W+H); float2 in2=max(u.size-2*e,1.0), t=clamp((p-e)/in2,0.0,1.0); float s;
  if(p.y<=e+0.001) s=t.x*W; else if(W-p.x<=e+0.001) s=W+t.y*H; else if(H-p.y<=e+0.001) s=W+H+(1-t.x)*W; else s=2*W+H+(1-t.y)*H;
  s/=L;
  float2 g=(p-h)/u.size.y-ALBUM; float a=atan2(g.y/0.72,g.x);
  float v=moveOf(u.edgeA,s,a,u); if(u.edgeMix>0) v=mix(v,moveOf(u.edgeB,s,a,u),u.edgeMix);
  v=v*(0.72+0.45*u.bass+0.40*u.pulse)+0.50*answer(a,u)+0.05+0.05*u.voice;
  float w=u.thickness*(0.25+(1.25+0.85*u.bass)*v);
  float core=exp(-pow(d/(w*0.6),2.0)), halo=exp(-d/(w*(0.7+1.8*u.glow)))*u.glow*0.85;
  float3 c=sqrt(min(pure(tone(u,a/TAU),1.35*u.sat),1.0)); c=mix(c,float3(1),core*0.22*v*v);
  float alpha=clamp((core+halo)*(0.03+v)*u.intensity*u.edgeBright,0.0,1.0)*(1-smoothstep(reach,reach*1.6,d));
  alpha=clamp(alpha+(hash(p)-0.5)/200.0*step(0.004,alpha),0.0,1.0);     // still grain, hides colour bands
  return float4(c*alpha,alpha);
}
"""
