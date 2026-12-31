#import "JVM.h"
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// ---- 最小 JNI ABI 定义（内置 JRE 已剥离头文件，按标准 JNI 函数表索引调用）----
typedef int32_t jint;
typedef uint8_t jboolean;
typedef void *jobject;
typedef jobject jclass;
typedef jobject jstring;
typedef jobject jmethodID;
typedef jobject jobjectArray;
typedef jobject jthrowable;
typedef const void *const *JNIEnv;   // 指向函数表指针
typedef const void *const *JavaVM;

typedef union { jobject l; jint i; } jvalue;

typedef struct { char *optionString; void *extraInfo; } JavaVMOption;
typedef struct {
    jint version;
    jint nOptions;
    jboolean ignoreUnrecognized;
    JavaVMOption *options;
} JavaVMInitArgs;

#define JNI_VERSION_1_8 0x00010008

// 函数表索引（标准 JNINativeInterface 顺序）
enum {
    IDX_FindClass = 6,
    IDX_ExceptionOccurred = 15,
    IDX_ExceptionDescribe = 16,
    IDX_ExceptionClear = 17,
    IDX_DeleteLocalRef = 23,
    IDX_GetStaticMethodID = 113,
    IDX_CallStaticVoidMethodA = 143,
    IDX_NewStringUTF = 167,
    IDX_NewObjectArray = 172,
    IDX_SetObjectArrayElement = 174
};

// 把函数表当作指针数组取第 idx 项（避免对 void* 做算术）
#define FN(e, idx) (((const void *const *)(*(e)))[idx])

static jclass fn_FindClass(JNIEnv e, const char *n) {
    return ((jclass (*)(JNIEnv, const char *))FN(e, IDX_FindClass))(e, n);
}
static jthrowable fn_ExceptionOccurred(JNIEnv e) {
    return ((jthrowable (*)(JNIEnv))FN(e, IDX_ExceptionOccurred))(e);
}
static void fn_ExceptionDescribe(JNIEnv e) {
    ((void (*)(JNIEnv))FN(e, IDX_ExceptionDescribe))(e);
}
static void fn_ExceptionClear(JNIEnv e) {
    ((void (*)(JNIEnv))FN(e, IDX_ExceptionClear))(e);
}
static jmethodID fn_GetStaticMethodID(JNIEnv e, jclass c, const char *n, const char *s) {
    return ((jmethodID (*)(JNIEnv, jclass, const char *, const char *))FN(e, IDX_GetStaticMethodID))(e, c, n, s);
}
static void fn_CallStaticVoidMethodA(JNIEnv e, jclass c, jmethodID m, const jvalue *a) {
    ((void (*)(JNIEnv, jclass, jmethodID, const jvalue *))FN(e, IDX_CallStaticVoidMethodA))(e, c, m, a);
}
static jstring fn_NewStringUTF(JNIEnv e, const char *s) {
    return ((jstring (*)(JNIEnv, const char *))FN(e, IDX_NewStringUTF))(e, s);
}
static jobjectArray fn_NewObjectArray(JNIEnv e, jint n, jclass c, jobject init) {
    return ((jobjectArray (*)(JNIEnv, jint, jclass, jobject))FN(e, IDX_NewObjectArray))(e, n, c, init);
}
static void fn_SetObjectArrayElement(JNIEnv e, jobjectArray a, jint i, jobject v) {
    ((void (*)(JNIEnv, jobjectArray, jint, jobject))FN(e, IDX_SetObjectArrayElement))(e, a, i, v);
}

typedef jint (*JNI_CreateJavaVM_t)(JavaVM **, JNIEnv **, void *);

@implementation JVM

+ (int)launchWithJreHome:(NSString *)jreHome
               classpath:(NSString *)classpath
               mainClass:(NSString *)mainClass
                    args:(NSArray<NSString *> *)args
              workingDir:(NSString *)workingDir
                maxMemMB:(int)maxMemMB
                minMemMB:(int)minMemMB
             nativesPath:(NSString *)nativesPath
                jvmExtra:(NSArray<NSString *> *)jvmExtra
                     log:(void (^)(NSString *))log {
    void (^L)(NSString *) = ^(NSString *s) { if (log) log(s); };

    NSString *libjvm = [jreHome stringByAppendingPathComponent:@"lib/server/libjvm.dylib"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:libjvm]) {
        libjvm = [jreHome stringByAppendingPathComponent:@"lib/jli/libjvm.dylib"];
    }
    L([NSString stringWithFormat:@"dlopen %@", libjvm]);
    void *handle = dlopen(libjvm.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
    if (!handle) {
        L([NSString stringWithFormat:@"dlopen 失败: %s", dlerror()]);
        return 1;
    }
    JNI_CreateJavaVM_t createVM = (JNI_CreateJavaVM_t)dlsym(handle, "JNI_CreateJavaVM");
    if (!createVM) { L(@"找不到 JNI_CreateJavaVM 符号"); return 2; }

    // 环境变量（LWJGL / Caciocavallo AWT 桥，需按实机调试）
    setenv("JAVA_HOME", jreHome.fileSystemRepresentation, 1);
    NSString *Frameworks = [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"Runtime/Frameworks"];
    setenv("LWJGL_LIBRARY_PATH", Frameworks.fileSystemRepresentation, 1);
    setenv("POJAV_NATIVES_DIR", nativesPath.fileSystemRepresentation, 1);

    NSMutableArray<NSString *> *opts = [NSMutableArray array];
    [opts addObject:[NSString stringWithFormat:@"-Xmx%dM", maxMemMB]];
    [opts addObject:[NSString stringWithFormat:@"-Xms%dM", minMemMB]];
    [opts addObject:[NSString stringWithFormat:@"-Djava.home=%@", jreHome]];
    [opts addObject:[NSString stringWithFormat:@"-Djava.class.path=%@", classpath]];
    [opts addObject:[NSString stringWithFormat:@"-Djava.library.path=%@", nativesPath]];
    [opts addObject:[NSString stringWithFormat:@"-Dorg.lwjgl.library.path=%@", Frameworks]];
    [opts addObject:@"-Djava.awt.headless=false"];
    [opts addObject:@"-Dawt.toolkit=net.java.openjdk.cacio.ctc.CTCToolkit"];
    [opts addObject:@"-Djava.awt.graphicsenv=net.java.openjdk.cacio.ctc.CTCGraphicsEnvironment"];
    [opts addObject:@"-Dminecraft.launcher.brand=places"];
    [opts addObject:@"-Dminecraft.launcher.version=1.0"];
    [opts addObjectsFromArray:jvmExtra];

    NSUInteger n = opts.count;
    JavaVMOption *options = (JavaVMOption *)calloc(n, sizeof(JavaVMOption));
    for (NSUInteger i = 0; i < n; i++) {
        options[i].optionString = strdup(opts[i].UTF8String);
    }
    JavaVMInitArgs vmArgs;
    vmArgs.version = JNI_VERSION_1_8;
    vmArgs.nOptions = (jint)n;
    vmArgs.ignoreUnrecognized = 1;
    vmArgs.options = options;

    if (workingDir.length) chdir(workingDir.fileSystemRepresentation);

    JavaVM *vm = NULL;
    JNIEnv env = NULL;
    L(@"正在创建 Java 虚拟机…");
    jint rc = createVM(&vm, &env, &vmArgs);
    for (NSUInteger i = 0; i < n; i++) free(options[i].optionString);
    free(options);
    if (rc != 0 || env == NULL) {
        L([NSString stringWithFormat:@"JNI_CreateJavaVM 失败: %d", rc]);
        return 3;
    }
    L(@"Java 虚拟机已创建");

    NSString *clsName = [mainClass stringByReplacingOccurrencesOfString:@"." withString:@"/"];
    jclass cls = fn_FindClass(env, clsName.UTF8String);
    if (fn_ExceptionOccurred(env)) { fn_ExceptionDescribe(env); fn_ExceptionClear(env); L(@"找不到主类"); return 4; }
    jmethodID mid = fn_GetStaticMethodID(env, cls, "main", "([Ljava/lang/String;)V");
    if (fn_ExceptionOccurred(env) || mid == NULL) { fn_ExceptionDescribe(env); fn_ExceptionClear(env); L(@"找不到 main 方法"); return 5; }

    jclass stringCls = fn_FindClass(env, "java/lang/String");
    jobjectArray arr = fn_NewObjectArray(env, (jint)args.count, stringCls, NULL);
    for (NSUInteger i = 0; i < args.count; i++) {
        jstring s = fn_NewStringUTF(env, args[i].UTF8String);
        fn_SetObjectArrayElement(env, arr, (jint)i, s);
    }
    jvalue v; v.l = arr;
    L([NSString stringWithFormat:@"调用 %@.main …", mainClass]);
    fn_CallStaticVoidMethodA(env, cls, mid, &v);
    if (fn_ExceptionOccurred(env)) {
        fn_ExceptionDescribe(env); fn_ExceptionClear(env);
        L(@"游戏主方法抛出异常");
        return 6;
    }
    L(@"游戏主方法返回");
    return 0;
}

@end