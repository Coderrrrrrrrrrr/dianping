import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing (android/key.properties + android/keystore/xiaozhong-release.jks, both git-ignored).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// Baidu Map Android AKs per build type (android/baidu.properties, git-ignored).
val baiduProperties = Properties()
val baiduPropertiesFile = rootProject.file("baidu.properties")
if (baiduPropertiesFile.exists()) {
    baiduProperties.load(FileInputStream(baiduPropertiesFile))
}
val baiduAkDebug = baiduProperties.getProperty("debug.ak") ?: ""
val baiduAkRelease = baiduProperties.getProperty("release.ak") ?: ""

android {
    namespace = "com.xiaozhong.xiaozhong_dianping"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.xiaozhong.dianping"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["BAIDU_MAP_AK"] = baiduAkDebug
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = keystoreProperties.getProperty("storeFile")?.let { rootProject.file(it) }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    packaging {
        jniLibs {
            // Baidu's pre-obfuscated liblocSDK8b.so places SHT_DYNAMIC at section index 0;
            // NDK 28 llvm-strip overwrites index 0 with SHT_NULL, causing Android 8 linker
            // to reject it (".dynamic section header was not found") and triggering error 162.
            keepDebugSymbols += setOf(
                "**/liblocSDK8b.so",
                "**/libBaiduMapSDK_*.so",
                "**/libindoor.so",
                "**/libtiny_magic.so",
            )
        }
    }

    buildTypes {
        debug {
            manifestPlaceholders["BAIDU_MAP_AK"] = baiduAkDebug
        }
        release {
            manifestPlaceholders["BAIDU_MAP_AK"] = baiduAkRelease
            signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
