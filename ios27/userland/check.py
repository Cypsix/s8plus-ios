"""every Mach-O that goes to the phone: do its sections lie where they say, is what runs first there, is it whole? (23 Dec 2026)"""
import struct,sys,subprocess
def check(p):
    d=open(p,'rb').read(); bad=[]
    if d[:4] in (b'\xca\xfe\xba\xbe',):
        n=struct.unpack_from('>I',d,4)[0]; r=[]
        for i in range(n):
            c,s,o,z,a=struct.unpack_from('>5I',d,8+20*i); r+=one(d[o:o+z])
        return r
    if d[:4]!=b'\xcf\xfa\xed\xfe': return None
    return one(d)
def one(d):
    bad=[]; n=struct.unpack_from('<I',d,16)[0]; o=32; S=[]; segs=[]; text=None; inits=0; sig=False; chained=False
    for i in range(n):
        c,s=struct.unpack_from('<II',d,o)
        if c==0x19:
            va,vs,fo,fs=struct.unpack_from('<QQQQ',d,o+24); segs.append((d[o+8:o+24].strip(b'\0').decode(),va,vs,fo,fs))
            if fo+fs>len(d): bad.append('segment past the end')
            for k in range(struct.unpack_from('<I',d,o+64)[0]):
                q=o+72+80*k; nm=d[q:q+16].strip(b'\0').decode(); a,z=struct.unpack_from('<QQ',d,q+32); off=struct.unpack_from('<I',d,q+48)[0]; fl=struct.unpack_from('<I',d,q+64)[0]&0xff
                if fl in(1,12,18) or off==0 or z==0: continue
                if off-fo!=a-va: bad.append('%s: at file %#x, should be %#x'%(nm,off,fo+a-va))
                S.append((off,z,nm))
                if nm=='__text': text=(off,z,a)
                if fl==9: inits=(off,z)
        if c==0x1d:
            so,sz=struct.unpack_from('<II',d,o+8); sig=so+sz<=len(d) and d[so:so+4]==b'\xfa\xde\x0c\xc0'
        if c==0x80000034: chained=True
        o+=s
    S.sort()
    for x,y in zip(S,S[1:]):
        if x[0]+x[1]>y[0]: bad.append('%s overlaps %s'%(x[2],y[2]))
    if not sig: bad.append('no signature')
    if text and d[text[0]:text[0]+4]==b'\0'*4: bad.append('its code begins with nothing')
    k=0
    if inits:
        for i in range(inits[1]//8):
            v=struct.unpack_from('<Q',d,inits[0]+8*i)[0]&(0xfffffffff if chained else ~0)
            sg=[x for x in segs if x[1]<=v<x[1]+x[2]]
            if not sg: bad.append('initializer %#x is nowhere'%v); continue
            f=sg[0][3]+v-sg[0][1]; k+=1
            if d[f:f+4]==b'\0'*4: bad.append('initializer %#x is empty'%v)
    return bad or ['ok, %d initializers'%k]
if __name__=='__main__':
    rc=0
    for p in sys.argv[1:]:
        r=check(p)
        if r is None: continue
        if not r[0].startswith('ok'): rc=1
        print(p.split('/')[-1],r)
    sys.exit(rc)
