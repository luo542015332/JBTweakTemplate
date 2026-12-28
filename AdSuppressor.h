#import <Foundation/Foundation.h>

@interface JBAdSuppressor : NSObject

// 扫描目标 App 自身二进制里的广告相关类，动态 hook 其广告判定/广告数据方法
+ (void)install;

@end
