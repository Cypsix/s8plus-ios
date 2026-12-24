"""python3 tools/rootfile.py PATH OUT : a file of root27.img (HFSX, uncompressed or raw data fork) copied out. PATH may be a suffix; without OUT: listed."""
import struct,sys
def load(img='root27.img'):
    f=open(img,'rb'); f.seek(1024); vh=f.read(512); bs=struct.unpack_from('>I',vh,40)[0]
    s,n=struct.unpack_from('>II',vh,288); f.seek(s*bs); cat=f.read(n*bs); ns=struct.unpack_from('>H',cat,32)[0]; D={};F=[]
    for o in range(0,len(cat)-ns+1,ns):
        nd=cat[o:o+ns]
        if nd[8]!=0xff: continue
        for i in range(struct.unpack_from('>H',nd,10)[0]):
            p=struct.unpack_from('>H',nd,ns-2*(i+1))[0]; kl,par,nl=struct.unpack_from('>HIH',nd,p); d=p+2+kl; d+=d&1; t=struct.unpack_from('>H',nd,d)[0]
            if t not in(1,2): continue
            name=nd[p+8:p+8+2*nl].decode('utf-16-be')
            if t==1: D[struct.unpack_from('>I',nd,d+8)[0]]=(name,par)
            else: F.append((name,par,struct.unpack_from('>Q',nd,d+88)[0],struct.unpack_from('>16I',nd,d+104)))
    def path(i):
        r=[]
        while i in D and i>2: r.append(D[i][0]); i=D[i][1]
        return '/'+'/'.join(reversed(r))
    return f,bs,[(path(p)+'/'+n,l,e) for n,p,l,e in F]
def read(f,bs,l,e):
    b=b''
    for i in range(0,16,2):
        if e[i+1]: f.seek(e[i]*bs); b+=f.read(e[i+1]*bs)
    return b[:l]
if __name__=='__main__':
    f,bs,L=load()
    for q,l,e in L:
        if q.endswith(sys.argv[1]):
            print(l,q)
            if len(sys.argv)>2: open(sys.argv[2],'wb').write(read(f,bs,l,e))
