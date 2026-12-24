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
 *
 * AUTOMATIC BRIGHTNESS. iOS's own is CoreBrightness's, which has no display of its kind here. So it is made here, from the light
 * sensor's lux (kern.hakios.lux, bsd/dev/hakios.ssp.c): while the switch in Settings (Accessibility > Display & Text Size) is on (the
 * property "DisplayBrightnessAuto") and the display is ("DisplayAutoBrightnessActive"), looked at twice a second, the level follows a
 * curve over the light. A new target must stand 1 s to brighten and 3 s to darken (a hand over the sensor), and is gone to in about a
 * second. Where the owner moves the slider meanwhile, the whole curve moves with it, as on an iPhone, and stays so (kept with the level).
 */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <sys/sysctl.h>
#import <stdio.h>
#import <stdarg.h>
#import <fcntl.h>
#import <time.h>
#import <unistd.h>
#import <math.h>
#import <notify.h>
#import <pthread.h>

#define KEPT "/private/var/mobile/Library/Preferences/hakios-brightness"

static float gLevel = -1.0f;
static int gLast = -1;
static uint64_t gBorn, gKeptAt;
static float gBias;                             /* what the owner's slider adds to the curve */
static volatile int gAuto, gLit = 1;            /* the switch in Settings; the display on */
static volatile unsigned gTouched;              /* counts the slider's moves: a fade under way ends */
static pthread_mutex_t gPanel = PTHREAD_MUTEX_INITIALIZER;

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
	char text[32];
	int n = snprintf(text, sizeof(text), "%d %d\n", (int)(gLevel * 1000 + 0.5f), (int)lroundf(gBias * 1000)), fd = open(KEPT, O_WRONLY | O_CREAT | O_TRUNC, 0644);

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
		char text[32] = "", *end = NULL;
		int fd = open(KEPT, O_RDONLY);
		long v = -1;

		if (fd >= 0) {
			if (read(fd, text, sizeof(text) - 1) > 0) {
				v = strtol(text, &end, 10);
				long bias = end != NULL && end != text ? strtol(end, NULL, 10) : 0;
				gBias = bias >= -500 && bias <= 500 ? (float)bias / 1000.0f : 0;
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
	pthread_mutex_lock(&gPanel);
	if (v == gLast) {
		pthread_mutex_unlock(&gPanel);
		return;
	}
	rc = sysctlbyname("kern.hakios.brightness", NULL, NULL, &v, sizeof(v));
	if (why != NULL || rc != 0) {
		say("%s: level %.3f -> panel %d%s", why != NULL ? why : "a fade", (double)level_now(), v, rc == 0 ? "" : " NOT TAKEN");
	}
	if (rc == 0) {
		gLast = v;
	}
	pthread_mutex_unlock(&gPanel);
}

/* ---- automatic brightness ------------------------------------------------------------------------------------------------ */

/* the level for a light: straight lines over log10(lux + 1) */
static float
curve(float lux)
{
	static const float at[][2] = { { 0, 0.12f }, { 0.48f, 0.20f }, { 1.04f, 0.30f }, { 1.71f, 0.40f }, { 2.30f, 0.50f }, { 2.70f, 0.60f },
		{ 3.00f, 0.68f }, { 3.70f, 0.88f }, { 4.00f, 1.0f } };
	const unsigned n = sizeof(at) / sizeof(at[0]);
	float x = log10f(lux + 1);

	for (unsigned i = 1; i < n; i++) {
		if (x < at[i][0]) {
			return at[i - 1][1] + (at[i][1] - at[i - 1][1]) * (x - at[i - 1][0]) / (at[i][0] - at[i - 1][0]);
		}
	}
	return 1.0f;
}

static int
lux_now(void)
{
	int lux = -1;
	size_t size = sizeof(lux);

	return sysctlbyname("kern.hakios.lux", &lux, &size, NULL, 0) == 0 ? lux : -1;
}

static float
bounded(float level)
{
	return level < 0.05f ? 0.05f : level > 1.0f ? 1.0f : level;
}

static float gLight = -1;                       /* the light, smoothed; -1: none yet */

/* twice a second, on a queue of its own */
static void
follow_light(void)
{
	static int waited, dark, told;
	int lux;
	float target, from, gap;
	unsigned mine = gTouched;

	if (!gAuto || !gLit) {
		gLight = -1;            /* (the first look after this counts at once) */
		waited = 0;
		return;
	}
	if ((lux = lux_now()) < 0) {
		if (dark++ == 20) {
			say("automatic: no reading of the light sensor for 10 s: the level stays");
		}
		return;
	}
	dark = 0;
	bool first = gLight < 0;

	gLight = first ? (float)lux : gLight + ((float)lux - gLight) * 0.5f;
	target = bounded(curve(gLight) + gBias);
	from = level_now();
	gap = target - from;
	if (fabsf(gap) < 0.03f) {
		waited = 0;
		return;
	}
	if (++waited < (first ? 1 : gap > 0 ? 2 : 6)) {
		return;
	}
	waited = 0;
	if (told++ < 40) {
		say("automatic: %d lux: level %.3f -> %.3f (the slider's part %+.3f)", lux, (double)from, (double)target, (double)gBias);
	}
	for (int i = 1; i <= 30 && gAuto && gLit && mine == gTouched; i++) {
		gLevel = from + gap * (float)i / 30.0f;
		apply(NULL);
		if (i % 3 == 0) {
			/* UIKit's screens listen to this and ask for the level again: Control Centre's slider, open meanwhile, moves too */
			(void)notify_post("UIBacklightLevelChangedNotification");
		}
		usleep(33000);
	}
}

/* the owner moved the slider while the light is followed: the curve goes through that level from now on */
static void
slider_moved(float level)
{
	gTouched++;
	if (gAuto && gLight >= 0) {
		float bias = level - curve(gLight);

		gBias = bias < -0.5f ? -0.5f : bias > 0.5f ? 0.5f : bias;
	}
}

static void
follow_start(void)
{
	static dispatch_source_t timer;
	dispatch_queue_t queue = dispatch_queue_create("hakios.brightness.light", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
	    QOS_CLASS_UTILITY, 0));

	timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
	dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), NSEC_PER_SEC / 2, NSEC_PER_SEC / 10);
	dispatch_source_set_event_handler(timer, ^{ follow_light(); });
	dispatch_resume(timer);
}

static void
heard(id value, id key)
{
	if (![key isKindOfClass:[NSString class]]) {
		return;
	}
	if ([key isEqualToString:@"DisplayBrightnessAuto"] && [value isKindOfClass:[NSNumber class]]) {
		int on = [value boolValue];

		if (on != gAuto) {
			say("automatic brightness %s; the light sensor says %d lux", on ? "on" : "off", lux_now());
		}
		gAuto = on;
	} else if ([key isEqualToString:@"DisplayAutoBrightnessStatus"] && [value isKindOfClass:[NSDictionary class]]) {
		NSNumber *active = [value objectForKey:@"DisplayAutoBrightnessActive"];

		if ([active isKindOfClass:[NSNumber class]]) {
			gLit = [active boolValue];
		}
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
			slider_moved(level);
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
			heard(value, key);
			if (told++ < 24) {
				say("asked: %.60s = %.80s", [[key description] UTF8String], [[value description] UTF8String]);
			}
			((void (*)(id, SEL, id, id))was)(self, prop, value, key);
		}));
	}
	if ((m = class_getInstanceMethod(c, sel_registerName("isAutoBrightnessAvailable"))) != NULL) {
		method_setImplementation(m, imp_implementationWithBlock(^BOOL (id self) { (void)self; return YES; }));
	}
	say("the slider goes to the panel; the level is %.3f", (double)level_now());
	apply("the start");
	follow_start();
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
