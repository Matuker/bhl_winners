package pl.sztafeta.sztafeta

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build

/**
 * Kanały i powiadomienia aplikacji. Trwałe powiadomienie usługi synchronizacji idzie kanałem
 * „Synchronizacja” (ciche), zdarzenia (komunikaty sztabu, propozycje, zgłoszenia) kanałem „Zdarzenia”,
 * alarmy sztabu kanałem „Alarmy sztabu”. Bez androidx: wystarcza `Notification.Builder` z platformy.
 */
object Notifications {
    /** Identyfikator trwałego powiadomienia usługi; Dart numeruje zdarzenia od 100. */
    const val SYNC_ID = 1

    private const val CHANNEL_SYNC = "sync"
    private const val CHANNEL_EVENTS = "events"
    private const val CHANNEL_ALARMS = "alarms"
    private const val SYNC_TITLE = "SZTAFETA przekazuje komunikaty"
    private const val ALARM_COLOR = 0xFFD32F2F.toInt()

    /** Tworzy kanały (idempotentne). Na Androidzie 13+ zgoda na powiadomienia wymaga istniejącego kanału. */
    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        val sync = NotificationChannel(CHANNEL_SYNC, "Synchronizacja", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Stała informacja, że telefon przekazuje komunikaty w tle"
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
        }
        val events = NotificationChannel(CHANNEL_EVENTS, "Zdarzenia", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Komunikaty sztabu, propozycje dostaw, zmiany zgłoszeń"
        }
        val alarms = NotificationChannel(CHANNEL_ALARMS, "Alarmy sztabu", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Pilne komunikaty sztabu"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600)
        }
        nm.createNotificationChannels(listOf(sync, events, alarms))
    }

    /** Trwałe powiadomienie usługi z treścią [text] (np. „W pobliżu: 2 · Serwer: brak sieci”). */
    fun sync(context: Context, text: String): Notification {
        val b = builder(context, CHANNEL_SYNC)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(SYNC_TITLE)
            .setContentText(text)
            .setContentIntent(openApp(context))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Bez tego Android 12+ pokazuje powiadomienie usługi dopiero po 10 s.
            b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            b.setPriority(Notification.PRIORITY_LOW)
        }
        return b.build()
    }

    /** Czy powiadomienie o zdarzeniu zostanie pokazane (zgoda na Androidzie 13+, powiadomienia włączone). */
    fun canPost(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val nm = context.getSystemService(NotificationManager::class.java) ?: return false
        return nm.areNotificationsEnabled()
    }

    /** Powiadomienie o zdarzeniu; zwraca false, gdy nie wolno go pokazać. Ten sam [id] zastępuje poprzednie. */
    fun post(context: Context, id: Int, title: String, body: String, alarm: Boolean): Boolean {
        if (id == SYNC_ID || !canPost(context)) return false
        val nm = context.getSystemService(NotificationManager::class.java) ?: return false
        ensureChannels(context)
        val b = builder(context, if (alarm) CHANNEL_ALARMS else CHANNEL_EVENTS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(openApp(context))
            .setAutoCancel(true)
            .setShowWhen(true)
            .setWhen(System.currentTimeMillis())
        if (alarm) {
            // Kategoria alarmu: przy „Nie przeszkadzać” przechodzi, jeśli użytkownik dopuszcza alarmy.
            b.setCategory(Notification.CATEGORY_ALARM).setColor(ALARM_COLOR)
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            b.setPriority(if (alarm) Notification.PRIORITY_MAX else Notification.PRIORITY_HIGH)
            @Suppress("DEPRECATION")
            b.setDefaults(Notification.DEFAULT_ALL)
        }
        return try {
            nm.notify(id, b.build())
            true
        } catch (e: SecurityException) {
            false // zgodę cofnięto między sprawdzeniem a wysłaniem
        }
    }

    fun cancel(context: Context, id: Int) {
        if (id == SYNC_ID) return
        context.getSystemService(NotificationManager::class.java)?.cancel(id)
    }

    private fun builder(context: Context, channel: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

    /** Dotknięcie przywraca istniejące zadanie z [MainActivity] (singleTop), bez nowej instancji. */
    private fun openApp(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
}
