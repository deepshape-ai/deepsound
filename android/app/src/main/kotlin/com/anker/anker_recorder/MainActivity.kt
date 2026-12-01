package com.anker.anker_recorder

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.anker.anker_recorder/background_sync",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        val title = call.argument<String>("title")
                        val text = call.argument<String>("text")
                        RecordingSyncService.start(applicationContext, title, text)
                        result.success(null)
                    }
                    "update" -> {
                        val title = call.argument<String>("title") ?: "deepsound · 录音豆已连接"
                        val text = call.argument<String>("text") ?: "后台保活中 · 保持蓝牙连接与录音同步"
                        RecordingSyncService.update(applicationContext, title, text)
                        result.success(null)
                    }
                    "isRunning" -> {
                        result.success(RecordingSyncService.isRunning)
                    }
                    "stop" -> {
                        RecordingSyncService.stop(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error(
                    "background_sync_error",
                    error.message ?: "Background sync service failed",
                    null,
                )
            }
        }
    }
}
