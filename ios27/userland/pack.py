import struct,zlib
B='/home/claude/src/gl27/'; X='/home/claude/src/metal27/fenew/stage/StarbiteMetal.bundle/'; E='/System/Library/Extensions/StarbiteMetal.bundle'; L='/private/var/local'
D=0o40000; A='/System/Library/Audio/Plug-Ins/HAL/HakiosAudio.driver'
F=[('/usr/lib/libOSMesa.8.dylib',B+'out/libOSMesa.8.dylib',0o755),('/usr/lib/libsbgl.dylib',B+'out/libsbgl.dylib',0o755),
   ('/usr/lib/sbca.dylib',B+'out/libsbca.dylib',0o755),('/usr/lib/m.dylib',B+'out/m.dylib',0o755),('/usr/lib/a.dylib',B+'out/a.dylib',0o755),('/usr/lib/s.dylib',B+'out/s.dylib',0o755),('/usr/lib/n.dylib',B+'out/n.dylib',0o755),('/System/Library/xpc/launchd.plist','/mnt/user-data/uploads/E:--S8plus/ios27/work/launchd-now.plist',0o644),('/private/var/db/com.apple.xpc.launchd/disabled.plist',B+'extra/disabled.plist',0o644),('/usr/lib/sbwallpaper.png',B+'wall.png',0o644),('/usr/lib/sbwallpaper-dark.png',B+'wall-dark.png',0o644),
   (E,None,D|0o755),(E+'/StarbiteMetal',X+'StarbiteMetal',0o755),(E+'/libvulkan_panfrost.dylib',X+'libvulkan_panfrost.dylib',0o755),(E+'/libmali_metal.dylib',X+'libmali_metal.dylib',0o755),(E+'/Info.plist',X+'Info.plist',0o644),
   (A,None,D|0o755),(A+'/HakiosAudio',B+'out/HakiosAudio.driver/HakiosAudio',0o755),(A+'/Info.plist',B+'out/HakiosAudio.driver/Info.plist',0o644),
   ('/System/Library/Audio/Plug-Ins/HAL/BTAudioHALPlugin.driver/Info.plist',B+'extra/btaudio-off.plist',0o644),   # off until Bluetooth runs (it asks for it in a loop)
   (L,None,D|0o755),(L+'/m2v-cache',None,D|0o777),(L+'/mtl2-env',B+'extra/mtl2-env',0o644),(L+'/mtl2-clients',B+'extra/mtl2-clients',0o644),(L+'/mtl2.log',B+'extra/mtl2.log',0o666)]
import os,glob
W='/private/var/hakios'   # the phone's own radio files (starlte_wifi.c); never in a public tree
F+=[(W,None,D|0o755),(W+'/wifi',None,D|0o755)]+[(W+'/wifi/'+n,B+'wifi27/'+n,0o644) for n in sorted(os.listdir(B+'wifi27'))]
F+=[(L+'/'+n,B+'extra/'+n,0o644) for n in ('mtl2-native','mtl2-bridge','mtl2-native-stay','mtl2-native-recover','mtl2-native-proven')]
F+=[(L+'/mtl2-native-refused',None,D|0o777),(L+'/m2v-cache/u501',None,D|0o777),(L+'/m2v-cache/u501/mali-metal',None,D|0o777)]
on_phone=set(os.path.basename(f) for f in glob.glob('/tmp/ml/c5/mali-metal/*.bin')); made={}
for d in ('/tmp/ml/c3a','/tmp/ml/c3b',open('/tmp/ml/glass.dir').read().strip(),'/tmp/ml/newkeys.cZt3'):
    for f in glob.glob(d+'/mali-metal/*.bin'):
        if os.path.basename(f) not in on_phone: made.setdefault(os.path.basename(f),f)
for f in glob.glob('/tmp/ml/c1/mali-metal/*.bin'): made[os.path.basename(f)]=f
print('shaders',len(made))
F+=[(L+'/m2v-cache/u501/mali-metal/'+n,made[n],0o644) for n in sorted(made)]   # shaders made ahead (from the phone's own QuartzCore and RenderBox)
pad=lambda b:b+b'\0'*(-len(b)%4096)
off=len(pad(b'\0'*(16+256*len(F)))); hdr=b'SBOVL001'+struct.pack('<II',len(F),1); body=b''
for p,f,m in F:
    d=open(f,'rb').read() if f else b''
    hdr+=struct.pack('<232sIIII8s',p.encode(),m,len(d),zlib.crc32(d),off,b''); body+=pad(d); off+=len(pad(d))
ov=pad(hdr)+body
st=b'SBSTORE1'+struct.pack('<II',1,1); st+=b'\0'*(64-len(st)); st+=struct.pack('<24sQQI20s',b'ios.overlay',4096,len(ov),zlib.crc32(ov),b'')
out=pad(st)+ov
for i in range(0,len(out),24<<20): open('/mnt/user-data/outputs/ios27/gpufiles-s1.%d'%(i//(24<<20)),'wb').write(out[i:i+(24<<20)])
import hashlib; print(len(out),len(out)//4096,hashlib.sha256(out).hexdigest())
