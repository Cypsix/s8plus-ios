// SPDX-License-Identifier: MIT
// How evenly a video's pictures reach the screen (24 December 2026), part of NativeBridgeMetalFrontend.mm. The hardware decoder's
// library (gl27/video/mfc27.c, note_picture) leaves behind each picture, in the rest of its surface's last page, which one it is and
// when it is to be shown. Here, each time an encoder binds the luma of such a surface: a line every 10 s while pictures come, with how
// many screen refreshes each one stayed, how many were never drawn, how many came after a later one (a surface given out again while it
// still waited shows as that), and how far the times between pictures are from what the film asks for. Reading only.
struct SweetVideoNote {uint32_t magic,session;uint64_t n;int64_t pts;};
static void sweetVideoNote(IOSurfaceRef surface,NSUInteger plane) {
 if(plane!=0 || IOSurfaceGetPlaneCount(surface)!=2)return;
 const uint8_t *base=(const uint8_t *)IOSurfaceGetBaseAddress(surface),*last=(const uint8_t *)IOSurfaceGetBaseAddressOfPlane(surface,1);
 if(!base || !last || last<base || ((uintptr_t)base&0x3fff))return;
 const size_t used=(size_t)(last-base)+IOSurfaceGetBytesPerRowOfPlane(surface,1)*IOSurfaceGetHeightOfPlane(surface,1),end=(used+0x3fff)&~(size_t)0x3fff;
 if(end-used<64 || end>((IOSurfaceGetAllocSize(surface)+vm_page_size-1)&~(size_t)(vm_page_size-1)))return;
 SweetVideoNote v;memcpy(&v,base+end-64,sizeof v);
 if(v.magic!=0x31564b48u)return;
 static std::mutex lock;static uint32_t session;static uint64_t at,since,newest;static int64_t pts;static uint64_t held;
 static unsigned shown,never,back,stay[6],off[5];static uint64_t offMost;
 std::lock_guard<std::mutex> hold(lock);
 const uint64_t now=nowUs();
 if(v.session==session && v.n==held)return;       // the same picture once more
 if(v.session!=session || now-at>500000){session=v.session;newest=held=v.n;pts=v.pts;at=now;if(!since)since=now;shown++;return;}
 const uint64_t gap=now-at;unsigned r=(unsigned)((gap+8333)/16667);stay[r>5?5:r]++;shown++;
 if(v.n<newest)back++;
 else {if(v.n>newest+1)never+=(unsigned)(v.n-newest-1);newest=v.n;}
 if(v.pts>=0 && pts>=0 && v.pts>pts && v.pts-pts<500000) {
  const uint64_t want=(uint64_t)(v.pts-pts),d=gap>want?gap-want:want-gap;
  off[d<9000?0:d<18000?1:d<35000?2:d<70000?3:4]++;offMost=d>offMost?d:offMost;
 }
 held=v.n;pts=v.pts;at=now;
 if(now-since<10000000)return;
 char line[400];
 snprintf(line,sizeof line,"native-metal: video: %.1f s: %u pictures drawn, %u never, %u after a later one; each stayed 0/1/2/3/4/5+ refreshes: "
  "%u %u %u %u %u %u; off the film's own time by <9/<18/<35/<70/more ms: %u %u %u %u %u (most %.1f ms)",(now-since)/1e6,shown,never,back,
  stay[0],stay[1],stay[2],stay[3],stay[4],stay[5],off[0],off[1],off[2],off[3],off[4],offMost/1e3);
 sm2_logs(line);
 shown=never=back=0;memset(stay,0,sizeof stay);memset(off,0,sizeof off);offMost=0;since=now;
}
