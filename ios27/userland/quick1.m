/*
 * S8+: the lock screen's two round buttons answer a tap (part of m.dylib, SpringBoard only). iOS 27 fires them from a
 * "click": a held press the phone feels through its own touch hardware, which this phone does not have. Here a short tap
 * (or a press of any length up to 3 s) on one of them does what the click does: CSQuickActionsViewController's
 * fireActionForButton:. The flashlight's is looked at afterwards: if iOS's own way did not reach the lamp, the lamp is
 * switched directly. Every tap says in the log where the touch went.
 */
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>

unsigned torch_writes(void);
int torch_flip(void);
BOOL torch_known(void);

static NSHashTable<UIView *> *buttons;
static __weak UIView *pressed;
static CGPoint at;
static double since, fired;
static int said;

static void q_say(NSString *text)
{
	char line[400];
	if (said++ > 60)
		return;
	int n = snprintf(line, sizeof(line), "QUICK[%d]: %s", getpid(), text.UTF8String);
	(void)sysctlbyname("kern.sweet_say", NULL, NULL, line, (size_t)(n < 399 ? n : 399));
}

static double up(void) { return NSProcessInfo.processInfo.systemUptime; }

static id (*was_init)(id, SEL, id, id);
static id my_init(id self, SEL cmd, id action, id map)
{
	id made = was_init(self, cmd, action, map);

	if (made) {
		[buttons addObject:made];
		q_say([NSString stringWithFormat:@"a button for %@", NSStringFromClass([action class])]);
	}
	return made;
}

static void (*was_fire)(id, SEL, id);
static void my_fire(id self, SEL cmd, id button)
{
	fired = up();
	was_fire(self, cmd, button);
}

static double my_timeout(__unused id self, __unused SEL cmd) { return 30; }     /* a slow frame is not a press held too long */

static UIView *button_at(CGPoint inWindow, UIWindow *window)
{
	for (UIView *b in buttons.allObjects) {
		if (b.window != window || b.hidden || CGRectIsEmpty(b.bounds))
			continue;
		CGPoint p = [b convertPoint:inWindow fromView:nil];
		if (!CGRectContainsPoint(CGRectInset(b.bounds, -14, -14), p))
			continue;
		BOOL seen = YES;
		for (UIView *v = b; v; v = v.superview)
			if (v.hidden || v.alpha < 0.05)
				seen = NO;
		if (seen)
			return b;
	}
	return nil;
}

static void press(UIView *button)
{
	Class views = objc_getClass("CSQuickActionsView");
	UIView *v = button.superview;
	id action = [button respondsToSelector:@selector(action)] ? ((id (*)(id, SEL))objc_msgSend)(button, @selector(action)) : nil;
	BOOL flash = [NSStringFromClass([action class]) containsString:@"Flashlight"];

	while (v && ![v isKindOfClass:views])
		v = v.superview;
	id owner = v ? ((id (*)(id, SEL))objc_msgSend)(v, @selector(delegate)) : nil;
	SEL begin = sel_registerName("touchBeganForButton:"), fire = sel_registerName("fireActionForButton:"), end = sel_registerName("touchEndedForButton:");
	unsigned before = torch_writes();

	q_say([NSString stringWithFormat:@"a tap on %@ (enabled %d), to %@", NSStringFromClass([action class]),
	    [button isKindOfClass:UIControl.class] ? ((UIControl *)button).enabled : -1, NSStringFromClass([owner class])]);
	@try {
		if ([owner respondsToSelector:fire]) {
			if ([owner respondsToSelector:begin])
				((void (*)(id, SEL, id))objc_msgSend)(owner, begin, button);
			((void (*)(id, SEL, id))objc_msgSend)(owner, fire, button);
			if ([owner respondsToSelector:end])
				((void (*)(id, SEL, id))objc_msgSend)(owner, end, button);
		}
	} @catch (NSException *e) {
		q_say([NSString stringWithFormat:@"iOS's own way: %@", e.reason]);
	}
	[[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
	if (!flash)
		return;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
		/* (iOS has its flashlight: it does the switching, however late a busy phone gets to it) */
		if (torch_writes() != before || torch_known())
			return;
		int on = torch_flip();
		q_say([NSString stringWithFormat:@"the lamp switched directly: %d", on]);
		if (on >= 0 && [button respondsToSelector:@selector(setSelected:)])
			[(UIControl *)button setSelected:on];
	});
}

static void (*was_send)(id, SEL, UIEvent *);
static void my_send(UIWindow *self, SEL cmd, UIEvent *event)
{
	if (event.type == UIEventTypeTouches && buttons.count) {
		NSSet<UITouch *> *touches = event.allTouches;
		UITouch *t = touches.anyObject;

		if (touches.count != 1) {
			pressed = nil;
		} else if (t.phase == UITouchPhaseBegan && t.window == self) {
			at = [t locationInView:nil];
			since = up();
			pressed = button_at(at, self);
			if (pressed)
				q_say([NSString stringWithFormat:@"a finger at %.0f,%.0f in %@ on %@", at.x, at.y,
				    NSStringFromClass(self.class), NSStringFromClass(t.view.class)]);
		} else if (t.phase == UITouchPhaseMoved && pressed) {
			CGPoint p = [t locationInView:nil];
			if (hypot(p.x - at.x, p.y - at.y) > 26)
				pressed = nil;
		} else if (t.phase == UITouchPhaseEnded && pressed && t.window == self) {
			UIView *button = pressed;
			double from = since;

			pressed = nil;
			if (up() - from < 3) {
				/* iOS's own click first, if there was one */
				dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
					if (fired < from)
						press(button);
					else
						q_say(@"iOS fired it by itself");
				});
			}
		} else if (t.phase == UITouchPhaseCancelled) {
			/* a gesture above took it (the notification list's): still a tap if the finger stayed */
			UIView *button = pressed;
			double from = since;
			pressed = nil;
			if (button && up() - from < 0.8) {
				q_say(@"the touch was taken by a gesture");
				dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
					if (fired < from)
						press(button);
				});
			}
		}
	}
	was_send(self, cmd, event);
}

static BOOL q_hook(const char *cls, const char *sel, IMP mine, IMP *was)
{
	Method m = class_getInstanceMethod(objc_getClass(cls), sel_registerName(sel));

	if (!m) {
		q_say([NSString stringWithFormat:@"no -[%s %s]", cls, sel]);
		return NO;
	}
	IMP old = method_setImplementation(m, mine);
	if (was)
		*was = old;
	return YES;
}

void quick_hooks(void)
{
	buttons = [NSHashTable weakObjectsHashTable];
	if (!q_hook("CSQuickActionsButton", "initWithAction:luminanceMap:", (IMP)my_init, (IMP *)&was_init))
		return;
	(void)q_hook("CSQuickActionsViewController", "fireActionForButton:", (IMP)my_fire, (IMP *)&was_fire);
	(void)q_hook("CSQuickActionsViewController", "_actionTimeoutDuration", (IMP)my_timeout, NULL);
	(void)q_hook("UIWindow", "sendEvent:", (IMP)my_send, (IMP *)&was_send);
	q_say(@"the lock screen's buttons answer a tap");
}
