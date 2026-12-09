package com.xiaozhong.xiaozhong_dianping

import android.app.Application
import android.content.Context
import android.util.Log
import com.baidu.mapapi.base.BmfMapApplication

/**
 * Initialises the Baidu Map SDK before any map view is created.
 * The SDK refuses to load tiles (and crashes on JNI init) unless
 * `setAgreePrivacy(true)` + `initialize()` ran in Application.onCreate.
 * The SDK classes live in the plugin modules' private classpath, so they are called reflectively.
 */
class XzApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        BmfMapApplication.mContext = applicationContext // used by the Flutter plugin's channel methods
        try {
            val sdk = Class.forName("com.baidu.mapapi.SDKInitializer")
            sdk.getMethod("setAgreePrivacy", Context::class.java, Boolean::class.javaPrimitiveType).invoke(null, this, true)
            sdk.getMethod("initialize", Context::class.java).invoke(null, this)
            Log.i("XzApplication", "Baidu Map SDK initialised")
        } catch (e: Exception) {
            Log.e("XzApplication", "Baidu Map SDK init failed", e)
        }
    }
}
