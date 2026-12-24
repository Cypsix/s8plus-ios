/*
 * s.dylib, inserted into a few of iOS 27's programs on the S8+: what they say with os_log (whose daemon does not run here) in the
 * kernel's log, the one the PC can read: every error and fault, and the lines about the words below; each kind of line three
 * times, LINES a program at most.
 */
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <sys/sysctl.h>
#include <unistd.h>
#define LINES 260
typedef void (^hook_t)(uint8_t type, void *message);

static const char *words[24];
static uint32_t seen[512];
static uint8_t times[512];
static int lines, most = LINES;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static void say(uint8_t type, const char *text)
{
	char line[312];
	int n = snprintf(line, sizeof(line), "OSLOG %s[%d] %s: %s", getprogname(), getpid(),
	    type == 0x11 ? "FAULT" : type == 0x10 ? "error" : "says", text);

	for (int i = 0; i < n && i < (int)sizeof(line) - 1; i++)
		if ((unsigned char)line[i] < 32)
			line[i] = ' ';
	(void)sysctlbyname("kern.sweet_say", NULL, NULL, line, (size_t)(n < 311 ? n : 311));
}

/* the same line but for its numbers: at most three times */
static bool fresh(const char *s)
{
	uint32_t h = 2166136261u;

	for (int i = 0; s[i] && i < 110; i++)
		if (!(s[i] >= '0' && s[i] <= '9') && !(s[i] >= 'a' && s[i] <= 'f') && !(s[i] >= 'A' && s[i] <= 'F'))
			h = (h ^ (uint8_t)s[i]) * 16777619u;
	for (unsigned k = 0; k < 512; k++) {
		unsigned at = (h + k) & 511;
		if (times[at] == 0)
			seen[at] = h;
		if (seen[at] == h)
			return times[at] < 3 ? (times[at]++, true) : false;
	}
	return false;
}

/*
 * The S8+: audiomxd's vibration patterns (the picker in Settings, an alert's "legacy plist" vibration) end in "Could not start vibe
 * for actionID" (libVibeSynthEngine is not initialized: '!itl'). Until that works: the motor itself, half a second
 * (/dev/hakios-haptic: a loud write is 30 ms).
 */
static void vibe_instead(void)
{
	static int busy;

	if (__sync_lock_test_and_set(&busy, 1))
		return;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		static short loud[256];
		int fd = open("/dev/hakios-haptic", O_WRONLY | O_NONBLOCK), n = 0;

		for (int i = 0; i < 256; i++)
			loud[i] = i & 1 ? -24000 : 24000;
		for (; fd >= 0 && n < 20; n++) {
			(void)write(fd, loud, sizeof(loud));
			usleep(25000);
		}
		if (fd >= 0)
			close(fd);
		say(0, fd >= 0 ? "a vibration given to the motor instead" : "no motor");
		__sync_lock_release(&busy);
	});
}

/*
 * iconservicesagent drew every icon anew at each start, 150 % of the processors for five minutes and more (23 December 2026): its store
 * belongs in a system group's container, which this system does not have. It is given that very place, made by the overlay (the kernel's
 * list of files), unless it has one in a container already.
 */
@interface NSObject (IconDefaults)
+ (id)sharedInstance;
- (NSURL *)cacheURL;
- (void)set_cacheURL:(NSURL *)url;
@end

static void icons_said(NSURL *at, const char *when)
{
	NSArray *files = at ? [NSFileManager.defaultManager contentsOfDirectoryAtPath:at.path error:nil] : nil;
	char line[400];
	snprintf(line, sizeof(line), "icons: %s: the store is %s, %lu files", when, at ? at.path.UTF8String : "nowhere", (unsigned long)files.count);
	say(0, line);
}

static void icons_store(void)
{
	Class c = NSClassFromString(@"ISDefaults");
	id d = [c respondsToSelector:@selector(sharedInstance)] ? [c sharedInstance] : nil;
	if (![d respondsToSelector:@selector(cacheURL)] || ![d respondsToSelector:@selector(set_cacheURL:)]) {
		say(0, "icons: no ISDefaults");
		return;
	}
	NSURL *was = [d cacheURL];
	icons_said(was, "as it was");
	if (![was.path containsString:@"/containers/"]) {
		NSURL *own = [NSURL fileURLWithPath:@"/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.lsd.iconscache/Library/Caches/com.apple.IconsCache" isDirectory:YES];
		if (access(own.path.fileSystemRepresentation, W_OK) == 0)
			[d set_cacheURL:own];
		else
			say(0, "icons: its own place cannot be written");
	}
	icons_said([d cacheURL], "from now on");
	for (int s = 60; s <= 600; s *= 3)
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, s * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ icons_said([d cacheURL], "later"); });
}

__attribute__((constructor)) static void spy_init(void)
{
	static const struct { const char *program, *words; } list[] = {
		{ "audiomxd", "icrophone|ecord|nput|kTCC|TCC|ermission|ctivat|nterrupt|irtualAudio|ession|ailed|odec|tart" },
		{ "VoiceMemos", "ecord|udio|ession|ailed|rror|nterrupt|icrophone" },
		{ "Camera", "apture|amera|ession|ailed|rror" },
		{ "Preferences", "WFJoin|WFNetwork|WFClient|WFAssoc|oin |ssociat|CWF" },
		{ "SpringBoard", "oster|allery|allpaper" },
		{ "PosterBoard", "allery|ailed|escriptor|imed out" },
		{ "MobileSafari", "WebProcess|rocessDid|erminat|rashed" },
		{ "duetexpertd", "allery|oster" },
		{ "wifid", "nown|uto|assword|eychain|ersist|list|erver|load|save|rite" },
		{ "iconservicesagent", "tore|ache|ontainer|alidat|andbox" },
	};
	void (*set)(uint8_t, hook_t) = (void (*)(uint8_t, hook_t))dlsym(RTLD_DEFAULT, "os_log_set_hook");
	char *(*copy)(void *) = (char *(*)(void *))dlsym(RTLD_DEFAULT, "os_log_copy_message_string");
	const char *all = "ailed|rror";
	int n = 0;

	most = strcmp(getprogname(), "com.apple.WebKit.WebContent") == 0 ? 45 : LINES;
	for (unsigned i = 0; i < sizeof(list) / sizeof(list[0]); i++)
		if (strcmp(getprogname(), list[i].program) == 0)
			all = list[i].words;
	for (char *copy_of = strdup(all), *w; (w = strsep(&copy_of, "|")) && n < 23;)
		words[n++] = w;
	say(0, set && copy ? "its os_log is listened to" : "no os_log_set_hook");
	if (strcmp(getprogname(), "iconservicesagent") == 0)
		icons_store();
	if (!set || !copy)
		return;
	bool settings = strcmp(getprogname(), "Preferences") == 0;
	bool audio = strcmp(getprogname(), "audiomxd") == 0;
	/* (errors and faults only: with 0 the system makes the text of every line every program says, all the time) */
	set(0x10, ^(uint8_t type, void *message) {
		static __thread bool in;
		if (in || (lines >= most && !audio))
			return;
		in = true;
		char *text = copy(message);
		if (text) {
			if (0 && audio && strstr(text, "Could not start vibe") != NULL)     /* (the plug-in's Actuator plays them now) */
				vibe_instead();
			bool want = type >= 0x10 && !settings;
			for (int i = 0; !want && words[i]; i++)
				want = strstr(text, words[i]) != NULL;
			if (want) {
				pthread_mutex_lock(&lock);
				want = lines < most && fresh(text) && lines++ < most;
				pthread_mutex_unlock(&lock);
				if (want)
					say(type, text);
			}
			free(text);
		}
		in = false;
	});
}
