"""disat.py IMAGE_END ADDR [BEFORE] [AFTER]: disassembly around an address of the cache, selectors and calls named"""
import sys; a=int(sys.argv[2],16); b=int(sys.argv[3]) if len(sys.argv)>3 else 200; c=int(sys.argv[4]) if len(sys.argv)>4 else 200
sys.argv=['x',sys.argv[1],'list','^$NOPE']
import os; exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'qcdis.py')).read().split("k=[j for j")[0].replace('__file__','"tools/qc/qcdis.py"'))
regs={}
for i in md.disasm(S.rd(a-4*b,4*(b+c)),a-4*b):
    op=i.op_str.split(', '); t=''
    if i.mnemonic=='adrp': regs[op[0]]=int(op[1][1:],16)
    elif i.mnemonic=='add' and len(op)>2 and op[1] in regs and op[2][0]=='#': regs[op[0]]=regs[op[1]]+int(op[2][1:],16); t=cstr(regs[op[0]])
    elif i.mnemonic in('bl','b') and op[0].startswith('#'): t=str(res(int(op[0][1:],16)))
    print('%x %s %s%s'%(i.address,i.mnemonic,i.op_str,'   ; '+t if t else ''))
