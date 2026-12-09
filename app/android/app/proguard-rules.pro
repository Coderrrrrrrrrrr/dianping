# XiaoZhong DianPing - R8/ProGuard rules (release builds run with minify + resource shrinking by Flutter)

# --- Baidu Map SDK: its native code looks up Java classes through JNI by name, so nothing in
#     these packages may be renamed or stripped (otherwise: ClassNotFoundException ParcelItem).
-keep class com.baidu.** { *; }
-keep class vi.com.** { *; }
-keep class com.baidu.mapapi.** { *; }
-keep class com.baidu.mapsdkplatform.** { *; }
-keep class com.baidu.platform.** { *; }
-keep class com.baidu.flutter.** { *; }
-keep class com.baidu.flutter_bmfmap.** { *; }
-dontwarn com.baidu.**
-dontwarn vi.com.**

# --- our Application class (manifest-referenced; kept explicitly for safety)
-keep class com.xiaozhong.xiaozhong_dianping.XzApplication { *; }

# --- native methods used by the map SDK
-keepclasseswithmembernames class * {
    native <methods>;
}

# --- keep line numbers for readable crash traces
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
