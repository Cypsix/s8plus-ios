#!/usr/bin/env python3
"""Fast symbol lookup in a split dyld cache: reads only the images the addresses are in."""
import struct,glob,bisect
class Syms:
    def __init__(s,base):
        s.maps=[]; s.tab={}; s.symf=None
        for p in sorted(glob.glob(base+'*')):
            if p.endswith(('.map','.a2s','.json')): continue
            f=open(p,'rb'); h=f.read(0x400)
            if h[:4]!=b'dyld': continue
            if p.endswith('.symbols'): s.symf=f; continue
            mo,mc=struct.unpack_from('<II',h,16); f.seek(mo); m=f.read(32*mc)
            for i in range(mc):
                a,sz,off=struct.unpack_from('<QQQ',m,32*i); s.maps.append((a,a+sz,off,f))
            if p==base: s.h=h; s.main=f
        s.maps.sort(key=lambda x:x[0]); s.base=s.maps[0][0]
        io,ic=struct.unpack_from('<II',s.h,0x18)
        if not ic: io,ic=struct.unpack_from('<II',s.h,0x1c0)
        s.main.seek(0); blob=s.main.read(8<<20); s.img=[]
        for i in range(ic):
            a,_,_,po,_=struct.unpack_from('<QQQII',blob,io+32*i)
            if po<len(blob): n=blob[po:po+250]
            else: s.main.seek(po); n=s.main.read(250)
            s.img.append((a,n.split(b'\0')[0].decode()))
        s.img.sort(); s.ia=[x[0] for x in s.img]; s.ent={}
        if s.symf:
            f=s.symf; f.seek(0); h=f.read(0x400); o,_=struct.unpack_from('<QQ',h,0x48); f.seek(o)
            no,nc,so,ss,eo,ec=struct.unpack('<6I',f.read(24)); f.seek(o+eo); e=f.read(16*ec)
            for i in range(ec):
                d,st,c=struct.unpack_from('<QII',e,16*i); s.ent[s.base+d]=(o+no+16*st,c,o+so)
    def rd(s,a,n):
        for lo,hi,off,f in s.maps:
            if lo<=a<hi: f.seek(off+a-lo); return f.read(n)
        return b''
    def table(s,k):
        if k in s.tab: return s.tab[k]
        base=s.img[k][0]; out=[]; h=s.rd(base,32); nc,sz=struct.unpack_from('<II',h,16); lc=s.rd(base+32,sz); p=0; le=st=None
        for _ in range(nc):
            c,l=struct.unpack_from('<II',lc,p)
            if c==0x19 and lc[p+8:p+24].rstrip(b'\0')==b'__LINKEDIT': le=struct.unpack_from('<QQQQ',lc,p+24)
            if c==2: st=struct.unpack_from('<IIII',lc,p+8)
            p+=l
        if st and le:
            d=le[0]-le[2]; nl=s.rd(d+st[0],16*st[1])
            for i in range(len(nl)//16):
                x,t,_,_,v=struct.unpack_from('<IBBHQ',nl,16*i)
                if t&0xe==0xe and v: out.append((v,'a',d+st[2]+x))
        if base in s.ent:
            fo,c,so=s.ent[base]; s.symf.seek(fo); nl=s.symf.read(16*c)
            for i in range(c):
                x,t,_,_,v=struct.unpack_from('<IBBHQ',nl,16*i)
                if t&0xe==0xe and v: out.append((v,'f',so+x))
        out.sort(); s.tab[k]=([x[0] for x in out],out); return s.tab[k]
    def name(s,a):
        k=bisect.bisect_right(s.ia,a)-1
        if k<0: return '?'
        im=s.img[k][1].split('/')[-1]; ad,o=s.table(k); j=bisect.bisect_right(ad,a)-1
        if j<0: return im
        _,w,x=o[j]
        if w=='a': n=s.rd(x,200)
        else: s.symf.seek(x); n=s.symf.read(200)
        return '%s`%s+%d'%(im,n.split(b'\0')[0].decode(errors='replace'),a-ad[j])
