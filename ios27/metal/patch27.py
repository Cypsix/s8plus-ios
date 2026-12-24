"""our changes to upstream's frontend, made on the copy in src27 (called by build.sh)"""
import sys,shutil
d=sys.argv[1]; p=d+'/NativeBridgeMetalFrontend.mm'; s=open(p).read()
def r(a,b):
    global s
    assert s.count(a)==1,(s.count(a),a[:70]); s=s.replace(a,b)
r('if(!state){[commandBuffer refuse:@"turned texture: no pipeline"];return;}','if(!state)continue;')
shutil.copy(d+'/../../VideoNote.h',d+'/VideoNote.h')
r('#include "YCbCrTrace.h"\n','#include "YCbCrTrace.h"\n#include "VideoNote.h"\n')
r('''  if(sweetYCbCrFormat(t.descriptor.format)) {
   sweetYCbCrBound(''','''  if(stage!=0 && t.surfacePlane==0)sweetVideoNote(t.surface,0);
  if(sweetYCbCrFormat(t.descriptor.format)) {
   sweetYCbCrBound(''')
r('''extern "C" id native_bridge_metal_open(''','''// Metal's private `limits` is a table inside the base class's device, which some of iOS's libraries read without asking a method:
// IconRendering (24B156, 0x1cdaed360) reads the largest texture at +0x84 and +0x88, found 0x0 and left out every layer of an icon
// that is a picture ("Attempting to create too large MTLTexture (max: 0x0)"). The two get the answer the methods give. The base
// class's own method must then read it back, else the table is not the one known here and stays as it was.
static void fillLimits(Class base,id device) {
 Ivar ivar=class_getInstanceVariable(base,"_limits");
 const char *names[2]={"maxTextureWidth2D","maxTextureHeight2D"};
 if(!ivar || class_getInstanceSize(base)<(size_t)ivar_getOffset(ivar)+0x100){NBLOG(@"native-metal: limits: no such table");return;}
 uint32_t *at=(uint32_t *)((char *)(__bridge void *)device+ivar_getOffset(ivar)+0x84),was[2]={at[0],at[1]},now[2]={0,0};
 bool right=true;
 for(int i=0;i<2;i++) {
  auto known=gAnswers.find(sel_registerName(names[i]));
  at[i]=known!=gAnswers.end() && known->second?(uint32_t)known->second:8192;
 }
 for(int i=0;i<2;i++) {
  SEL sel=sel_registerName(names[i]);
  if(!class_getInstanceMethod(base,sel)){right=false;break;}
  now[i]=(uint32_t)((NSUInteger(*)(id,SEL))class_getMethodImplementation(base,sel))(device,sel);
  right=right && now[i]==at[i];
 }
 NBLOG(@"native-metal: limits: the largest texture was %ux%u, now %ux%u%s",was[0],was[1],at[0],at[1],right?"":": read back otherwise, left as it was");
 if(!right){at[0]=was[0];at[1]=was[1];}
}

extern "C" id native_bridge_metal_open(''')
r(''' gDeviceObject=[cls new];
 return gDeviceObject;''',''' gDeviceObject=[cls new];
#if TARGET_OS_IPHONE
 // (s24: off. s23 filled the table for every program: iconservicesagent then drew its icons' layers with the glass displacementMap effect,
 // which neither driver links, and left 274 of them out. With 0x0 IconRendering draws them without it, whole.) SWEET_MTL2_LIMITS=1: on.
 if(const char *e=getenv("SWEET_MTL2_LIMITS");e && *e=='1')fillLimits(base,gDeviceObject);
#endif
 return gDeviceObject;''')
open(p,'w').write(s); print('frontend changed')
