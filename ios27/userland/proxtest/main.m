/*
 * Proximity Test (S8+): shows what iOS gets from the proximity sensor. While it is open it asks for the sensor as a phone call does, so
 * iOS itself switches the screen off while something is near. Nothing is kept or sent.
 */
#import <UIKit/UIKit.h>

@interface ProxView : UIViewController
@end

@implementation ProxView {
	UILabel *_state, *_note;
	unsigned _times;
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	UILabel *title = [UILabel new];
	_state = [UILabel new];
	_note = [UILabel new];
	title.text = @"Proximity Test";
	title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
	_state.font = [UIFont systemFontOfSize:64 weight:UIFontWeightBold];
	_note.font = [UIFont systemFontOfSize:17];
	_note.numberOfLines = 0;
	for (UILabel *l in @[title, _state, _note]) {
		l.textAlignment = NSTextAlignmentCenter;
		l.textColor = UIColor.whiteColor;
	}
	UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[title, _state, _note]];
	all.axis = UILayoutConstraintAxisVertical;
	all.spacing = 24;
	all.translatesAutoresizingMaskIntoConstraints = NO;
	[self.view addSubview:all];
	[NSLayoutConstraint activateConstraints:@[
		[all.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
		[all.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28],
		[all.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28],
	]];
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed) name:UIDeviceProximityStateDidChangeNotification object:nil];
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(begin) name:UIApplicationDidBecomeActiveNotification object:nil];
	[self begin];
}

- (void)begin
{
	UIDevice.currentDevice.proximityMonitoringEnabled = YES;
	[self show];
}

- (void)changed
{
	if (UIDevice.currentDevice.proximityState) {
		_times++;
	}
	[self show];
}

- (void)show
{
	UIDevice *d = UIDevice.currentDevice;
	BOOL near = d.proximityState;

	_state.text = near ? @"NEAR" : @"FAR";
	self.view.backgroundColor = near ? [UIColor colorWithRed:0.70 green:0.16 blue:0.14 alpha:1] : [UIColor colorWithRed:0.10 green:0.32 blue:0.22 alpha:1];
	_note.text = !d.proximityMonitoringEnabled ? @"iOS says that this phone has no proximity sensor." :
	    [NSString stringWithFormat:@"Cover the top edge of the phone, beside the earpiece.\nThe screen should go dark, and come back when you take your hand away.\n\nCovered so far: %u", _times];
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options
{
	self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
	self.window.rootViewController = [ProxView new];
	[self.window makeKeyAndVisible];
	return YES;
}
@end

int main(int argc, char **argv)
{
	@autoreleasepool {
		return UIApplicationMain(argc, argv, nil, @"AppDelegate");
	}
}
