/*
 * S8+: what keeps SpringBoard animating (part of m.dylib, SpringBoard only). The log of 23 December 2026 has the window
 * server drawing 60 frames a second with nothing moving, for minutes, half a core of it. Two looks, 75 s and 150 s after
 * SpringBoard's start: every layer that carries an animation, with whose it is and where, and every display link that is
 * running, with its target. Reads only, on the main thread, a few milliseconds each; nothing after that.
 */
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <objc/runtime.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>

static NSMapTable<CADisplayLink *, NSString *> *links;
static int lines, layers;

static void i_say(NSString *text)
{
	int fd = open("/dev/console", O_WRONLY | O_NOCTTY | O_NONBLOCK);
	if (fd >= 0) {
		dprintf(fd, "IDLE[%d]: %.420s\n", getpid(), text.UTF8String);
		close(fd);
	}
}

static CADisplayLink *(*o_link)(id, SEL, id, SEL);
static CADisplayLink *h_link(id self, SEL sel, id target, SEL action)
{
	CADisplayLink *l = o_link(self, sel, target, action);
	if (l != nil) {
		NSString *who = [NSString stringWithFormat:@"-[%s %s]", target ? object_getClassName(target) : "nil", sel_getName(action)];
		@synchronized (links) {
			[links setObject:who forKey:l];
		}
	}
	return l;
}

static NSString *owner(CALayer *l)
{
	NSMutableString *s = [NSMutableString string];
	int n = 0;
	for (CALayer *p = l; p != nil && n < 5; p = p.superlayer) {
		id d = p.delegate;
		if (d != nil || p == l) {
			[s appendFormat:@"%s%s", n ? " < " : "", d ? object_getClassName(d) : object_getClassName(p)];
			n++;
		}
	}
	return s;
}

static void walk(CALayer *l, BOOL hidden, int depth)
{
	if (depth > 80 || ++layers > 6000)
		return;
	hidden = hidden || l.hidden || l.opacity < 0.01f;
	for (NSString *k in l.animationKeys) {
		CAAnimation *a = [l animationForKey:k];
		if (lines++ < 40)
			i_say([NSString stringWithFormat:@"animation \"%@\" %s%@ duration %.2f repeats %g%s, layer %.0fx%.0f: %@", k, object_getClassName(a),
			    [a isKindOfClass:CAPropertyAnimation.class] ? [NSString stringWithFormat:@"(%@)", ((CAPropertyAnimation *)a).keyPath] : @"",
			    a.duration, a.repeatCount, hidden ? ", HIDDEN" : "", l.bounds.size.width, l.bounds.size.height, owner(l)]);
	}
	for (CALayer *c in [l.sublayers copy])
		walk(c, hidden, depth + 1);
}

static void look(void)
{
	double from = CACurrentMediaTime();
	int windows = 0, running = 0;
	lines = layers = 0;
	@try {
		for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
			if ([scene isKindOfClass:UIWindowScene.class])
				for (UIWindow *w in ((UIWindowScene *)scene).windows) {
					windows++;
					walk(w.layer, w.hidden, 0);
				}
		NSMutableArray *on = [NSMutableArray array];
		@synchronized (links) {
			for (CADisplayLink *l in links)
				if (!l.paused)
					[on addObject:[links objectForKey:l] ?: @"?"];
		}
		for (NSString *who in on)
			if (running++ < 20)
				i_say([NSString stringWithFormat:@"display link running: %@", who]);
	} @catch (NSException *e) {
		i_say([NSString stringWithFormat:@"the look stopped: %@", e.reason]);
	}
	i_say([NSString stringWithFormat:@"%d windows, %d layers, %d animations, %d display links running; looked in %.1f ms", windows, layers, lines,
	    running, (CACurrentMediaTime() - from) * 1e3]);
}

__attribute__((constructor)) static void i_start(void)
{
	if (strcmp(getprogname(), "SpringBoard") != 0)
		return;
	links = [NSMapTable weakToStrongObjectsMapTable];
	Method m = class_getClassMethod(CADisplayLink.class, @selector(displayLinkWithTarget:selector:));
	if (m != NULL)
		o_link = (CADisplayLink *(*)(id, SEL, id, SEL))method_setImplementation(m, (IMP)h_link);
	for (int i = 1; i <= 2; i++)
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 75 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ look(); });
}
