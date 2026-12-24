/*
 * motion1.m, part of m.dylib (S8+, apps): CoreMotion makes the phone's motion (attitude, rotation, gravity, heading) itself.
 *
 * To iOS this phone is an iPhone 11, where Apple's motion chip does that work: CLDeviceMotion::enableSensorFusionWithMode looks at
 * CLPlatformInfo::motionCaps() (deviceMotionService bit 5, 6: the compass's, deviceMotion6Service 4, AlwaysOn 7, deviceMotion3Service 9)
 * and opens the chip's service, which is not there: the Compass stood still, and a game steered by turning the phone got nothing.
 * With those bits clear it takes the way of phones without the chip: the accelerometer, the gyroscope and the magnetometer put together
 * in the app (CLSensorFusionServiceAP, CLCompass6). The bits are one number that CoreMotion works out once: here it is put in place before
 * the app asks. Only the number is written, no code; and only when the reader's code is the one of 24B156.
 */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <sys/sysctl.h>
#include <string.h>

extern const void *_dyld_get_shared_cache_range(size_t *length);
extern int _NSGetExecutablePath(char *buf, uint32_t *size);

#define CACHE_BASE      0x180000000ull
#define CAPS_READER     0x1a87535bcull          /* CLPlatformInfo::motionCaps() in CoreMotion */
#define CAPS_ONCE       0x1ee1597b8ull          /* its dispatch_once_t: ~0 when done */
#define CAPS            0x1ee1597c0ull
#define CAPS_MORE       0x1ee159711ull          /* a byte that goes with it: 0 on an iPhone 11 */
#define CAPS_IPHONE11   0x49600a1bf4618b76ull
#define CAPS_CHIP       0x2f0ull                /* bits 4, 5, 6, 7, 9 */

static void m_say(NSString *text)
{
	const char *s = text.UTF8String;

	(void)sysctlbyname("kern.sweet_say", NULL, NULL, (void *)s, strlen(s));
}

typedef struct { double x, y, z; int accuracy; } m_field;
static id (*was_motion)(id, SEL);

/* the Compass asks for this at every picture: what it gets is told once in 2 s, 40 times at most */
static id my_motion(id self, SEL cmd)
{
	static unsigned asked, told;
	id motion = was_motion(self, cmd);

	if (asked++ % 120 == 0 && told < 40) {
		told++;
		if (!motion) {
			m_say(@"MOTION: Compass: nothing yet\n");
		} else {
			m_field f = ((m_field (*)(id, SEL))objc_msgSend)(motion, sel_registerName("magneticField"));
			id a = ((id (*)(id, SEL))objc_msgSend)(motion, sel_registerName("attitude"));
			double yaw = ((double (*)(id, SEL))objc_msgSend)(a, sel_registerName("yaw"));
			double heading = ((double (*)(id, SEL))objc_msgSend)(motion, sel_registerName("heading"));

			m_say([NSString stringWithFormat:@"MOTION: Compass: heading %.0f, yaw %.0f, field %.0f %.0f %.0f uT, calibration %d\n", heading,
			    yaw * 57.29578, f.x, f.y, f.z, f.accuracy]);
		}
	}
	return motion;
}

__attribute__((constructor)) static void m_motion(void)
{
	static const uint32_t reader[8] = { 0xd022d028, 0xf943dd08, 0xb100051f, 0x540000c1, 0xd022d028, 0x911c4508, 0xf84af100, 0x39400101 };
	static const char *const not_these[] = { "InputUI", "PosterBoard", "MediaRemoteUI", "Preferences", "SpringBoard" };
	const char *name = getprogname(), *cache;
	char path[1024] = "";
	uint32_t size = sizeof(path);
	size_t length = 0;
	int64_t slide;

	if (_NSGetExecutablePath(path, &size) != 0 || (!strstr(path, "/Applications/") && !strstr(path, "/Bundle/Application/")))
		return;
	for (size_t i = 0; i < sizeof(not_these) / sizeof(not_these[0]); i++)
		if (strcmp(name, not_these[i]) == 0)
			return;
	cache = _dyld_get_shared_cache_range(&length);
	if (!cache || length < CAPS_MORE - CACHE_BASE + 0x1000)
		return;
	slide = (int64_t)((uint64_t)cache - CACHE_BASE);
	if (memcmp((const void *)(CAPS_READER + slide), reader, sizeof(reader)) != 0) {
		m_say(@"MOTION: another CoreMotion than 24B156's: left alone\n");
		return;
	}
	*(volatile uint64_t *)(CAPS + slide) = CAPS_IPHONE11 & ~CAPS_CHIP;
	*(volatile uint8_t *)(CAPS_MORE + slide) = 0;
	__atomic_store_n((uint64_t *)(CAPS_ONCE + slide), ~0ull, __ATOMIC_RELEASE);
	if (strcmp(name, "Compass") == 0) {
		Method m = class_getInstanceMethod(objc_getClass("CMMotionManager"), sel_registerName("deviceMotion"));

		m_say([NSString stringWithFormat:@"MOTION: Compass: CoreMotion puts the sensors together itself%s\n", m ? "" : " (no CMMotionManager)"]);
		if (m) {
			was_motion = (id (*)(id, SEL))method_getImplementation(m);
			method_setImplementation(m, (IMP)my_motion);
		}
	}
}
