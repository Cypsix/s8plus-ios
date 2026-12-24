"""FILE (arm64, signed or not) -> a fat file of itself for arm64 and for arm64e: iOS's arm64e programs may refuse the first."""
import struct,sys,subprocess
f=sys.argv[1]; d=open(f,'rb').read(); assert d[:8]==bytes.fromhex('cffaedfe0c000001')
def uleb(b,p):
    while b[p]&0x80: p+=1
    return p+1
def ops(b):
    """the bind opcodes of B without the DONEs"""
    p=0; r=b''
    while p<len(b):
        o=b[p]&0xf0; q=p+1
        if o==0: p=q; continue
        if o in (0x20,0x60,0x70,0x80,0xa0): q=uleb(b,q)
        elif o==0x40: q=b.index(b'\0',q)+1
        elif o==0xc0: q=uleb(b,uleb(b,q))
        else: assert o in (0x10,0x30,0x50,0x90,0xb0),hex(b[p])
        r+=b[p:q]; p=q
    return r
def nolazy(b):
    """the lazy binds made ordinary ones: iOS 27's dyld refuses lazy ones in an arm64e file ("bad bind opcode 0x00")"""
    b=bytearray(b); n=struct.unpack_from('<I',b,16)[0]; p=32
    for _ in range(n):
        c,z=struct.unpack_from('<II',b,p)
        if c in (0x22,0x80000022):
            bo,bs,wo,ws,lo,ls=struct.unpack_from('<6I',b,p+16)
            if ls:
                assert lo==bo+bs and ws==0
                m=ops(b[bo:bo+bs])+b'\x60\0\x51'+ops(b[lo:lo+ls]); assert len(m)<=bs+ls,(len(m),bs+ls)
                b[bo:lo+ls]=m+b'\x51'*(bs+ls-len(m)); struct.pack_into('<6I',b,p+16,bo,bs+ls,0,0,0,0); print('lazy binds merged',bs,ls,len(m))
        p+=z
    return bytes(b)
def chained(b):
    """the opcodes made chained fixups (DYLD_CHAINED_PTR_ARM64E_USERLAND24): iOS 27's dyld takes only these in an arm64e file"""
    b=bytearray(b); n,size=struct.unpack_from('<II',b,16); p=32; segs=[]; cmds=[]; info=sig=None
    for _ in range(n):
        c,z=struct.unpack_from('<II',b,p); raw=bytes(b[p:p+z])
        if c==0x19: segs.append(struct.unpack_from('<4Q',b,p+24)+(raw[8:24].rstrip(b'\0'),))
        if c in (0x22,0x80000022): info=struct.unpack_from('<10I',b,p+8)
        if c==0x1d: sig=struct.unpack_from('<I',b,p+8)[0]
        cmds.append((c,raw)); p+=z
    def u(q):
        v=k=0
        while 1:
            x=b[q]; q+=1; v|=(x&127)<<k; k+=7
            if x<128: return v,q
    fix={}                                              # vm address -> None (rebase) or (library, name)
    q,e=info[0],info[0]+info[1]; a=0
    while q<e:
        o,i=b[q]&0xf0,b[q]&15; q+=1
        if o==0: break
        elif o==0x10: assert i==1
        elif o==0x20: v,q=u(q); a=segs[i][0]+v
        elif o==0x30: v,q=u(q); a+=v
        elif o==0x40: a+=i*8
        elif o in (0x50,0x60,0x70,0x80):
            cnt,skip=i,0
            if o!=0x50 and o!=0x70: cnt,q=u(q)
            if o==0x70: cnt=1; skip,q=u(q)
            if o==0x80: skip,q=u(q)
            for _ in range(cnt): fix[a]=None; a+=8+skip
        else: assert 0,hex(o)
    for q,e in ((info[2],info[2]+info[3]),(info[6],info[6]+info[7])):
        lib=0; name=b''
        while q<e:
            o,i=b[q]&0xf0,b[q]&15; q+=1
            if o==0: continue
            elif o==0x10: lib=i
            elif o==0x40: z=b.index(b'\0',q); name=bytes(b[q:z]); assert i==0; q=z+1
            elif o==0x50: assert i==1
            elif o==0x60: v,q=u(q); assert v==0
            elif o==0x70: v,q=u(q); a=segs[i][0]+v
            elif o==0x80: v,q=u(q); a=(a+v)&(1<<64)-1
            elif o==0x90: fix[a]=(lib,name); a+=8
            elif o==0xa0: v,q=u(q); fix[a]=(lib,name); a=(a+8+v)&(1<<64)-1
            elif o==0xb0: fix[a]=(lib,name); a+=8+i*8
            elif o==0xc0:
                cnt,q=u(q); v,q=u(q)
                for _ in range(cnt): fix[a]=(lib,name); a+=8+v
            else: assert 0,hex(o)
    for a in [a for a,x in fix.items() if x and x[1]==b'dyld_stub_binder']: del fix[a]
    imps=sorted({x for x in fix.values() if x}); syms=b'\0'; it=b''
    for lib,name in imps: it+=struct.pack('<I',lib|len(syms)<<9); syms+=name+b'\0'
    base=segs[0][0]; assert segs[0][4]==b'__TEXT'; PG=0x4000; st=b''; offs=[]
    for vm,vs,fo,fs,nm in segs:
        w=sorted(a for a in fix if vm<=a<vm+vs)
        if not w: offs.append(0); continue
        pages=(vs+PG-1)//PG; ps=[0xffff]*pages
        for k in range(pages):
            t=[a for a in w if (a-vm)//PG==k]
            if t: ps[k]=(t[0]-vm)%PG
            for x,a in enumerate(t):
                nx=(t[x+1]-a)//8 if x+1<len(t) else 0; assert a%8==0 and nx<2048; f=fo+a-vm
                if fix[a] is None:
                    v=struct.unpack_from('<Q',b,f)[0]-base; assert 0<=v<1<<43; v|=nx<<51
                else: v=imps.index(fix[a])|nx<<51|1<<62
                struct.pack_into('<Q',b,f,v)
        st+=b'\0'*(-len(st)%8); offs.append(len(st)); st+=struct.pack('<IHHQIH',22+2*pages,PG,12,vm-base,0,pages)+struct.pack('<%dH'%pages,*ps)
    hd=4+4*len(segs); hd+=-hd%8
    si=struct.pack('<I',len(segs))+b''.join(struct.pack('<I',o+hd if o or (k and segs[k][4]!=b'__LINKEDIT' and any(segs[k][0]<=a<segs[k][0]+segs[k][1] for a in fix)) else 0) for k,o in enumerate(offs))
    si=si.ljust(hd,b'\0')+st; si+=b'\0'*(-len(si)%4)
    blob=struct.pack('<7I',0,32,32+len(si),32+len(si)+len(it),len(imps),1,0).ljust(32,b'\0')+si+it+syms; blob+=b'\0'*(-len(blob)%8)
    if sig: del b[sig:]
    b+=b'\0'*(-len(b)%16); at=len(b); b+=blob; b+=b'\0'*(-len(b)%16)
    so,sn=next(struct.unpack_from('<II',r,16) for c,r in cmds if c==2); nso=len(b); b+=b[so:so+sn]+b'\0'*(-sn%16)     # (ldid signs from the strings' end on)
    out=b''; k=0
    for c,raw in cmds:
        if c==0x1d: continue
        if c in (0x22,0x80000022):
            out+=struct.pack('<4I',0x80000034,16,at,len(blob))+struct.pack('<4I',0x80000033,16,info[8],info[9]); k+=2; continue
        if c==0x19 and raw[8:18]==b'__LINKEDIT':
            r=bytearray(raw); fo=struct.unpack_from('<Q',r,40)[0]; struct.pack_into('<Q',r,48,len(b)-fo); struct.pack_into('<Q',r,32,(len(b)-fo+PG-1)//PG*PG); raw=bytes(r)
        if c==2: raw=raw[:16]+struct.pack('<I',nso)+raw[20:]
        out+=raw; k+=1
    b[32:32+size]=out.ljust(size,b'\0'); struct.pack_into('<II',b,16,k,len(out)); print('chained:',len(fix),'pointers,',len(imps),'imports')
    return bytes(b)
def sign(b,n):
    t='/tmp/fat%d'%n; open(t,'wb').write(b); subprocess.check_call(['/root/theos/toolchain/linux/iphone/bin/ldid','-Cadhoc','-S',t]); return open(t,'rb').read()
S=[(0,sign(d,0)),(0x80000002,(lambda c: sign(c[:8]+struct.pack('<I',0x80000002)+c[12:],1))(chained(d)))]
o=0x4000; h=struct.pack('>II',0xcafebabe,2); out=b''
for sub,b in S: h+=struct.pack('>IIIII',0x0100000c,sub,o,len(b),14); b+=b'\0'*(-len(b)%0x4000); out+=b; o+=len(b)
open(f,'wb').write(h.ljust(0x4000,b'\0')+out); print('fat',len(out))
