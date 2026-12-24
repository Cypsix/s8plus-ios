/* a.dylib, inserted into audiomxd on the S8+: does the HAL load our plug-in, and if not, why? Lines in the kernel's log. */
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>
#define DIR "/System/Library/Audio/Plug-Ins/HAL/HakiosAudio.driver"
static void say(const char *a, const char *b)
{
	char line[310];
	int n = snprintf(line, sizeof(line), "adiag[%d]: %s%s", getpid(), a, b ? b : "");
	(void)sysctlbyname("kern.sweet_say", NULL, NULL, line, (size_t)(n < 309 ? n : 309));
}
static void *look(void *arg)
{
	(void)arg;
	for (int i = 0; i < 6; i++) {
		sleep(15);
		if (dlopen(DIR "/HakiosAudio", RTLD_NOW | RTLD_NOLOAD) != NULL) {
			say("the HAL has loaded the plug-in", NULL);
			return NULL;
		}
	}
	say("the HAL has not loaded the plug-in in 90 s; readable: ", access(DIR "/HakiosAudio", R_OK) == 0 ? "yes" : "NO");
	CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)DIR, strlen(DIR), true);
	CFBundleRef bundle = url ? CFBundleCreate(NULL, url) : NULL;
	if (bundle == NULL) {
		say("CFBundleCreate: NULL", NULL);
	} else {
		CFErrorRef error = NULL;
		char text[260] = "";
		Boolean ok = CFBundlePreflightExecutable(bundle, &error);
		if (!ok && error != NULL) {
			CFStringRef s = CFErrorCopyDescription(error);
			CFStringGetCString(s, text, sizeof(text), kCFStringEncodingUTF8);
		}
		say(ok ? "CFBundlePreflightExecutable: ok" : "CFBundlePreflightExecutable: ", text);
	}
	void *h = dlopen(DIR "/HakiosAudio", RTLD_NOW);
	say(h ? "dlopen: ok" : "dlopen: ", h ? NULL : dlerror());
	return NULL;
}
__attribute__((constructor)) static void start(void)
{
	pthread_t t;
	say("in ", getprogname());
	if (pthread_create(&t, NULL, look, NULL) == 0) {
		pthread_detach(t);
	}
}
