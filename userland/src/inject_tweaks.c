/*
 * libhakios.tweaks.dylib: the tweak loader of this port.
 *
 * A tweak is a dylib that a package manager put in /var/jb/usr/lib/TweakInject, beside a property
 * list of the same name whose Filter says which programs it belongs in. Something has to be inside
 * every program to read that directory and open the tweaks that name it; on a jailbroken phone the
 * jailbreak's own hook does it, and ElleKit ships one (ellekit/libinjector.dylib). That one opens
 * here but loads nothing and says nothing about why, so this is ours, which says what it does.
 *
 * ElleKit is still what does the work a tweak asks for: the tweaks link against
 * /var/jb/usr/lib/libsubstrate.dylib (libhooker, CydiaSubstrate), which is ElleKit's libellekit,
 * and that is the engine that replaces functions and methods. Only the finding and opening is ours.
 *
 * It goes into a program either as the one library the kernel inserts (etc/inject.conf, see
 * src/init.c) or because a library of ours that is already there opens it (src/inject_sb.c does,
 * for SpringBoard). Loading it twice is harmless: the second time does nothing.
 *
 * A Filter says any of:
 *   Bundles       the identifier of the program's main bundle (com.apple.springboard)
 *   Executables   the file name of the program (SpringBoard)
 *   Classes       an Objective-C class the program has
 * and takes the tweak if any of them matches, unless Mode is "Any", where all must. A list with no
 * Filter at all belongs in every program, as it does on a phone.
 *
 * Being the one library of ours in Settings, it also carries what Settings itself needs here
 * (location_services_row below).
 */
#include <CoreFoundation/CoreFoundation.h>
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

/*
 * Both places a package may put a tweak: the one ElleKit uses now, and the one Cydia Substrate used,
 * which is a symbolic link to it on a phone -- but a package unpacked on this machine can leave it a
 * real directory, and some packages still write there. Looking in both costs nothing.
 */
static const char *const tweak_dirs[] = {
	"/var/jb/usr/lib/TweakInject",
	"/var/jb/Library/MobileSubstrate/DynamicLibraries",
};

static void
say(const char *format, ...)
{
	char line[512];
	va_list args;
	int n, fd;

	va_start(args, format);
	n = vsnprintf(line, sizeof(line), format, args);
	va_end(args);
	if (n <= 0) {
		return;
	}
	fd = open("/dev/console", O_WRONLY | O_NOCTTY);
	if (fd >= 0) {
		(void)write(fd, line, (size_t)(n < (int)sizeof(line) ? n : (int)sizeof(line) - 1));
		close(fd);
	}
}

/* The name this program was started as, and its bundle identifier when it has one yet. */
static const char *
executable_name(void)
{
	static char path[1024];
	uint32_t size = sizeof(path);
	char *slash;

	if (_NSGetExecutablePath(path, &size) != 0) {
		return NULL;
	}
	slash = strrchr(path, '/');
	return slash != NULL ? slash + 1 : path;
}

static bool
bundle_identifier(char *out, size_t size)
{
	CFBundleRef bundle = CFBundleGetMainBundle();
	CFStringRef identifier;

	if (bundle == NULL) {
		return false;
	}
	identifier = CFBundleGetIdentifier(bundle);
	return identifier != NULL && CFStringGetCString(identifier, out, (CFIndex)size, kCFStringEncodingUTF8);
}

/* Does this array of strings hold `want`? */
/* Is one of the bundles the array names loaded in this process (as Substrate and ElleKit look: any bundle, not the main one only)? */
static bool
array_has_loaded_bundle(CFArrayRef array, const char *main_identifier)
{
	CFIndex count = array != NULL ? CFArrayGetCount(array) : 0;

	for (CFIndex i = 0; i < count; i++) {
		CFStringRef string = CFArrayGetValueAtIndex(array, i);
		char text[256];

		if (CFGetTypeID(string) != CFStringGetTypeID()) {
			continue;
		}
		if (main_identifier != NULL && CFStringGetCString(string, text, sizeof(text), kCFStringEncodingUTF8) &&
		    strcmp(text, main_identifier) == 0) {
			return true;
		}
		if (CFBundleGetBundleWithIdentifier(string) != NULL) {
			return true;            /* (com.apple.UIKit and the like: the frameworks the program has loaded) */
		}
	}
	return false;
}

static bool
array_has(CFArrayRef array, const char *want)
{
	CFIndex count = array != NULL ? CFArrayGetCount(array) : 0;

	for (CFIndex i = 0; i < count; i++) {
		CFStringRef string = CFArrayGetValueAtIndex(array, i);
		char text[256];

		if (CFGetTypeID(string) == CFStringGetTypeID() &&
		    CFStringGetCString(string, text, sizeof(text), kCFStringEncodingUTF8) && strcmp(text, want) == 0) {
			return true;
		}
	}
	return false;
}

static bool
array_has_class(CFArrayRef array)
{
	CFIndex count = array != NULL ? CFArrayGetCount(array) : 0;

	for (CFIndex i = 0; i < count; i++) {
		CFStringRef string = CFArrayGetValueAtIndex(array, i);
		char text[256];

		if (CFGetTypeID(string) == CFStringGetTypeID() &&
		    CFStringGetCString(string, text, sizeof(text), kCFStringEncodingUTF8) && objc_getClass(text) != NULL) {
			return true;
		}
	}
	return false;
}

static CFArrayRef
filter_array(CFDictionaryRef filter, const char *key)
{
	CFStringRef name = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8);
	CFArrayRef array = NULL;

	if (name != NULL) {
		CFTypeRef value = CFDictionaryGetValue(filter, name);

		if (value != NULL && CFGetTypeID(value) == CFArrayGetTypeID()) {
			array = value;
		}
		CFRelease(name);
	}
	return array;
}

/* Whether the list at `path` names this program. */
static bool
wanted_here(const char *path, const char *name, const char *identifier)
{
	CFDictionaryRef plist, filter;
	CFArrayRef bundles, executables, classes;
	CFStringRef mode_key, filter_key;
	CFDataRef data;
	CFTypeRef mode;
	bool all, hits[3], wanted;
	int fd, used = 0;
	uint8_t buffer[65536];
	ssize_t n;

	fd = open(path, O_RDONLY);
	n = fd >= 0 ? read(fd, buffer, sizeof(buffer)) : -1;
	if (fd >= 0) {
		close(fd);
	}
	if (n <= 0) {
		return false;
	}
	data = CFDataCreate(NULL, buffer, (CFIndex)n);
	if (data == NULL) {
		return false;
	}
	plist = (CFDictionaryRef)CFPropertyListCreateWithData(NULL, data, kCFPropertyListImmutable, NULL, NULL);
	CFRelease(data);
	if (plist == NULL || CFGetTypeID(plist) != CFDictionaryGetTypeID()) {
		if (plist != NULL) {
			CFRelease(plist);
		}
		say("hakios: tweaks: %s is not a property list\n", path);
		return false;
	}
	filter_key = CFSTR("Filter");
	filter = CFDictionaryGetValue(plist, filter_key);
	if (filter == NULL || CFGetTypeID(filter) != CFDictionaryGetTypeID()) {
		CFRelease(plist);                       /* no Filter: it belongs everywhere */
		return true;
	}
	bundles = filter_array(filter, "Bundles");
	executables = filter_array(filter, "Executables");
	classes = filter_array(filter, "Classes");
	hits[0] = bundles != NULL && array_has_loaded_bundle(bundles, identifier);
	hits[1] = executables != NULL && name != NULL && array_has(executables, name);
	hits[2] = classes != NULL && array_has_class(classes);
	/* As Substrate and ElleKit: by default every kind that is given has to match; Mode "Any": one is enough. */
	mode_key = CFSTR("Mode");
	mode = CFDictionaryGetValue(filter, mode_key);
	all = !(mode != NULL && CFGetTypeID(mode) == CFStringGetTypeID() &&
	    CFStringCompare(mode, CFSTR("Any"), 0) == kCFCompareEqualTo);
	used = (bundles != NULL) + (executables != NULL) + (classes != NULL);
	if (used == 0) {
		wanted = true;
	} else if (all) {
		wanted = (bundles == NULL || hits[0]) && (executables == NULL || hits[1]) && (classes == NULL || hits[2]);
	} else {
		wanted = hits[0] || hits[1] || hits[2];
	}
	CFRelease(plist);
	return wanted;
}

static void
load_the_tweaks(void)
{
	char identifier[256];
	const char *name = executable_name();
	const char *who = bundle_identifier(identifier, sizeof(identifier)) ? identifier : NULL;
	int opened = 0, tried = 0;

	for (unsigned d = 0; d < sizeof(tweak_dirs) / sizeof(tweak_dirs[0]); d++) {
		const char *where = tweak_dirs[d];
		struct dirent *entry;
		struct stat st;
		DIR *dir;

		/* the second is usually a link to the first: then it is the same directory, done already */
		if (d > 0 && lstat(where, &st) == 0 && S_ISLNK(st.st_mode)) {
			continue;
		}
		dir = opendir(where);
		if (dir == NULL) {
			continue;                       /* no prefix, or no tweaks in it */
		}
		while ((entry = readdir(dir)) != NULL) {
			char plist[1024], dylib[1024];
			size_t length = strlen(entry->d_name);

			if (length < 7 || strcmp(entry->d_name + length - 6, ".plist") != 0) {
				continue;
			}
			snprintf(plist, sizeof(plist), "%s/%s", where, entry->d_name);
			snprintf(dylib, sizeof(dylib), "%s/%.*s.dylib", where, (int)(length - 6), entry->d_name);
			if (!wanted_here(plist, name, who)) {
				continue;
			}
			tried++;
			if (dlopen(dylib, RTLD_NOW | RTLD_GLOBAL) != NULL) {
				opened++;
				say("hakios: tweaks: %s\n", dylib);
			} else {
				say("hakios: tweaks: %s: %s\n", dylib, dlerror());
			}
		}
		closedir(dir);
	}
	if (tried > 0) {
		say("hakios: tweaks: %s (%s): %d of %d opened\n", name != NULL ? name : "?",
		    who != NULL ? who : "no bundle", opened, tried);
	}
}

/*
 * Settings > Privacy & Security shows "Location Services" only once it has asked every SIM's carrier
 * bundle whether location services are allowed (-[PUIPrivacyController refreshLocationServicesAvailable],
 * PrivacySettingsUI, key LocationServicesAvailable): with no SIM, or no carrier saying otherwise, the answer
 * is yes. It asks CommCenter, which this system does not run, so the question fails ("the connection to
 * service named com.apple.commcenter.coretelephony.xpc was invalidated") and Settings returns without
 * an answer -- and with none, it leaves the row out. When it has no answer after asking, it gets the
 * one it would have had from a phone without a SIM.
 */
extern Boolean MGGetBoolAnswer(CFStringRef key);
extern CFTypeRef MGCopyAnswer(CFStringRef key, CFDictionaryRef options);

static Boolean
my_MGGetBoolAnswer(CFStringRef key)
{
	if (key != NULL && (CFEqual(key, CFSTR("bluetooth")) || CFEqual(key, CFSTR("bluetooth-le")))) {
		return true;
	}
	return MGGetBoolAnswer(key);
}

static CFTypeRef
my_MGCopyAnswer(CFStringRef key, CFDictionaryRef options)
{
	if (key != NULL && (CFEqual(key, CFSTR("bluetooth")) || CFEqual(key, CFSTR("bluetooth-le")))) {
		return CFRetain(kCFBooleanTrue);
	}
	return MGCopyAnswer(key, options);
}

__attribute__((used)) static const struct { const void *replacement, *replacee; } mg_interposers[]
    __attribute__((section("__DATA,__interpose"))) = {
	{ (const void *)my_MGGetBoolAnswer, (const void *)MGGetBoolAnswer },
	{ (const void *)my_MGCopyAnswer, (const void *)MGCopyAnswer },
};

static IMP refresh_location_original;

static void
refresh_location(id self, SEL cmd)
{
	SEL get = sel_registerName("_cachedLocationServicesAvailableValue");
	SEL set = sel_registerName("set_cachedLocationServicesAvailableValue:");

	((void (*)(id, SEL))refresh_location_original)(self, cmd);
	if (((id (*)(id, SEL))objc_msgSend)(self, get) == nil) {
		((void (*)(id, SEL, id))objc_msgSend)(self, set, (id)kCFBooleanTrue);
	}
}

static void
location_services_row(void)
{
	Class privacy;
	Method method;

	/* in the shared cache, and Settings opens it for that pane anyway; opened now, it is hooked before it is used */
	dlopen("/System/Library/PrivateFrameworks/Settings/PrivacySettingsUI.framework/PrivacySettingsUI", RTLD_NOW);
	privacy = objc_getClass("PUIPrivacyController");
	method = privacy != NULL ? class_getInstanceMethod(privacy, sel_registerName("refreshLocationServicesAvailable")) : NULL;
	if (method == NULL || class_getInstanceMethod(privacy, sel_registerName("set_cachedLocationServicesAvailableValue:")) == NULL ||
	    class_getInstanceMethod(privacy, sel_registerName("_cachedLocationServicesAvailableValue")) == NULL) {
		say("hakios: tweaks: no -[PUIPrivacyController refreshLocationServicesAvailable], Location Services left as it is\n");
		return;
	}
	refresh_location_original = method_setImplementation(method, (IMP)refresh_location);
}

static IMP orig_has_cap, orig_cap_bool, orig_cap_ans;

static BOOL
is_bt_cap(id key)
{
	if (key == nil) {
		return NO;
	}
	return CFEqual((CFTypeRef)key, CFSTR("bluetooth")) || CFEqual((CFTypeRef)key, CFSTR("bluetooth-le"));
}

static BOOL
my_has_cap(id self, SEL cmd, id cap)
{
	if (is_bt_cap(cap)) {
		return YES;
	}
	return ((BOOL (*)(id, SEL, id))orig_has_cap)(self, cmd, cap);
}

static BOOL
my_cap_bool(id self, SEL cmd, id cap)
{
	if (is_bt_cap(cap)) {
		return YES;
	}
	return ((BOOL (*)(id, SEL, id))orig_cap_bool)(self, cmd, cap);
}

static id
my_cap_ans(id self, SEL cmd, id cap)
{
	if (is_bt_cap(cap)) {
		return (id)kCFBooleanTrue;
	}
	return ((id (*)(id, SEL, id))orig_cap_ans)(self, cmd, cap);
}

static IMP orig_bt_enabled;

static id
my_bt_enabled(id self, SEL cmd, id spec)
{
	id r = ((id (*)(id, SEL, id))orig_bt_enabled)(self, cmd, spec);
	Class bm = objc_getClass("BluetoothManager");
	id m = bm != Nil ? ((id (*)(Class, SEL))objc_msgSend)(bm, sel_registerName("sharedInstance")) : nil;
	int av = m ? ((BOOL (*)(id, SEL))objc_msgSend)(m, sel_registerName("available")) : -1;
	int en = m ? ((BOOL (*)(id, SEL))objc_msgSend)(m, sel_registerName("enabled")) : -1;
	int pw = m ? ((BOOL (*)(id, SEL))objc_msgSend)(m, sel_registerName("powered")) : -1;
	long st = m ? ((long (*)(id, SEL))objc_msgSend)(m, sel_registerName("bluetoothState")) : -1;
	say("hakios: tweaks: BTSDevicesController bluetoothEnabled -> %d (bm av=%d en=%d pw=%d st=%ld)\n",
	    r ? ((int (*)(id, SEL))objc_msgSend)(r, sel_registerName("intValue")) : -1, av, en, pw, st);
	return r;
}

static void
bluetooth_capability_hook(void)
{
	dlopen("/System/Library/PrivateFrameworks/Preferences.framework/Preferences", RTLD_NOW);
	Class cm = objc_getClass("PSCapabilityManager");
	if (cm == Nil) {
		say("hakios: tweaks: no PSCapabilityManager\n");
		return;
	}
	Method m1 = class_getInstanceMethod(cm, sel_registerName("hasCapability:"));
	Method m2 = class_getInstanceMethod(cm, sel_registerName("capabilityBoolAnswer:"));
	Method m3 = class_getInstanceMethod(cm, sel_registerName("capabilityAnswer:"));
	if (m1 != NULL) {
		orig_has_cap = method_setImplementation(m1, (IMP)my_has_cap);
	}
	if (m2 != NULL) {
		orig_cap_bool = method_setImplementation(m2, (IMP)my_cap_bool);
	}
	if (m3 != NULL) {
		orig_cap_ans = method_setImplementation(m3, (IMP)my_cap_ans);
	}
	say("hakios: tweaks: PSCapabilityManager hooked (has=%d bool=%d ans=%d)\n", m1 != NULL, m2 != NULL, m3 != NULL);
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		Class bts = objc_getClass("BTSDevicesController");
		if (bts != Nil) {
			Method mb = class_getInstanceMethod(bts, sel_registerName("bluetoothEnabled:"));
			if (mb != NULL) {
				orig_bt_enabled = method_setImplementation(mb, (IMP)my_bt_enabled);
				say("hakios: tweaks: hooked BTSDevicesController bluetoothEnabled:\n");
			}
		}
	});
}

__attribute__((constructor))
static void
hakios_tweaks_init(void)
{
	static bool done;

	if (done) {
		return;
	}
	done = true;
	if (executable_name() != NULL && strcmp(executable_name(), "Preferences") == 0) {
		say("hakios: tweaks: Preferences MGGetBoolAnswer(bluetooth)=%d\n", (int)MGGetBoolAnswer(CFSTR("bluetooth")));
		bluetooth_capability_hook();
		location_services_row();
	}
	load_the_tweaks();
}
