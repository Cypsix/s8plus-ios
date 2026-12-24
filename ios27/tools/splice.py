import sys,struct,hashlib
# usage: splice.py base.img out.img name=file ... [--cmdline STR] [--kver STR]
base=sys.argv[1]; out=sys.argv[2]; rest=sys.argv[3:]
d=bytearray(open(base,'rb').read())
assert d[:8]==b'ANDROID!'
ks,ka,rs,ra,ss,sa,tags,ps,hv,osv=struct.unpack('<10I',d[8:48])
def pad(n): return (n+ps-1)//ps*ps
kern=bytes(d[ps:ps+ks])
rd_off=ps+pad(ks); rd=bytes(d[rd_off:rd_off+rs])
sec_off=rd_off+pad(rs); sec=bytes(d[sec_off:sec_off+ss])
end=sec_off+pad(ss); tail=bytes(d[end:])           # anything after (dt / v1-2 fields / footer)
# split kernel blob: prefix + XNUP container + suffix
i=kern.find(b'XNUP'); n=struct.unpack('<I',kern[i+4:i+8])[0]
prefix,cont,suffix=kern[:i],kern[i:i+8+n],kern[i+8+n:]
# rebuild container from args (default: reuse every entry of the old one)
ents=[];p=8
while True:
    nm,ln,_=struct.unpack('<16sII',cont[p:p+24]); nm=nm.rstrip(b'\0').decode()
    if not nm: break
    ents.append([nm,cont[p+24:p+24+ln]]); p+=24+ln+(-ln%16)
trail=cont[p:]
for a in rest:
    k,v=a.split('=',1)
    data=v.encode()+b'\0' if k in('cmdline','kernel.ver') else open(v,'rb').read()
    for e in ents:
        if e[0]==k: e[1]=data; break
    else: raise SystemExit('no entry '+k)
body=b''.join(struct.pack('<16sII',nm.encode(),len(x),0)+x+b'\0'*(-len(x)%16) for nm,x in ents)+trail
newcont=struct.pack('<II',0x50554E58,len(body))+body
nk=prefix+newcont+suffix
hdr=bytearray(d[:ps]); struct.pack_into('<I',hdr,8,len(nk))
# id = sha1(kernel,len,ramdisk,len,second,len[,dt]) as mkbootimg; verify the scheme on the base first
dt=tail[:struct.unpack('<I',d[40:44])[0]]
def ident(k,r,s,t):
    h=hashlib.sha1()
    for x in (k,r,s,t): h.update(x); h.update(struct.pack('<I',len(x)))
    return h.digest()
old_id=bytes(d[576:576+20]); ok=old_id==ident(kern,rd,sec,dt); print('id scheme matches base:', ok)
assert ok, 'unknown id scheme: refusing to write'
hdr[576:576+32]=ident(nk,rd,sec,dt)+b'\0'*12
img=bytes(hdr)+nk+b'\0'*(pad(len(nk))-len(nk))+rd+b'\0'*(pad(rs)-rs)+sec+b'\0'*(pad(ss)-ss)+tail
open(out,'wb').write(img); print(out,len(img),hashlib.sha256(img).hexdigest()[:12],'tail',len(tail))
