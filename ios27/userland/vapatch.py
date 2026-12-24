"""vapatch.py IN OUT: VirtualAudio.plugin's Defaults_GetOverriddenBuiltInMicSubPorts() answers the one microphone the phone has
('imi1', the bottom one), whatever the preference says: N104's default sub-port is all three of an iPhone 11's microphones, more than the
two a codec may have ("could not get input device"), and no route with a microphone is ever made."""
import sys,struct
from struct import pack
d=bytearray(open(sys.argv[1],'rb').read()); A=0xd2b44; V=0x1dc98c      # __TEXT is at 0: address = offset
assert struct.unpack_from('<I',d,A)[0]==0xd503237f and struct.unpack_from('<I',d,V)[0]==0xd503237f
B=A+7*4
c=[0xa9007c1f,                 # stp xzr,xzr,[x0]
   0xf900081f,                 # str xzr,[x0,#0x10]
   0x10000001|((B-(A+8))>>2)<<5,   # adr x1,B
   0x91001022,                 # add x2,x1,#4
   0xd2800023,                 # mov x3,#1
   0x14000000|(((V-(A+20))>>2)&0x3ffffff), # b vector::init(first,last,n)
   0xd503201f]
for i,w in enumerate(c): d[A+4*i:A+4*i+4]=pack('<I',w)
d[B:B+4]=pack('<I',0x696d6931)
open(sys.argv[2],'wb').write(d)
