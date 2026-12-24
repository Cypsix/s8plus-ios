/*
 * pill1 (part of m.dylib, SpringBoard only): the "Silent Mode / On" pill that drops down.
 * -[SBRingerPillView initWithActivatedForPreviewing:] asks for UIFontTextStyleFootnote, semibold, at the default text size: 13 points,
 * in a pill 50 points high. On the S8+ the text came out too large (24 December 2026). The four labels are held to that size here,
 * and what they had is written to the log: the font, the text, the frames and the scale of the views above.
 */
#import <UIKit/UIKit.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <sys/sysctl.h>
#include <unistd.h>

#define PILL_POINTS 13.0

static void p_say(NSString *text)
{
	char line[300];
	int n = snprintf(line, sizeof(line), "SBPILL[%d]: %s", getpid(), text.UTF8String);
	(void)sysctlbyname("kern.sweet_say", NULL, NULL, line, (size_t)(n < 299 ? n : 299));
}

static UILabel *label_of(id pill, const char *name)
{
	SEL sel = sel_registerName(name);
	if (![pill respondsToSelector:sel])
		return nil;
	id l = ((id (*)(id, SEL))objc_msgSend)(pill, sel);
	return [l isKindOfClass:[UILabel class]] ? l : nil;
}

static const char *const names[] = { "ringerLabel", "silentModeLabel", "onLabel", "offLabel" };
static id (*was_init)(id, SEL, BOOL);
static void (*was_layout)(id, SEL);
static void (*was_limited)(id, SEL, BOOL);

/* the labels at their proper size; says once per pill what they had */
static BOOL hold(id pill, BOOL say)
{
	BOOL changed = NO;

	for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
		UILabel *l = label_of(pill, names[i]);
		if (!l)
			continue;
		CGFloat had = l.font.pointSize;
		if (say)
			p_say([NSString stringWithFormat:@"%s \"%@\" font %@ %.1f, needs %.0fx%.0f", names[i], l.text,
			    l.font.fontName, had, l.intrinsicContentSize.width, l.intrinsicContentSize.height]);
		if (had < PILL_POINTS - 0.5 || had > PILL_POINTS + 0.5) {
			l.font = [UIFont systemFontOfSize:PILL_POINTS weight:UIFontWeightSemibold];
			changed = YES;
		}
	}
	return changed;
}

static id my_init(id self, SEL cmd, BOOL preview)
{
	static int said;

	self = was_init(self, cmd, preview);
	if (self && hold(self, said++ < 4))
		p_say(@"the labels are set to 13 points");
	return self;
}

static void my_layout(UIView *self, SEL cmd)
{
	static int said;

	(void)hold(self, NO);
	was_layout(self, cmd);
	if (said++ < 12) {
		CGRect f = self.frame, w = [self convertRect:self.bounds toView:nil];
		p_say([NSString stringWithFormat:@"pill %.0f,%.0f %.0fx%.0f, in its window %.0f,%.0f %.0fx%.0f (%@), display scale %.2f",
		    f.origin.x, f.origin.y, f.size.width, f.size.height, w.origin.x, w.origin.y, w.size.width, w.size.height,
		    NSStringFromClass([self.window class]), self.traitCollection.displayScale]);
		for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
			UILabel *l = label_of(self, names[i]);
			if (l && l.alpha > 0)
				p_say([NSString stringWithFormat:@"  shown: %s %.0f,%.0f %.0fx%.0f, layer scale %.2f, font %.1f", names[i],
				    l.frame.origin.x, l.frame.origin.y, l.frame.size.width, l.frame.size.height,
				    l.layer.contentsScale, l.font.pointSize]);
		}
	}
}

/* the other form of it, for phones with a Dynamic Island: only told, to know that it is this one */
static void my_limited(id self, SEL cmd, BOOL limited)
{
	p_say([NSString stringWithFormat:@"the Dynamic Island's form is used, limited size: %s", limited ? "yes" : "no"]);
	was_limited(self, cmd, limited);
}

static BOOL p_hook(const char *cls, const char *sel, IMP mine, IMP *was)
{
	Method m = class_getInstanceMethod(objc_getClass(cls), sel_registerName(sel));

	if (!m) {
		p_say([NSString stringWithFormat:@"no -[%s %s]", cls, sel]);
		return NO;
	}
	*was = method_getImplementation(m);     /* before the change: a call from another thread may come at once */
	method_setImplementation(m, mine);
	return YES;
}

void pill_hooks(void)
{
	(void)p_hook("SBRingerPillView", "initWithActivatedForPreviewing:", (IMP)my_init, (IMP *)&was_init);
	(void)p_hook("SBRingerPillView", "layoutSubviews", (IMP)my_layout, (IMP *)&was_layout);
	(void)p_hook("SBRingerAlertElement", "setDisplayedWithLimitedSize:", (IMP)my_limited, (IMP *)&was_limited);
	p_say(@"the silent mode pill is held to 13 points");
}
