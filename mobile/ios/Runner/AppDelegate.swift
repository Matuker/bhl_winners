import Flutter
import UIKit

/// Cykl życia UIScene (iOS 27 bez niego zamyka aplikację przy starcie): okno tworzy
/// `FlutterSceneDelegate` ze storyboardu sceny (Info.plist), a powstały tam `FlutterViewController`
/// rejestruje wtyczki przez `pluginRegistrant`, czyli przez `register(with:)` poniżej.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterPluginRegistrant {
  private var nearby: NearbyConnectionsBridge?
  private var radio: RadioBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    pluginRegistrant = self
    // Telefony leżą na stole podczas próby i pokazu: ekran nie ma gasnąć.
    application.isIdleTimerDisabled = true
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func register(with registry: FlutterPluginRegistry) {
    GeneratedPluginRegistrant.register(with: registry)
    guard let registrar = registry.registrar(forPlugin: "SztafetaNative") else { return }
    nearby = NearbyConnectionsBridge(messenger: registrar.messenger())
    radio = RadioBridge(messenger: registrar.messenger())
  }
}
