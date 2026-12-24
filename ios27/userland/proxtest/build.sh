set -e
R=/home/claude/src/s8-ios-main; H=$R/xnu-deps/host/bin; export XNU_CLANG_SUFFIX=-20 XNU_CLANG_TAVI_FLAG=0 PATH=$H:/usr/lib/llvm-20/bin:$PATH
cd "$(dirname "$0")"; O=out/ProximityTest.app; mkdir -p $O
xnu-clang -arch arm64 -isysroot /root/theos/sdks/iPhoneOS16.5.sdk -miphoneos-version-min=16.0 -O2 -Wall -Wextra -fobjc-arc -framework Foundation -framework UIKit -framework CoreGraphics main.m -o $O/ProximityTest
python3 - <<'P'
import plistlib
from PIL import Image,ImageDraw
plistlib.dump({'CFBundleDevelopmentRegion':'en','CFBundleDisplayName':'Proximity','CFBundleExecutable':'ProximityTest','CFBundleIdentifier':'io.github.cypsix.proximitytest','CFBundleInfoDictionaryVersion':'6.0','CFBundleName':'ProximityTest','CFBundlePackageType':'APPL','CFBundleShortVersionString':'1.0','CFBundleVersion':'1','CFBundleSupportedPlatforms':['iPhoneOS'],'DTPlatformName':'iphoneos','DTSDKName':'iphoneos16.5','LSRequiresIPhoneOS':True,'MinimumOSVersion':'16.0','UIDeviceFamily':[1],'UILaunchScreen':{},'UIRequiredDeviceCapabilities':['arm64'],'UISupportedInterfaceOrientations':['UIInterfaceOrientationPortrait'],'CFBundleIcons':{'CFBundlePrimaryIcon':{'CFBundleIconFiles':['AppIcon60x60']}}},open('out/ProximityTest.app/Info.plist','wb'),fmt=plistlib.FMT_BINARY)
S=720; im=Image.new('RGB',(S,S),(22,78,56)); d=ImageDraw.Draw(im)
for r,c in ((300,(38,112,82)),(215,(74,160,120)),(130,(150,214,180))): d.ellipse((S/2-r,S/2-r,S/2+r,S/2+r),outline=c,width=34)
d.ellipse((S/2-52,S/2-52,S/2+52,S/2+52),fill=(255,255,255))
for n,k in(('AppIcon60x60@2x.png',120),('AppIcon60x60@3x.png',180)): im.resize((k,k),Image.LANCZOS).save('out/ProximityTest.app/'+n)
P
/root/theos/toolchain/linux/iphone/bin/ldid -Cadhoc -S -Iio.github.cypsix.proximitytest $O/ProximityTest
ls -la $O; python3 ../check.py $O/ProximityTest
