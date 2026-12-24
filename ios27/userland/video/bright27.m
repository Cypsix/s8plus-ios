/*
 * b.dylib for the Galaxy S8+ (in backboardd): the brightness slider to the panel. After Scion's
 * tools/ios27/brightness/sbbright.m (MIT-0), read again against 24B156's backboardd:
 *
 *   Control Centre and Settings call BKSDisplayBrightnessSet; in backboardd that is
 *   -[BKDisplayBrightnessUpdateTransactionManager setDisplayBrightness:permanently:], which calls
 *   -[BKDisplayBrightnessController setBrightnessLevel:reason:options:] with the same value, and when the finger is lifted
 *   again with what -brightnessLevel answers. The controller hands it to CoreBrightness, which has no display here, and
 *   -brightnessLevel would answer nothing. So: the level is taken from that one method (the original counted the first as a
 *   second factor, which would square the slider), kept, answered, sent to kern.hakios.brightness (0-255; the kernel's
 *   curve is the level's square), and written down for the next start.
 */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <sys/sysctl.h>
#import <stdio.h>
#import <stdarg.h>
#import <fcntl.h>
#import <time.h>
#import <unistd.h>

#define KEPT "/private/var/mobile/Library/Preferences/hakios-brightness"

static float gLevel = -1.0f;
static int gLast = -1;
static uint64_t gBorn, gKeptAt;

static void say(const char *f, ...) __attribute__((format(printf, 1, 2)));
static void
say(const char *f, ...)
{
	static int console = -1, lines;
	char line[256];
	int n;
	va_list ap;

	if (lines++ > 120) {
		return;
	}
	n = snprintf(line, sizeof(line), "BRIGHT[%d]: ", getpid());
	va_start(ap, f);
	n += vsnprintf(line + n, sizeof(line) - (size_t)n, f, ap);
	va_end(ap);
	if (n > (int)sizeof(line) - 2) {
		n = sizeof(line) - 2;
	}
	line[n++] = '\n';
	if (console < 0) {
		console = open("/dev/console", O_WRONLY | O_NOCTTY | O_NONBLOCK);
	}
	(void)write(console >= 0 ? console : 2, line, (size_t)n);
}

static void
keep(void)
{
	char text[16];
	int n = snprintf(text, sizeof(text), "%d\n", (int)(gLevel * 1000 + 0.5f)), fd = open(KEPT, O_WRONLY | O_CREAT | O_TRUNC, 0644);

	if (fd >= 0) {
		(void)write(fd, text, (size_t)n);
		close(fd);
	} else {
		static int told;
		if (!told++) {
			say("the level cannot be kept (%s: errno %d)", KEPT, errno);
		}
	}
}

static float
level_now(void)
{
	if (gLevel < 0) {
		char text[16] = "";
		int fd = open(KEPT, O_RDONLY);
		long v = -1;

		if (fd >= 0) {
			if (read(fd, text, sizeof(text) - 1) > 0) {
				v = strtol(text, NULL, 10);
			}
			close(fd);
		}
		gLevel = v >= 50 && v <= 1000 ? (float)v / 1000.0f : 0.7f;
	}
	return gLevel;
}

static void
apply(const char *why)
{
	int v = (int)(12.5f + level_now() * 243.0f), rc;

	v = v < 12 ? 12 : v > 255 ? 255 : v;
	if (v == gLast) {
		return;
	}
	rc = sysctlbyname("kern.hakios.brightness", NULL, NULL, &v, sizeof(v));
	say("%s: level %.3f -> panel %d%s", why, (double)level_now(), v, rc == 0 ? "" : " NOT TAKEN");
	if (rc == 0) {
		gLast = v;
	}
}

static void
install(int tries)
{
	Class c = objc_getClass("BKDisplayBrightnessController");
	SEL set = sel_registerName("setBrightnessLevel:reason:options:"), prop = sel_registerName("setProperty:forKey:"),
	    can = sel_registerName("isBrightnessLevelControlAvailable");
	Method m = c != Nil ? class_getInstanceMethod(c, set) : NULL;

	if (m == NULL) {
		say("no BKDisplayBrightnessController that sets a level: the slider does nothing");
		return;
	}
	(void)tries;
	{
		IMP was = method_getImplementation(m);

		method_setImplementation(m, imp_implementationWithBlock(^void (id self, float level, id reason, unsigned long long options) {
			((void (*)(id, SEL, float, id, unsigned long long))was)(self, set, level, reason, options);
			if (!(level >= 0 && level <= 1)) {
				return;
			}
			/* (iOS's start: 50 % for want of a light sensor's settings, over the level that was kept) */
			if (reason != nil && [[reason description] hasPrefix:@"synchronizeALS"]) {
				return;
			}
			if (level < 0.1f && clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - gBorn < 30ull * NSEC_PER_SEC) {
				say("level %.3f at the start (%s): not taken", (double)level, reason != nil ? [[reason description] UTF8String] : "-");
				return;
			}
			gLevel = level;
			apply(reason != nil ? [[reason description] UTF8String] : "-");
			/* kept half a second after the last change, off this thread */
			uint64_t mine = gKeptAt = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
				if (gKeptAt == mine) {
					keep();
				}
			});
		}));
	}
	static const char *const asks[] = { "brightnessLevel", "unentitledBrightnessLevel" };
	for (unsigned i = 0; i < 2; i++) {
		if ((m = class_getInstanceMethod(c, sel_registerName(asks[i]))) != NULL) {
			method_setImplementation(m, imp_implementationWithBlock(^float (id self) { (void)self; return level_now(); }));
		}
	}
	if ((m = class_getInstanceMethod(c, can)) != NULL) {
		method_setImplementation(m, imp_implementationWithBlock(^BOOL (id self) { (void)self; return YES; }));
	}
	if ((m = class_getInstanceMethod(c, prop)) != NULL) {
		/* (said only: what else iOS asks of the display) */
		IMP was = method_getImplementation(m);
		__block int told = 0;

		method_setImplementation(m, imp_implementationWithBlock(^void (id self, id value, id key) {
			if (told++ < 24) {
				say("asked: %.60s = %.80s", [[key description] UTF8String], [[value description] UTF8String]);
			}
			((void (*)(id, SEL, id, id))was)(self, prop, value, key);
		}));
	}
	say("the slider goes to the panel; the level is %.3f", (double)level_now());
	apply("the start");
}

__attribute__((constructor)) static void
bright_init(void)
{
	if (strcmp(getprogname(), "backboardd") != 0) {
		return;
	}
	gBorn = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
	/* the class is backboardd's own: there once its image is set up, which is after this */
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ install(0); });
}
