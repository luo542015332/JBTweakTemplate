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

@end
