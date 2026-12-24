/*
 * sbwall (part of sbmtlc.dylib): a stop-gap static wallpaper while PosterBoard has no poster.
 * In SpringBoard only, when /private/var/local/sbwallpaper.png exists: every 4 s (first after 6 s, for 10 min) every
 * SpringBoard window whose class name contains one of the words in /private/var/local/sbwallpaper-windows gets the
 * image as a sublayer (aspect fill): WORD:top (above the window's own content) or WORD:bottom (under it). Default
 * "Wallpaper:top HomeScreen:bottom": the lock screen's _SBWallpaperSecureWindow, and behind the home screen icons. Window class names are logged once to the console
 * ("SBWALL ..."), so the right window can be named if the default misses. Remove the PNG to turn it off.
 */
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/sysctl.h>
#include <errno.h>
#include <objc/message.h>
#include <string.h>
#include <time.h>
#import <objc/runtime.h>
#import <IOSurface/IOSurfaceRef.h>

#define WALL_PNG "/usr/lib/sbwallpaper.png"
#define WALL_DARK "/usr/lib/sbwallpaper-dark.png"
#define WALL_WINDOWS "/private/var/local/sbwallpaper-windows"

static void wall_say(NSString *text)
{
	char line[300];
	int n = snprintf(line, sizeof(line), "SBWALL[%d]: %s", getpid(), text.UTF8String);
	(void)sysctlbyname("kern.sweet_say", NULL, NULL, line, (size_t)(n < 299 ? n : 299));
}

static NSArray<UIWindow *> *all_windows(void)
{
	NSMutableArray *out = [NSMutableArray array];
	UIApplication *app = [UIApplication sharedApplication];
	if (!app)
		return out;
	for (UIScene *scene in app.connectedScenes)
		if ([scene isKindOfClass:[UIWindowScene class]])
			[out addObjectsFromArray:((UIWindowScene *)scene).windows];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
	for (UIWindow *w in app.windows)
		if (![out containsObject:w])
			[out addObject:w];
#pragma clang diagnostic pop
	return out;
}

static void display_check(void);

/*
 * The picture as a surface of the graphics system's own: as a CGImage, CoreAnimation gave it to the GPU as plain memory, and
 * the whole of it (5.5 MB) was cleaned out of the processor's caches for every pass that drew it, 15 MB a frame.
 */
static id wall_surface(CGImageRef image)
{
	size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image), row = (w * 4 + 63) & ~(size_t)63;
	IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef) @{
		(__bridge id)kIOSurfaceWidth : @(w), (__bridge id)kIOSurfaceHeight : @(h), (__bridge id)kIOSurfaceBytesPerElement : @4,
		(__bridge id)kIOSurfaceBytesPerRow : @(row), (__bridge id)kIOSurfaceAllocSize : @(row * h),
		(__bridge id)kIOSurfacePixelFormat : @((uint32_t)'BGRA') });

	if (!s)
		return nil;
	IOSurfaceLock(s, 0, NULL);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef c = CGBitmapContextCreate(IOSurfaceGetBaseAddress(s), w, h, 8, IOSurfaceGetBytesPerRow(s), space,
	    (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	if (c) {
		CGContextSetRGBFillColor(c, 0, 0, 0, 1);
		CGContextFillRect(c, CGRectMake(0, 0, w, h));
		CGContextDrawImage(c, CGRectMake(0, 0, w, h), image);
		CGContextRelease(c);
	}
	CGColorSpaceRelease(space);
	IOSurfaceUnlock(s, 0, NULL);
	if (!c) {
		CFRelease(s);
		return nil;
	}
	return (__bridge_transfer id)s;
}

static void wall_pass(id image, NSArray<NSString *> *words, int pass)
{
	NSArray<UIWindow *> *windows = all_windows();
	static NSMutableSet *named;
	if (!named)
		named = [NSMutableSet set];
	int applied = 0;
	for (UIWindow *w in windows) {
		NSString *cls = NSStringFromClass([w class]);
		if (![named containsObject:cls]) {
			[named addObject:cls];
			wall_say([NSString stringWithFormat:@"window %@ level %.0f hidden %d frame %.0fx%.0f", cls, w.windowLevel, w.hidden,
							    w.bounds.size.width, w.bounds.size.height]);
		}
		int want = 0; /* 1 top, 2 bottom */
		for (NSString *entry in words) {
			NSArray *parts = [entry componentsSeparatedByString:@":"];
			NSString *word = parts.firstObject;
			if (word.length && [cls rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound)
				want = (parts.count > 1 && [parts[1] isEqualToString:@"bottom"]) ? 2 : 1;
		}
		if (!want)
			continue;
		CALayer *mine = nil;
		for (CALayer *l in w.layer.sublayers)
			if ([l.name isEqualToString:@"sbwall"])
				mine = l;
		if (!mine) {
			mine = [CALayer layer];
			mine.name = @"sbwall";
			mine.contents = image;
			mine.opaque = YES;
			mine.contentsGravity = kCAGravityResizeAspectFill;
			mine.masksToBounds = YES;
			mine.zPosition = 0;
			if (want == 2)
				[w.layer insertSublayer:mine atIndex:0];
			else
				[w.layer addSublayer:mine];
			wall_say([NSString stringWithFormat:@"image on %@ (%.0fx%.0f, %s)", cls, w.bounds.size.width, w.bounds.size.height,
							    want == 2 ? "bottom" : "top"]);
		} else if (want == 1 && mine != w.layer.sublayers.lastObject) {
			[mine removeFromSuperlayer];
			[w.layer addSublayer:mine];
		} else if (want == 2 && mine != w.layer.sublayers.firstObject) {
			[mine removeFromSuperlayer];
			[w.layer insertSublayer:mine atIndex:0];
		}
		mine.frame = w.layer.bounds;
		if (mine.contents != image)
			mine.contents = image;
		applied++;
	}
	if (pass == 0 || (pass % 15 == 0))
		wall_say([NSString stringWithFormat:@"pass %d: %lu windows, image on %d", pass, (unsigned long)windows.count, applied]);
}

void sbwall_start(void)
{
	if (strcmp(getprogname(), "SpringBoard") != 0 || access(WALL_PNG, R_OK) != 0)
		return;
	NSArray<NSString *> *words = @[ @"Wallpaper:top", @"HomeScreen:bottom" ];
	NSString *list = [NSString stringWithContentsOfFile:@WALL_WINDOWS encoding:NSUTF8StringEncoding error:nil];
	if (list.length)
		words = [list componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	__block id image = nil, light = nil, dark = nil;
	__block int pass = 0;
	dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
	dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), 4 * NSEC_PER_SEC, NSEC_PER_SEC);
	dispatch_source_set_event_handler(timer, ^{
		@autoreleasepool {
			if (!image) {
				UIImage *ui = [UIImage imageWithContentsOfFile:@WALL_PNG];
				light = image = ui.CGImage ? wall_surface(ui.CGImage) ?: (__bridge id)ui.CGImage : nil;
				ui = [UIImage imageWithContentsOfFile:@WALL_DARK];
				dark = ui.CGImage ? wall_surface(ui.CGImage) ?: (__bridge id)ui.CGImage : light;
				wall_say([NSString stringWithFormat:@"%s: %s, windows matching %@", WALL_PNG, image ? "loaded" : "NOT loaded",
								    [words componentsJoinedByString:@","]]);
				if (!image) {
					dispatch_source_cancel(timer);
					return;
				}
			}
			display_check();
			image = UIScreen.mainScreen.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
			@try {
				wall_pass(image, words, pass);
			} @catch (NSException *e) {
				wall_say([NSString stringWithFormat:@"exception %@", e.reason]);
			}
			pass++;         /* (S8+: for good, so that the wallpaper follows light and dark) */
		}
	});
	dispatch_resume(timer);
	static dispatch_source_t keep;
	keep = timer;
	(void)keep;
	wall_say(@"armed");
}

/*
 * S8+: the home screen's vibrations. iOS plays them as sound on the audio plug-in's "Actuator" (audiomxd), a long way that
 * may be slow or not work yet; here a feedback that UIKit plays in SpringBoard goes to the motor at once as well
 * (/dev/hakios-haptic, bsd/dev/dream_haptic.h: a loud write is 30 ms of vibration, two at once are one).
 */
static void buzz(const char *who)
{
	static int fd = -2, said;
	static uint64_t last;
	uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);      /* (not the calendar: it was negative in 1969) */

	if (fd == -2) {
		fd = open("/dev/hakios-haptic", O_WRONLY | O_NONBLOCK);
		wall_say([NSString stringWithFormat:@"the motor: %s", fd < 0 ? strerror(errno) : "open"]);
	}
	if (fd < 0 || now - last < 60000000ull)
		return;
	last = now;
	const unsigned tap = 30u << 16 | 10000u;         /* 30 ms, at once; iOS's own sound of it is left out then (dream_haptic.h) */
	(void)write(fd, &tap, sizeof(tap));
	if (said++ < 12)
		wall_say([NSString stringWithFormat:@"a vibration by %s", who]);
}

static void hook(const char *cls, const char *sel, IMP mine, IMP *was)
{
	Method m = class_getInstanceMethod(objc_getClass(cls), sel_registerName(sel));

	if (m)
		*was = method_setImplementation(m, mine);
	if (!m || strcmp(getprogname(), "SpringBoard") == 0)
		wall_say([NSString stringWithFormat:@"-[%s %s]: %s", cls, sel, m ? "hooked" : "not there"]);
}

/*
 * A hook that sees a call and passes it on with every register as it was (these methods take doubles and points):
 * note_NAME(x0, x1, x2, d0) first, then the method itself.
 */
#define SEEN(n) \
	static IMP was_##n __attribute__((used)); \
	static void note_##n(void *self, void *cmd, uintptr_t x2, double d0) __attribute__((used)); \
	__attribute__((naked)) static void tramp_##n(void) \
	{ \
		__asm__ volatile( \
		    "stp x29, x30, [sp, #-16]!\n mov x29, sp\n sub sp, sp, #208\n" \
		    "stp x0, x1, [sp]\n stp x2, x3, [sp, #16]\n stp x4, x5, [sp, #32]\n stp x6, x7, [sp, #48]\n str x8, [sp, #64]\n" \
		    "stp q0, q1, [sp, #80]\n stp q2, q3, [sp, #112]\n stp q4, q5, [sp, #144]\n stp q6, q7, [sp, #176]\n" \
		    "bl _note_" #n "\n" \
		    "ldp q0, q1, [sp, #80]\n ldp q2, q3, [sp, #112]\n ldp q4, q5, [sp, #144]\n ldp q6, q7, [sp, #176]\n" \
		    "ldp x0, x1, [sp]\n ldp x2, x3, [sp, #16]\n ldp x4, x5, [sp, #32]\n ldp x6, x7, [sp, #48]\n ldr x8, [sp, #64]\n" \
		    "mov sp, x29\n ldp x29, x30, [sp], #16\n" \
		    "adrp x16, _was_" #n "@PAGE\n ldr x16, [x16, _was_" #n "@PAGEOFF]\n br x16\n"); \
	} \
	static void note_##n(__unused void *self, __unused void *cmd, __unused uintptr_t x2, __unused double d0)

SEEN(feedback) { if (x2 != 0) buzz("a generator"); }
SEEN(play) { buzz("a feedback"); }
SEEN(pattern) { buzz("a pattern"); }
SEEN(menu) { buzz("a menu"); }
SEEN(edit) { if (x2 & 1) buzz("the icons' editing"); }

/* the display: SpringBoard's backlight controller goes to a factor, 0 is off (kern.sweet_display) */
static int display_now = 1;
static void display(int on, const char *who)
{
	static int said;

	display_now = on;
	(void)sysctlbyname("kern.sweet_display", NULL, NULL, &on, sizeof(on));
	if (said++ < 120)
		wall_say([NSString stringWithFormat:@"the display %s (%s)", on ? "on" : "off", who]);
}
static uint64_t bits_of(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }
SEEN(will) { display(bits_of(d0) != 0, "will animate"); }
/* ("did" speaks of the change before: it comes with the next request, as BacklightServices never finishes one here) */

/*
 * SpringBoard asks BacklightServices whether the display is on, and that never finishes a change on this phone, so that a
 * press of the power key was taken for "wake" with the display on. Here SpringBoard's controller answers with the state it
 * asked for last (1 on, 2 dimmed, 3 always on, 4 off), and each request is finished after 0.3 s.
 */
static long wished, wishes;
static long (*was_state)(id, SEL);
static BOOL (*was_ison)(id, SEL), (*was_isdim)(id, SEL);
static void (*was_set)(id, SEL, long, long, BOOL, id);

static long my_state(id self, SEL cmd) { return wished ? wished : was_state(self, cmd); }
static BOOL my_ison(id self, SEL cmd) { return wished ? wished <= 2 : was_ison(self, cmd); }
static BOOL my_isdim(id self, SEL cmd) { return wished ? wished != 1 : was_isdim(self, cmd); }

static void my_set(id self, SEL cmd, long state, long source, BOOL animated, id completion)
{
	static int said;
	long mine = ++wishes, before = my_state(self, sel_registerName("backlightState"));

	if (said++ < 80)
		wall_say([NSString stringWithFormat:@"backlight: %ld -> %ld, source %ld%s", before, state, source, animated ? ", animated" : ""]);
	was_set(self, cmd, state, source, animated, completion);
	if (state < 1 || state > 4 || mine != wishes)
		return;
	wished = state;
	if (display_now != (state <= 2))
		display(state <= 2, "the state");
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
		static const long bls[5] = { 0, 2, 3, 1, 0 };
		SEL done = sel_registerName("backlight:didCompleteUpdateToState:forEvent:");
		Ivar v = class_getInstanceVariable(object_getClass(self), "_backlightCompletion");

		if (mine != wishes || !v || *(void **)((char *)(__bridge void *)self + ivar_getOffset(v)) == NULL)
			return;
		((void (*)(id, SEL, id, long, id))objc_msgSend)(self, done, nil, bls[state], nil);
	});
}

/* now and then: the display must not stay as it is when SpringBoard means it to be otherwise (twice in a row) */
static void display_check(void)
{
	static int off_by;
	Class c = objc_getClass("SBBacklightController");
	SEL shared = sel_registerName("sharedInstance"), is = sel_registerName("screenIsOn");

	if (strcmp(getprogname(), "SpringBoard") != 0 || ![c respondsToSelector:shared])
		return;
	id b = ((id (*)(id, SEL))objc_msgSend)(c, shared);
	if (![b respondsToSelector:is])
		return;
	int on = ((BOOL (*)(id, SEL))objc_msgSend)(b, is);
	if (on == display_now)
		off_by = 0;
	else if (++off_by >= 2) {
		off_by = 0;
		display(on, "the check");
	}
}

static void haptic_hooks(void)
{
	hook("UIFeedbackGenerator", "_playFeedback:withMinimumIntervalPassed:since:prefersRegularPace:atLocation:", (IMP)tramp_feedback, &was_feedback);
	hook("_UIFeedback", "playWithCompletion:", (IMP)tramp_play, &was_play);
	hook("_UIFeedbackPattern", "play", (IMP)tramp_pattern, &was_pattern);
	if (strcmp(getprogname(), "SpringBoard") != 0)
		return;         /* (an app: UIKit's feedbacks only) */
	hook("SBIconView", "contextMenuInteraction:willDisplayMenuForConfiguration:animator:", (IMP)tramp_menu, &was_menu);
	hook("SBHIconManager", "setEditing:", (IMP)tramp_edit, &was_edit);
	hook("SBBacklightController", "_notifyObserversWillAnimateToFactor:source:", (IMP)tramp_will, &was_will);
	hook("SBBacklightController", "backlightState", (IMP)my_state, (IMP *)&was_state);
	hook("SBBacklightController", "screenIsOn", (IMP)my_ison, (IMP *)&was_ison);
	hook("SBBacklightController", "screenIsDim", (IMP)my_isdim, (IMP *)&was_isdim);
	hook("SBBacklightController", "setBacklightState:source:animated:completion:", (IMP)my_set, (IMP *)&was_set);
}

/* S8+: what SpringBoard does with the power key and the volume keys, in the log */
#define NOTED(n, text) static void *(*was_##n)(id, SEL, void *, void *); \
	static void *my_##n(id self, SEL cmd, void *a, void *b) { static int c; if (c++ < 40) wall_say(@text); return was_##n(self, cmd, a, b); }
NOTED(ldown, "lock button: down")
NOTED(lsingle, "lock button: single press seen")
NOTED(laction, "lock button: single press DONE")
NOTED(lfail, "lock button: single press failed")
NOTED(llong, "lock button: long press")
NOTED(vup, "volume: up")
NOTED(vdown, "volume: down")

static void lock_hooks(void)
{
	if (strcmp(getprogname(), "SpringBoard") != 0)
		return;
	hook("SBLockHardwareButton", "buttonDown:", (IMP)my_ldown, (IMP *)&was_ldown);
	hook("SBLockHardwareButton", "singlePress:", (IMP)my_lsingle, (IMP *)&was_lsingle);
	hook("SBLockHardwareButtonActions", "performSinglePressAction", (IMP)my_laction, (IMP *)&was_laction);
	hook("SBLockHardwareButtonActions", "performSinglePressDidFailActions", (IMP)my_lfail, (IMP *)&was_lfail);
	hook("SBLockHardwareButtonActions", "performLongPressActions", (IMP)my_llong, (IMP *)&was_llong);
	hook("SBVolumeControl", "increaseVolume", (IMP)my_vup, (IMP *)&was_vup);
	hook("SBVolumeControl", "decreaseVolume", (IMP)my_vdown, (IMP *)&was_vdown);
}

/* S8+: a library of its own (m.dylib in SpringBoard only) */
__attribute__((constructor)) static void sbwall_init(void)
{
	if (strcmp(getprogname(), "SpringBoard") != 0) {
		haptic_hooks();
		return;
	}
	{
		/* once: PosterBoard's store, made while the posters could not make their descriptors ("up to date", with none in it) */
		static const char store[] = "/var/mobile/Library/Application Support/PRBPosterExtensionDataStore";
		static const char mark[] = "/var/mobile/Library/.sb-posters-reset-2";
		if (access(mark, F_OK) != 0) {
			char old[200];
			snprintf(old, sizeof(old), "%s.old2", store);
			int r = rename(store, old), fd = open(mark, O_CREAT | O_WRONLY, 0644);
			wall_say([NSString stringWithFormat:@"the posters' store set aside: %s", r == 0 ? "yes" : strerror(errno)]);
			if (fd >= 0)
				close(fd);
		}
	}
	sbwall_start();
	haptic_hooks();
	lock_hooks();
	extern void torch_hooks(void);
	torch_hooks();
	extern void quick_hooks(void);
	quick_hooks();
	extern void pill_hooks(void);
	pill_hooks();
}
