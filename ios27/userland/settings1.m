/*
 * S8+, part of m.dylib, in Settings only: the row about Spotlight's index asks its helper (SpotlightKnowledge, PipelineCompleteness
 * .currentStatus) again and again. On this phone that kept Settings, launchd or the helper busy all the time Settings was open
 * (22-23 Dec 2026: 40-90 % of a core each). After the first answer the row now rests: the two jumps to Clock.sleep before the next
 * question become a return, so that Swift task simply never goes on. In this process's own copy of the two pages; nothing on disk.
 */
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <libkern/OSCacheControl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <sys/sysctl.h>

static void settings_say(const char *s) { (void)sysctlbyname("kern.sweet_say", NULL, NULL, (void *)s, strlen(s)); }

__attribute__((constructor)) static void settings_init(void)
{
	static const struct { uint32_t at, was; } jumps[2] = { { 0xec7e8, 0x140112c3 }, { 0xe9c3c, 0x14011dae } };
	const struct mach_header *mh = NULL;
	char line[160];

	if (strcmp(getprogname(), "Preferences") != 0)
		return;
	for (uint32_t i = 0; i < _dyld_image_count() && mh == NULL; i++)
		if (_dyld_get_image_header(i)->filetype == MH_EXECUTE)
			mh = _dyld_get_image_header(i);
	if (mh == NULL)
		return;
	for (int i = 0; i < 2; i++) {
		uint32_t *p = (uint32_t *)((uintptr_t)mh + jumps[i].at);
		vm_address_t page = (vm_address_t)p & ~(vm_address_t)(vm_page_size - 1);
		if (*p != jumps[i].was) {
			snprintf(line, sizeof(line), "SETTINGS: %#x: found %#x, expected %#x; left alone", jumps[i].at, *p, jumps[i].was);
			settings_say(line);
			continue;
		}
		if (vm_protect(mach_task_self(), page, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS)
			continue;
		*p = 0xd65f03c0;        /* ret */
		kern_return_t kr = vm_protect(mach_task_self(), page, vm_page_size, FALSE, VM_PROT_READ | VM_PROT_EXECUTE);
		sys_icache_invalidate(p, 4);
		snprintf(line, sizeof(line), "SETTINGS: %#x: the Spotlight row asks once (back to r-x: %d)", jumps[i].at, kr);
		settings_say(line);
	}
}
