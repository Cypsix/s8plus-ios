"""functions of QuartzCore that test bit 10 of a surface's flags (+0x13c, "rotated") or ask destination_rotated_or_flipped()"""
import sys,os,struct,bisect,re,capstone
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from dscsym import Syms
S=Syms('work/dsc/dyld_shared_cache_arm64e'); md=capstone.Cs(capstone.CS_ARCH_ARM64,0)
k=[j for j,x in enumerate(S.img) if x[1].endswith('/QuartzCore.framework/QuartzCore')][0]; ad,o=S.table(k)
lo,hi=0x1842d4000,0x184750000; B=S.rd(lo,hi-lo); out={}
for off in range(0,len(B)-4,4):
    w,=struct.unpack_from('<I',B,off); a=lo+off
    if (w&0xfc000000)==0x94000000:
        t=a+(((w&0x3ffffff)^0x2000000)-0x2000000)*4
        if t==0x184394a34: out.setdefault(S.name(a),[]).append(('call',hex(a)))
    # ldrh wN,[xM,#0x13c]
    if (w&0xfffffc00)==(0x79400000|((0x13c//2)<<10)):
        r=w&31
        for i in list(md.disasm(B[off+4:off+4+32],a+4)):
            s=i.mnemonic+' '+i.op_str
            if re.match(r'tbn?z w%d, #0xa,'%r,s) or re.match(r'(tst|and) .*w?%d, #0x[46]00'%r,s) or ('w%d'%r in s and '#0xa' in s): out.setdefault(S.name(a),[]).append((s,hex(i.address))); break
for n in sorted(out,key=lambda n:out[n][0][1]): print(n,out[n])
