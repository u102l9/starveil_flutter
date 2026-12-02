package com.qxys.fs

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 手机端保留的原生能力桥（投屏 DLNA / 激励视频）。
 *
 * 这两个能力在 Flutter 生态没有现成插件，保留方式是把原 Kotlin 工程里
 * feature/cast 与 ads/TradPlus 模块接进下面的 when 分支即可：
 *   "cast"       -> CastSessionService / CastActionReceiver
 *   "rewardedAd" -> TradPlusAdProvider / AdRewardHost
 * 桌面端不编译本文件，Capabilities 里对应开关自动为 false，UI 也不显示入口。
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cast" -> result.success(false)       // TODO 接原 Cast 模块
                    "rewardedAd" -> result.success(false) // TODO 接原 TradPlus 模块
                    else -> result.notImplemented()
                }
            }
    }

    companion object {
        private const val CHANNEL = "com.qxys.fs/native"
    }
}
