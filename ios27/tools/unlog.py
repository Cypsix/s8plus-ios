import struct,sys
d=open('herolog.bin','rb').read(); print('panic',d.find(b'HEROPANC'))
v,size,total,seq=struct.unpack('<IIQQ',d[4190216:4190240]); r=d[4194304:4194304+size]
r=(r[total%size:]+r[:total%size]) if total>size else r[:total]
open(sys.argv[1],'wb').write(r); print(len(r),total)
