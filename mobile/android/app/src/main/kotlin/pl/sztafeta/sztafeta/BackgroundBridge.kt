package pl.sztafeta.sztafeta

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Kanał `pl.sztafeta/background` (tylko Android; Dart woła go wyłącznie na Androidzie, iOS go nie ma):
 * start i stop usługi synchronizacji w tle, treść jej powiadomienia, powiadomienia o zdarzeniach.
 */
class BackgroundBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> result.success(SyncForegroundService.start(context, call.argument<String>("text").orEmpty()))
            "update" -> {
                SyncForegroundService.update(call.argument<String>("text").orEmpty())
                result.success(null)
            }
            "stop" -> {
                SyncForegroundService.stop(context)
                result.success(null)
            }
            "notify" -> {
                val id = call.argument<Int>("id")
                if (id == null) {
                    result.error("args", "Brak identyfikatora powiadomienia", null)
                    return
                }
                result.success(
                    Notifications.post(
                        context,
                        id,
                        call.argument<String>("title").orEmpty(),
                        call.argument<String>("body").orEmpty(),
                        call.argument<Boolean>("alarm") == true,
                    ),
                )
            }
            "cancel" -> {
                call.argument<Int>("id")?.let { Notifications.cancel(context, it) }
                result.success(null)
            }
            "canNotify" -> result.success(Notifications.canPost(context))
            "isRunning" -> result.success(SyncForegroundService.running)
            else -> result.notImplemented()
        }
    }
}
