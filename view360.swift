// view360 IW IH OW OH PATHFILE : 360 view on the graphics chip.
// stdin: yuv420p10le equirect frames. stdout: yuv420p10le view. PATHFILE: one line per frame "proj(0 flat,1 stereographic) yaw pitch h_fov v_fov" in degrees.
import Foundation
import Metal
setvbuf(stdout,nil,_IOFBF,1<<20)
let A=CommandLine.arguments,IW=Int(A[1])!,IH=Int(A[2])!,OW=Int(A[3])!,OH=Int(A[4])!
let path=try! String(contentsOfFile:A[5],encoding:.utf8).split(separator:"\n").map{$0.split(separator:" ").map{Float($0)!}}
let src="""
#include <metal_stdlib>
using namespace metal;
struct P{int iw,ih,ow,oh,ioff,ooff,proj;float yaw,pitch,rx,ry;};
static float lz(float x){x=fabs(x);if(x<1e-4)return 1;if(x>=2)return 0;float a=M_PI_F*x;return 2*sin(a)*sin(a*.5)/(a*a);}
kernel void view(device const ushort*in[[buffer(0)]],device ushort*out[[buffer(1)]],constant P&p[[buffer(2)]],uint2 g[[thread_position_in_grid]]){
 float x=((2*g.x+1)/float(p.ow)-1)*p.rx,y=((2*g.y+1)/float(p.oh)-1)*p.ry;float3 v;
 if(p.proj==0)v=normalize(float3(x,y,1));
 else{float r=length(float2(x,y)),t=2*atan(r),s=r>1e-6?sin(t)/r:2;v=float3(x*s,y*s,cos(t));}
 float c=cos(p.pitch),s=sin(p.pitch);v=float3(v.x,v.y*c-v.z*s,v.y*s+v.z*c);
 float phi=atan2(v.x,v.z)+p.yaw,th=asin(clamp(v.y,-1.f,1.f));
 float u=(phi/(2*M_PI_F)+.5)*p.iw-.5,w=(th/M_PI_F+.5)*p.ih-.5;
 float fu=floor(u),fw=floor(w);float du=u-fu,dw=w-fw;float a[4],b[4],sa=0,sb=0;
 for(int i=0;i<4;i++){a[i]=lz(du-(i-1));b[i]=lz(dw-(i-1));sa+=a[i];sb+=b[i];}
 float q=0;for(int j=0;j<4;j++){int yy=clamp(int(fw)+j-1,0,p.ih-1);float r=0;for(int i=0;i<4;i++){int xx=(int(fu)+i-1)%p.iw;if(xx<0)xx+=p.iw;r+=a[i]*in[p.ioff+yy*p.iw+xx];}q+=b[j]*r;}
 out[p.ooff+g.y*p.ow+g.x]=ushort(clamp(q/(sa*sb)+.5,0.f,1023.f));}
"""
struct P{var iw,ih,ow,oh,ioff,ooff,proj:Int32;var yaw,pitch,rx,ry:Float}
let d=MTLCreateSystemDefaultDevice()!,q=d.makeCommandQueue()!
let pso=try! d.makeComputePipelineState(function:try! d.makeLibrary(source:src,options:nil).makeFunction(name:"view")!)
let IN=IW*IH*3,ON=OW*OH*3   // bytes: 1.5 samples x 2
struct Slot{let i,o:MTLBuffer;var c:MTLCommandBuffer?}
var S=(0..<3).map{_ in Slot(i:d.makeBuffer(length:IN,options:.storageModeShared)!,o:d.makeBuffer(length:ON,options:.storageModeShared)!,c:nil)}
func flush(_ k:Int){if let c=S[k].c{c.waitUntilCompleted();if c.status != .completed{fputs("gpu error\n",stderr);exit(3)};if fwrite(S[k].o.contents(),1,ON,stdout) != ON{exit(4)};S[k].c=nil}}
var n=0;let r=Float.pi/180
while n<path.count{let k=n%3;flush(k)
 if fread(S[k].i.contents(),1,IN,stdin) != IN{break}
 let f=path[n],flat=f[0]==0,rx=flat ? tan(f[3]*r/2):tan(f[3]*r/4),ry=flat ? tan(f[4]*r/2):tan(f[4]*r/4)
 let c=q.makeCommandBuffer()!,e=c.makeComputeCommandEncoder()!;e.setComputePipelineState(pso);e.setBuffer(S[k].i,offset:0,index:0);e.setBuffer(S[k].o,offset:0,index:1)
 for z in 0..<3{let h=z==0 ? 1:2,iw=IW/h,ih=IH/h,ow=OW/h,oh=OH/h
  var p=P(iw:Int32(iw),ih:Int32(ih),ow:Int32(ow),oh:Int32(oh),ioff:Int32(z==0 ? 0:IW*IH+(z-1)*IW*IH/4),ooff:Int32(z==0 ? 0:OW*OH+(z-1)*OW*OH/4),proj:Int32(f[0]),yaw:f[1]*r,pitch:f[2]*r,rx:rx,ry:ry)
  e.setBytes(&p,length:MemoryLayout<P>.stride,index:2);e.dispatchThreads(MTLSize(width:ow,height:oh,depth:1),threadsPerThreadgroup:MTLSize(width:32,height:8,depth:1))}
 e.endEncoding();c.commit();S[k].c=c;n+=1}
for j in 0..<3{flush((n+j)%3)}
fflush(stdout);if n<path.count{fputs("only \(n) of \(path.count) frames\n",stderr);exit(5)}
