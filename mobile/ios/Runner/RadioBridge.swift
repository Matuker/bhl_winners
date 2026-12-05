import CoreBluetooth
import Flutter
import UIKit

/// Most do stanu radia na iOS (kanał `pl.sztafeta/radio`, odpowiednik MainActivity.kt).
///
/// iOS nie udostępnia stanu trybu samolotowego, a Nearby na iOS nie potrzebuje usług lokalizacji,
/// więc naprawdę odczytujemy tylko Bluetooth. Ustawienia systemowe da się otworzyć tylko na stronie
/// aplikacji, niezależnie od `kind`.
final class RadioBridge: NSObject, CBCentralManagerDelegate {
  private let channel: FlutterMethodChannel
  private var central: CBCentralManager?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "pl.sztafeta/radio", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "getState":
        result(self.readState())
      case "openSettings":
        self.openSettings()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func readState() -> [String: Any] {
    [
      "airplane": false,
      "bluetooth": isBluetoothOn(),
      "location": true,
      "sdkInt": 0,
    ]
  }

  /// Menedżer Bluetooth powstaje dopiero po zgodzie użytkownika: wcześniej sam wywołałby okno zgody
  /// poza ekranem uprawnień. Stan nieznany (np. symulator bez Bluetooth) traktujemy jak włączony,
  /// żeby nie blokować Nearby po Wi-Fi.
  private func isBluetoothOn() -> Bool {
    guard #available(iOS 13.1, *), CBCentralManager.authorization == .allowedAlways else {
      return true
    }
    let manager =
      central
      ?? CBCentralManager(
        delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    central = manager

    return manager.state != .poweredOff
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    channel.invokeMethod("changed", arguments: nil)
  }

  private func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
  }
}
