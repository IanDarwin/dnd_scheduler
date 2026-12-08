package dev.dndscheduler

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class DndSchedulerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.dndscheduler/methods")
        channel.setMethodCallHandler(this)
        DndEngine.sync(context) // catch up on anything missed while the app was dead
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "hasPermission" -> result.success(DndEngine.hasPolicyAccess(context))

                "requestPermission" -> {
                    openSettings(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                    result.success(null)
                }

                "canScheduleExactAlarms" -> result.success(DndEngine.canScheduleExact(context))

                "requestExactAlarmPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        openSettings(
                            Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                                .setData(Uri.parse("package:${context.packageName}"))
                        )
                    }
                    result.success(null)
                }

                "schedule" -> {
                    @Suppress("UNCHECKED_CAST")
                    val raw = call.argument<List<Map<String, Any>>>("ranges") ?: emptyList()
                    val ranges = raw.map {
                        DndEngine.Range(
                            (it["start"] as Number).toLong(),
                            (it["end"] as Number).toLong()
                        )
                    }
                    val filter = call.argument<Int>("filter") ?: 2
                    DndEngine.setSchedule(context, ranges, filter)
                    result.success(null)
                }

                "getScheduled" -> {
                    val now = System.currentTimeMillis()
                    result.success(
                        DndEngine.loadRanges(context)
                            .filter { it.end > now }
                            .map { mapOf("start" to it.start, "end" to it.end) }
                    )
                }

                "cancelAll" -> {
                    DndEngine.cancelAll(context)
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("DND_ERROR", e.message, null)
        }
    }

    private fun openSettings(intent: Intent) {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
