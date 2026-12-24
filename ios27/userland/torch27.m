/*
 * S8+: Control Centre's and the lock screen's flashlight (part of m.dylib, SpringBoard only). iOS asks AVFoundation's
 * AVFlashlight, which asks the camera server for the back camera's lamp; there is no camera driver yet, and none is needed:
 * here AVFlashlight speaks to the kernel's lamp itself (/dev/hakios-torch, bsd/dev/starlte_torch.c: a level of 0 to 1000).
 * Without that node nothing is changed.
 */
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>
#import <objc/runtime.h>
#import <objc/message.h>

static int lamp = -1;
static float lamp_level;
static unsigned lamp_writes;

unsigned torch_writes(void);
int torch_flip(void);
BOOL torch_known(void);
unsigned torch_writes(void) { return lamp_writes; }

static void torch_say(NSString *text)
{
	char line[300];
	int n = snprintf(line, sizeof(line), "TORCH[%d]: %s", getpid(), text.UTF8String);
	(void)sysctlbyname("kern.sweet_say", NULL, NULL, line, (size_t)(n < 299 ? n : 299));
}

static BOOL lamp_set(id self, float level)
{
	unsigned value = level <= 0 ? 0 : level >= 1 ? 1000 : (unsigned)(level * 1000 + 0.5f);
	BOOL ok = write(lamp, &value, sizeof(value)) == sizeof(value);
	static int said;

	lamp_writes++;
	if (said++ < 30)
		torch_say([NSString stringWithFormat:@"level %u of 1000: %s", value, ok ? "taken" : strerror(errno)]);
	if (ok && level != lamp_level) {
		[self willChangeValueForKey:@"flashlightLevel"];
		lamp_level = level <= 0 ? 0 : level >= 1 ? 1 : level;
		[self didChangeValueForKey:@"flashlightLevel"];
	}
	return ok;
}

/*
 * -[AVFlashlight init] gives itself up when its connection to the camera server is missing at the end (seen in 24B156's code),
 * and here there never is one: SBUIFlashlightController then had no flashlight at all, so the lock screen's button was a
 * disabled one (a press on it fell through to the wallpaper's editor behind) and Control Centre's did nothing. Every method
 * that would look into the object is the lamp's own by now, so it is made as a plain object.
 */
static __weak id lamp_object;
BOOL torch_known(void) { return lamp_object != nil; }
static id t_init(id self, __unused SEL cmd)
{
	struct objc_super up = { self, [NSObject class] };
	id made = ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&up, @selector(init));

	lamp_object = made;
	torch_say(@"iOS made its flashlight");
	return made;
}
static float t_one(__unused id self, __unused SEL cmd) { return 1; }

static BOOL t_yes(__unused id self, __unused SEL cmd) { return YES; }
static BOOL t_no(__unused id self, __unused SEL cmd) { return NO; }
static void t_nothing(__unused id self, __unused SEL cmd) {}
static void t_nothing1(__unused id self, __unused SEL cmd, __unused BOOL a) {}
static void t_beam(__unused id self, __unused SEL cmd, __unused float w) {}
static float t_level(__unused id self, __unused SEL cmd) { return lamp_level; }
static BOOL t_set(id self, __unused SEL cmd, float level, NSError **error)
{
	BOOL ok = lamp_set(self, level);
	if (!ok && error)
		*error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
	return ok;
}
/* the camera's power, not its light: the lock screen asks for it when a finger lands on the button, the level comes after */
static BOOL t_on(__unused id self, __unused SEL cmd, __unused NSError **error) { return lamp >= 0; }
/* the lamp the other way round, without iOS: 1 lit, 0 dark, -1 no lamp */
int torch_flip(void)
{
	if (lamp < 0)
		return -1;
	(void)lamp_set(lamp_object, lamp_level > 0 ? 0 : 1);
	return lamp_level > 0;
}
static void t_off(id self, __unused SEL cmd) { (void)lamp_set(self, 0); }

static int put(Class c, const char *sel, IMP mine)
{
	Method m = c ? class_getInstanceMethod(c, sel_registerName(sel)) : NULL;

	if (m)
		method_setImplementation(m, mine);
	return m != NULL;
}

void torch_hooks(void)
{
	Class c;
	int n = 0;

	lamp = open("/dev/hakios-torch", O_RDWR | O_NONBLOCK);
	if (lamp < 0) {
		torch_say([NSString stringWithFormat:@"no lamp: %s", strerror(errno)]);
		return;
	}
	{
		/* once: MobileGestalt's kept answers, made while the device tree had no flash; made anew at the next start */
		static const char mark[] = "/var/mobile/Library/.sb-gestalt-flash";
		if (access(mark, F_OK) != 0) {
			int r = unlink("/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist");
			int fd = open(mark, O_CREAT | O_WRONLY, 0644);
			torch_say([NSString stringWithFormat:@"MobileGestalt's kept answers removed: %s", r == 0 ? "yes" : strerror(errno)]);
			if (fd >= 0)
				close(fd);
		}
	}
	c = objc_getClass("AVFlashlight");
	if (!c) {
		(void)dlopen("/System/Library/PrivateFrameworks/AVFCapture.framework/AVFCapture", RTLD_LAZY);
		c = objc_getClass("AVFlashlight");
	}
	if (!c) {
		torch_say(@"no AVFlashlight here");
		return;
	}
	n += put(object_getClass((id)c), "hasFlashlight", (IMP)t_yes);
	n += put(c, "init", (IMP)t_init);
	n += put(c, "beamWidth", (IMP)t_one);
	n += put(c, "setBeamWidth:", (IMP)t_beam);
	n += put(c, "_setupFlashlightPreservingState:", (IMP)t_nothing1);
	n += put(c, "_teardownFlashlight", (IMP)t_nothing);
	n += put(c, "_reconnectToServer", (IMP)t_nothing);
	n += put(c, "isAvailable", (IMP)t_yes);
	n += put(c, "isOverheated", (IMP)t_no);
	n += put(c, "beamWidthControlSupported", (IMP)t_no);
	n += put(c, "flashlightLevel", (IMP)t_level);
	n += put(c, "setFlashlightLevel:withError:", (IMP)t_set);
	n += put(c, "turnPowerOnWithError:", (IMP)t_on);
	n += put(c, "turnPowerOff", (IMP)t_off);
	torch_say([NSString stringWithFormat:@"%d of 14 of AVFlashlight's methods are the lamp's", n]);
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		Class k = objc_getClass("SBUIFlashlightController");
		id one = k && [k respondsToSelector:@selector(sharedInstance)] ? ((id (*)(id, SEL))objc_msgSend)((id)k, @selector(sharedInstance)) : nil;
		SEL again = sel_registerName("_performAsyncDefaultInitalization"), av = sel_registerName("isAvailable");

		/* made before the methods were the lamp's: iOS is asked to look for its flashlight once more */
		if (one && !torch_known() && [one respondsToSelector:again])
			((void (*)(id, SEL))objc_msgSend)(one, again);
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
			torch_say([NSString stringWithFormat:@"iOS's flashlight: %s, available %d", torch_known() ? "there" : "MISSING",
			    [one respondsToSelector:av] ? ((BOOL (*)(id, SEL))objc_msgSend)(one, av) : -1]);
		});
	});
}
