#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// 原生 JVM 启动桥接（best-effort，需实机调试，详见 README）。
// 通过 dlopen 加载内置 iOS OpenJDK 的 libjvm.dylib，JNI_CreateJavaVM 创建虚拟机，
// 调用 mainClass.main(String[]) 启动游戏。
@interface JVM : NSObject

+ (int)launchWithJreHome:(NSString *)jreHome
               classpath:(NSString *)classpath
               mainClass:(NSString *)mainClass
                    args:(NSArray<NSString *> *)args
              workingDir:(NSString *)workingDir
                maxMemMB:(int)maxMemMB
                minMemMB:(int)minMemMB
             nativesPath:(NSString *)nativesPath
                jvmExtra:(NSArray<NSString *> *)jvmExtra
                     log:(void (^)(NSString *line))log;

@end

NS_ASSUME_NONNULL_END