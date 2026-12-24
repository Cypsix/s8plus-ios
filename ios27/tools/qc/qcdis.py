"""python3 tools/qc/qcdis.py IMAGE_END list REGEX | dis REGEX [MAX] : functions of a cache image listed / disassembled, calls and strings named (run in ios27)"""
import sys,os,struct,re,bisect
import capstone
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from dscsym import Syms
S=Syms('work/dsc/dyld_shared_cache_arm64e'); md=capstone.Cs(capstone.CS_ARCH_ARM64,0); md.skipdata=True
def cstr(a):
    try: s=S.rd(a,200).split(b'\0')[0]
    except Exception: return ''
    return s.decode() if len(s)>1 and all(32<=c<127 for c in s) else ''
memo={}
def res(a,d=0):
    if a in memo: return memo[a]
    regs={}; r=None
    for i in md.disasm(S.rd(a,24),a):
        o=i.op_str.split(', ')
        if i.mnemonic=='adrp': regs[o[0]]=int(o[1][1:],16)
        elif i.mnemonic=='add' and len(o)>2 and o[1] in regs and o[2][0]=='#': regs[o[0]]=regs[o[1]]+int(o[2][1:],16)
        elif i.mnemonic in('b','br','braa','ret'):
            if 'x1' in regs: r='SEL '+cstr(regs['x1'])
            elif i.mnemonic!='b' and isinstance(regs.get(o[0]),int) and d<3: r=res(regs[o[0]],d+1)
            break
    memo[a]=r or S.name(a); return memo[a]
k=[j for j,x in enumerate(S.img) if x[1].endswith(sys.argv[1])][0]; ad,o=S.table(k)
def nm(x,w):
    if w=='a': return S.rd(x,400).split(b'\0')[0].decode(errors='replace')
    S.symf.seek(x); return S.symf.read(400).split(b'\0')[0].decode(errors='replace')
rx=re.compile(sys.argv[3]); mx=int(sys.argv[4]) if len(sys.argv)>4 else 6000
for j,(v,w,x) in enumerate(o):
    n=nm(x,w)
    if not rx.search(n): continue
    z=(ad[j+1]-v) if j+1<len(ad) else 256
    print('==',hex(v),z,n[:220])
    if sys.argv[2]=='list': continue
    regs={}
    for i in md.disasm(S.rd(v,min(z,mx)),v):
        op=i.op_str.split(', '); t=''
        if i.mnemonic=='adrp': regs[op[0]]=int(op[1][1:],16)
        elif i.mnemonic=='add' and len(op)>2 and op[1] in regs and op[2][0]=='#': regs[op[0]]=regs[op[1]]+int(op[2][1:],16); t=cstr(regs[op[0]])
        elif i.mnemonic in('bl','b') and op[0].startswith('#'):
            q=int(op[0][1:],16)
            if not v<=q<v+z: t=res(q)
        print(' %x %s %s%s'%(i.address,i.mnemonic,i.op_str,('   ; '+t[:200]) if t else ''))
