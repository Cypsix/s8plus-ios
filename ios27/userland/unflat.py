"""weak names looked up in every loaded library (flat) -> looked up in libSystem alone, where they are not: 0 either way.
libvulkan_panfrost.dylib has 7435 of them (Mesa's entry point tables); iOS 27's dyld walks ~900 libraries' names for each."""
import struct,sys
p=sys.argv[1]; d=bytearray(open(p,'rb').read()); n=struct.unpack_from('<I',d,16)[0]; o=32; L=[]; bi=[]
for i in range(n):
    c,s=struct.unpack_from('<II',d,o)
    if c in(0xc,0x80000018,0x8000001f): L.append(bytes(d[o+struct.unpack_from('<I',d,o+8)[0]:o+s]).split(b'\0')[0].decode())
    if c in(0x22,0x80000022): q=struct.unpack_from('<10I',d,o+8); bi=[(q[2],q[3]),(q[6],q[7])]
    if c==2: st=struct.unpack_from('<IIII',d,o+8)
    o+=s
k=L.index('/usr/lib/libSystem.B.dylib')+1; assert k<16
def uleb(b,i):
    r=s=0
    while 1:
        x=b[i]; i+=1; r|=(x&127)<<s; s+=7
        if x<128: return r,i
tot=strong=0; names=set()
for off,size in bi:
    i=off; e=off+size; pos=None
    while i<e:
        a=i; b=d[i]; op=b&0xf0; im=b&15; i+=1
        if op==0x30: pos=a if im==14 else None
        elif op in(0x10,0x20):
            pos=None
            if op==0x20: _,i=uleb(d,i)
        elif op==0x40:
            z=d.index(0,i); nm=d[i:z].decode(); i=z+1
            if pos is not None:
                if im&1: d[pos]=0x10|k; tot+=1; names.add(nm)
                else: strong+=1; print('strong flat:',nm)
        elif op in(0x60,): _,i=uleb(d,i)
        elif op in(0x70,0x80,0xa0): _,i=uleb(d,i)
        elif op==0xc0: _,i=uleb(d,i); _,i=uleb(d,i)
print('opcodes changed',tot,'strong',strong,'libs',L)
# the names in the symbol table too
c=0
for j in range(st[1]):
    x,t,sec,desc,v=struct.unpack_from('<IBBHQ',d,st[0]+16*j)
    if t&0xe==0 and t&1 and desc>>8==0xfe and desc&0x40: struct.pack_into('<H',d,st[0]+16*j+6,(desc&0xff)|k<<8); c+=1
print('symbols',c); open(p,'wb').write(d)
