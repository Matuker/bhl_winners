package pl.sztafeta.sztafeta

import android.Manifest
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import java.lang.ref.WeakReference

/**
 * Usługa pierwszoplanowa synchronizacji w tle. Sama niczego nie synchronizuje: utrzymuje proces
 * (a z nim silnik Fluttera, mesh Nearby i kontakt z serwerem) przy życiu, gdy aplikacja jest w tle
 * albo ekran jest wygaszony. Typ `connectedDevice` (Nearby po Bluetooth/Wi-Fi; `dataSync` ma limit
 * 6 h na Androidzie 15+), a przy nadanej lokalizacji także `location` — bez niego aplikacja w tle traci
 * dostęp do lokalizacji „podczas używania” (GPS kierowcy, wykrywanie urządzeń).
 * Częściowa blokada uśpienia (z limitem, odświeżana przez Dart) nie daje procesorowi zasnąć.
 * Usunięcie aplikacji z ostatnich zadań zatrzymuje usługę (`stopWithTask`), a zamknięcie
 * [MainActivity] — razem z silnikiem Fluttera — też ją zatrzymuje.
 */
class SyncForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var shownText: String? = null

    /**
     * Usługa jest na pierwszym planie, więc trwałe powiadomienie należy do niej. Poza tym stanem
     * [refresh] nic nie publikuje: powiadomienie wysłane przez usługę, która nie weszła na pierwszy
     * plan albo właśnie się zatrzymuje, zostałoby w szufladzie na stałe (jest `ongoing`).
     */
    private var foreground = false

    override fun onCreate() {
        super.onCreate()
        current = WeakReference(this)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Notifications.ensureChannels(this)
        val text = lastText
        if (!enterForeground(text)) {
            foreground = false
            stopSelf()
            return START_NOT_STICKY
        }
        foreground = true
        shownText = text
        holdWakeLock()
        // Bez kodu Dart usługa nie ma sensu: system nie ma jej wznawiać sam.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        foreground = false
        if (current?.get() === this) current = null
        releaseWakeLock()
        super.onDestroy()
    }

    private fun enterForeground(text: String): Boolean {
        val notification = Notifications.sync(this, text)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return try {
                startForeground(Notifications.SYNC_ID, notification)
                true
            } catch (e: RuntimeException) {
                Log.w(TAG, "Nie udało się uruchomić usługi pierwszoplanowej", e)
                false
            }
        }
        val device = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
        val attempts = if (hasLocationPermission()) {
            intArrayOf(device or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION, device)
        } else {
            intArrayOf(device)
        }
        for (type in attempts) {
            try {
                startForeground(Notifications.SYNC_ID, notification, type)
                return true
            } catch (e: SecurityException) {
                // Android 14+: brak uprawnienia wymaganego przez typ; próbujemy węższego typu.
                Log.w(TAG, "startForeground(typ $type) odrzucone: ${e.message}")
            } catch (e: IllegalStateException) {
                // ForegroundServiceStartNotAllowedException (Android 12+): aplikacja nie jest na pierwszym planie.
                Log.w(TAG, "Start usługi pierwszoplanowej niedozwolony: ${e.message}")
                return false
            }
        }
        return false
    }

    private fun hasLocationPermission(): Boolean =
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    /** Bierze albo przedłuża blokadę uśpienia o [WAKE_LOCK_LIMIT_MS]. */
    private fun holdWakeLock() {
        val lock = wakeLock ?: run {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG).apply {
                setReferenceCounted(false)
                wakeLock = this
            }
        }
        lock.acquire(WAKE_LOCK_LIMIT_MS)
    }

    private fun releaseWakeLock() {
        val lock = wakeLock ?: return
        wakeLock = null
        if (lock.isHeld) lock.release()
    }

    /** Nowa treść powiadomienia (tylko przy zmianie) i przedłużenie blokady uśpienia. */
    private fun refresh() {
        if (!foreground) return
        holdWakeLock()
        val text = lastText
        if (text == shownText) return
        shownText = text
        getSystemService(NotificationManager::class.java)?.notify(Notifications.SYNC_ID, Notifications.sync(this, text))
    }

    companion object {
        private const val TAG = "SztafetaSync"
        private const val WAKE_LOCK_TAG = "sztafeta:sync"

        /** Dart odświeża blokadę co 10 min; gdy silnik Fluttera przestanie to robić, blokada wygaśnie sama. */
        private const val WAKE_LOCK_LIMIT_MS = 30 * 60 * 1000L

        @Volatile
        private var lastText: String = "Uruchamianie…"

        @Volatile
        private var current: WeakReference<SyncForegroundService>? = null

        /**
         * Prosi system o start usługi (tylko z aplikacji na pierwszym planie). Zwraca false, gdy system
         * odmówił; aplikacja działa wtedy dalej, tylko bez usługi.
         */
        fun start(context: Context, text: String): Boolean {
            if (text.isNotEmpty()) lastText = text
            val intent = Intent(context, SyncForegroundService::class.java)
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (e: IllegalStateException) {
                // ForegroundServiceStartNotAllowedException dziedziczy po IllegalStateException.
                Log.w(TAG, "System nie pozwolił uruchomić usługi", e)
                false
            } catch (e: SecurityException) {
                Log.w(TAG, "Brak uprawnień do uruchomienia usługi", e)
                false
            }
        }

        /** Nowa treść trwałego powiadomienia; przy okazji przedłuża blokadę uśpienia. */
        fun update(text: String) {
            if (text.isNotEmpty()) lastText = text
            current?.get()?.refresh()
        }

        /** Czy usługa działa (wiersz „Praca w tle” na ekranie Łączność). */
        val running: Boolean
            get() = current?.get() != null

        fun stop(context: Context) {
            context.stopService(Intent(context, SyncForegroundService::class.java))
        }
    }
}
