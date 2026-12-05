package pl.sztafeta.sztafeta

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.location.LocationManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Most do stanu radia (docs/spec/07-mobile.md, sekcja 8): tryb samolotowy, Bluetooth,
 * usługi lokalizacji. Dart odpytuje `getState`, a system dodatkowo woła `changed`.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var receiver: BroadcastReceiver? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Telefony leżą na stole podczas próby i pokazu: ekran nie ma gasnąć.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pl.sztafeta/radio")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getState" -> result.success(readState())
                "openSettings" -> {
                    openSettings(call.argument<String>("kind") ?: "app")
                    result.success(null)
                }
                "startRelay" -> result.success(startRelay())
                "stopRelay" -> {
                    stopService(Intent(this, RelayService::class.java))
                    result.success(null)
                }
                "isRelayRunning" -> result.success(RelayService.running)
                "getBattery" -> result.success(readBattery())
                else -> result.notImplemented()
            }
        }
        registerStateReceiver()
    }

    private fun startRelay(): Boolean {
        return try {
            val i = Intent(this, RelayService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
            true
        } catch (e: Exception) {
            false
        }
    }

    /** Poziom baterii (0–100) i ładowanie z lepkiego ACTION_BATTERY_CHANGED. */
    private fun readBattery(): Map<String, Any> {
        val i = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val status = i?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL
        val pct = if (level < 0 || scale <= 0) -1 else level * 100 / scale
        return mapOf("percent" to pct, "charging" to charging)
    }

    private fun readState(): Map<String, Any> {
        val airplane = Settings.Global.getInt(contentResolver, Settings.Global.AIRPLANE_MODE_ON, 0) != 0
        val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val bluetooth = btManager?.adapter?.isEnabled == true
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        val location = if (lm == null) false
        else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) lm.isLocationEnabled
        else lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
            lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        return mapOf(
            "airplane" to airplane,
            "bluetooth" to bluetooth,
            "location" to location,
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    private fun registerStateReceiver() {
        if (receiver != null) return
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                channel?.invokeMethod("changed", null)
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_AIRPLANE_MODE_CHANGED)
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(LocationManager.PROVIDERS_CHANGED_ACTION)
        }
        registerReceiver(r, filter)
        receiver = r
    }

    private fun openSettings(kind: String) {
        val intent = when (kind) {
            "bluetooth" -> Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
            "location" -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
            "airplane" -> Intent(Settings.ACTION_AIRPLANE_MODE_SETTINGS)
            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(intent)
        } catch (e: Exception) {
            // brak ekranu ustawień na tym urządzeniu
        }
    }

    override fun onDestroy() {
        receiver?.let {
            try {
                unregisterReceiver(it)
            } catch (e: IllegalArgumentException) {
                // już wyrejestrowany
            }
        }
        receiver = null
        channel = null
        super.onDestroy()
    }
}
