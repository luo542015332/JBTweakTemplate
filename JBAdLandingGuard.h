#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface JBAdLandingGuard : NSObject

// 判断控件文案是否是广告落地页 CTA（如「点击进入游戏」）
+ (BOOL)isAdCTAView:(UIView *)view;

// 识别到广告落地页 CTA 时，直接把整个落地页关掉
+ (void)handlePossibleAdCTAInView:(UIView *)view;

// 拦截广告跳转（itms-apps / 广告落地页 URL）
+ (BOOL)shouldBlockOpenURL:(NSString *)url;

// 拦截广告落地页的网页加载
+ (BOOL)shouldBlockWebURL:(NSString *)url;

// 扫描并关闭独立的广告窗口（广告 SDK 自建 UIWindow）
+ (void)scanAdWindows;

// 递归扫描视图树，隐藏带广告 CTA 的整块浮层
+ (void)scanForAdOverlays;

// 扫描全屏插播广告（「广告」角标 + 「Ns后可继续上滑观看短剧」倒计时）
+ (void)scanForInterstitialAd;

// 判断视图是否为沉浸式广告浮层（铺满屏幕 + 带「广告/直播中」角标）
+ (BOOL)isImmersiveAdOverlay:(UIView *)view;

@end
