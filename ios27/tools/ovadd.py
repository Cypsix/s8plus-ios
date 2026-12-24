# ovadd.py OLD.bin NEW.bin FILES.tgz : the overlay with FILES.tgz's directories and files put in (replaced where the
# overlay has the path, added after the rest otherwise). pack.py's layout. Runs on the PC.
import sys,struct,zlib,hashlib,tarfile
old=open(sys.argv[1],'rb').read(); pad=lambda b:b+b'\0'*(-len(b)%4096)
assert old[:8]==b'SBSTORE1'; name,at,n,crc,_=struct.unpack_from('<24sQQI20s',old,64); ov=old[at:at+n]
assert zlib.crc32(ov)==crc and ov[:8]==b'SBOVL001'
cnt,one=struct.unpack_from('<II',ov,8); F=[]; where={}
for i in range(cnt):
    p,m,l,c,o,z=struct.unpack_from('<232sIIII8s',ov,16+256*i); d=ov[o:o+l]; assert zlib.crc32(d)==c; p=p.rstrip(b'\0').decode()
    where[p]=len(F); F.append((p,m,d))
new=rep=0
with tarfile.open(sys.argv[3]) as t:
    for e in sorted(t.getmembers(),key=lambda e:(not e.isdir(),e.name)):
        p='/'+e.name.lstrip('./').rstrip('/')
        if p=='/': continue
        assert len(p)<232 and (e.isdir() or e.isfile()),p
        x=(p,0o40000|(e.mode&0o7777),b'') if e.isdir() else (p,e.mode&0o7777,t.extractfile(e).read())
        if p in where:
            if e.isfile(): print('replaced',p,len(F[where[p]][2]),'->',len(x[2]))
            F[where[p]]=x; rep+=1
        else: where[p]=len(F); F.append(x); new+=1
assert len(F)<=16384
off=len(pad(b'\0'*(16+256*len(F)))); h=[b'SBOVL001'+struct.pack('<II',len(F),one)]; body=[]
for p,m,d in F:
    h.append(struct.pack('<232sIIII8s',p.encode(),m,len(d),zlib.crc32(d),off,b'')); body.append(pad(d)); off+=len(body[-1])
ov=pad(b''.join(h))+b''.join(body)
st=b'SBSTORE1'+struct.pack('<II',1,1); st+=b'\0'*(64-len(st)); st+=struct.pack('<24sQQI20s',b'ios.overlay',4096,len(ov),zlib.crc32(ov),b'')
out=pad(st)+ov; open(sys.argv[2],'wb').write(out); print(new,'added',rep,'replaced',len(F),'files',len(out),len(out)//4096,hashlib.sha256(out).hexdigest())
