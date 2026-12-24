import sys,os,struct
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from dscsym import Syms
S=Syms('work/dsc/dyld_shared_cache_arm64e'); T=[int(x,16) for x in sys.argv[1:]]
lo,hi=0x1842d4000,0x184750000; B=S.rd(lo,hi-lo)
for off in range(0,len(B)-4,4):
    w,=struct.unpack_from('<I',B,off)
    if (w&0x7c000000)==0x14000000:
        t=lo+off+(((w&0x3ffffff)^0x2000000)-0x2000000)*4
        if t in T: print(hex(t),'<-',hex(lo+off),S.name(lo+off))
