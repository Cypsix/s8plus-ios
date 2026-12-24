# TurnShaders.metal (scion-kernel tools/ios27/metal2) as AIR by hand: no Metal compiler outside macOS. -> turn.metallib, TurnShaders.inc
import subprocess,sys
sys.path.insert(0,'/home/claude/src/up/g71/tools/metal'); import mkmetallib
HEAD='''source_filename = "%s"
target datalayout = "e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v24:32:32-v32:32:32-v48:64:64-v64:64:64-v96:128:128-v128:128:128-v192:256:256-v256:256:256-v512:512:512-v1024:1024:1024-n8:16:32"
target triple = "air64-apple-ios16.5.0"
'''
TAIL='''
!air.version = !{!0}
!air.language_version = !{!1}
!0 = !{i32 2, i32 5, i32 0}
!1 = !{!"Metal", i32 3, i32 0, i32 0}
'''
V=HEAD%'sweet_turn_vert'+'''
define <{ <4 x float>, <2 x float> }> @sweet_turn_vert(i32 %vid) local_unnamed_addr {
  %s = shl i32 %vid, 1
  %a = and i32 %s, 2
  %b = and i32 %vid, 2
  %x = uitofp i32 %a to float
  %y = uitofp i32 %b to float
  %x2 = fmul float %x, 2.0
  %y2 = fmul float %y, 2.0
  %px = fadd float %x2, -1.0
  %py = fsub float 1.0, %y2
  %p0 = insertelement <4 x float> <float 0.0, float 0.0, float 0.0, float 1.0>, float %px, i32 0
  %p1 = insertelement <4 x float> %p0, float %py, i32 1
  %u0 = insertelement <2 x float> undef, float %x, i32 0
  %u1 = insertelement <2 x float> %u0, float %y, i32 1
  %r0 = insertvalue <{ <4 x float>, <2 x float> }> undef, <4 x float> %p1, 0
  %r1 = insertvalue <{ <4 x float>, <2 x float> }> %r0, <2 x float> %u1, 1
  ret <{ <4 x float>, <2 x float> }> %r1
}
!air.vertex = !{!2}
!2 = !{ptr @sweet_turn_vert, !3, !6}
!3 = !{!4, !5}
!4 = !{!"air.position", !"air.arg_type_name", !"float4", !"air.arg_name", !"position"}
!5 = !{!"air.vertex_output", !"generated(2atDv2_f)", !"air.arg_type_name", !"float2", !"air.arg_name", !"at"}
!6 = !{!7}
!7 = !{i32 0, !"air.vertex_id", !"air.arg_type_name", !"uint", !"air.arg_name", !"vid"}
'''+TAIL
def F(n):
    # where the surface's point (x, y) reads: 1 (y, 1-x), 2 (1-x, 1-y), 3 (1-y, x). 1 and 3 the other way round than scion's: theirs is
    # half a turn off, hidden by the two landscape codes swapped in orientation.c; touches, which follow the panel, were not (24 Dec 2026, photos)
    x,y={1:('%y','%ix'),2:('%ix','%iy'),3:('%iy','%x')}[n]; name='sweet_turn_frag_%d'%n
    return HEAD%name+'''
declare { <4 x float>, i8 } @air.sample_texture_2d.v4f32(ptr addrspace(1), ptr addrspace(2), <2 x float>, i1, <2 x i32>, i1, float, float, i32)
define <4 x float> @NAME(<2 x float> %at, ptr addrspace(1) %t, ptr addrspace(2) %s) local_unnamed_addr {
  %x = extractelement <2 x float> %at, i32 0
  %y = extractelement <2 x float> %at, i32 1
  %ix = fsub float 1.0, %x
  %iy = fsub float 1.0, %y
  %u0 = insertelement <2 x float> undef, float U, i32 0
  %u1 = insertelement <2 x float> %u0, float V, i32 1
  %r = tail call { <4 x float>, i8 } @air.sample_texture_2d.v4f32(ptr addrspace(1) %t, ptr addrspace(2) %s, <2 x float> %u1, i1 true, <2 x i32> zeroinitializer, i1 false, float 0.0, float 0.0, i32 0)
  %v = extractvalue { <4 x float>, i8 } %r, 0
  ret <4 x float> %v
}
!air.fragment = !{!2}
!2 = !{ptr @NAME, !3, !5}
!3 = !{!4}
!4 = !{!"air.render_target", i32 0, i32 0, !"air.arg_type_name", !"float4"}
!5 = !{!6, !7, !8}
!6 = !{i32 0, !"air.fragment_input", !"generated(2atDv2_f)", !"air.center", !"air.perspective", !"air.arg_type_name", !"float2", !"air.arg_name", !"at"}
!7 = !{i32 1, !"air.texture", !"air.location_index", i32 0, i32 1, !"air.sample", !"air.arg_type_name", !"texture2d<float, sample>", !"air.arg_name", !"picture"}
!8 = !{i32 2, !"air.sampler", !"air.location_index", i32 0, i32 1, !"air.arg_type_name", !"sampler", !"air.arg_name", !"nearest"}
'''.replace('NAME',name).replace('float U,','float %s,'%x).replace('float V,','float %s,'%y)+TAIL
fs=[]
for name,kind,src in [('sweet_turn_vert','vertex',V)]+[('sweet_turn_frag_%d'%n,'fragment',F(n)) for n in(1,2,3)]:
    open(name+'.ll','w').write(src); subprocess.check_call(['llvm-as-20',name+'.ll','-o',name+'.bc'])
    fs.append((name,kind,open(name+'.bc','rb').read()))
d=mkmetallib.build(fs); open('turn.metallib','wb').write(d)
open('TurnShaders.inc','w').write('// turn.metallib (metal27/turn/mk.py)\nstatic const unsigned char sweet_turn_metallib[] = {\n'+'\n'.join(' '.join('0x%02x,'%b for b in d[i:i+20]) for i in range(0,len(d),20))+'\n};\n')
print(len(d))
