import Flutter
import Foundation
import NearbyConnections

/// Kanał `nearby_connections` na iOS (docs/spec/07-mobile.md, sekcja 4).
///
/// Wtyczka Dart `nearby_connections` 4.3.0 ma tylko część androidową. Ta klasa mówi tym samym
/// protokołem metod i zdarzeń co jej `NearbyConnectionsPlugin.java`, ale na bibliotece Google
/// Nearby Connections dla iOS, więc `NearbyTransport` w Darcie działa bez zmian i łączy się
/// z telefonami z Androidem.
///
/// Biblioteka iOS sama prowadzi połączenie aż do akceptacji; decyzję oddajemy Dartowi w dwóch
/// miejscach: połączenie przychodzące w `AdvertiserDelegate`, wychodzące przy kodzie
/// weryfikacyjnym w `ConnectionManagerDelegate`. Wywołania zwrotne biblioteki przychodzą na
/// głównym wątku (domyślna kolejka `ConnectionManager`).
final class NearbyConnectionsBridge: NSObject, FlutterStreamHandler {
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?

  private var manager: ConnectionManager?
  private var advertiser: Advertiser?
  private var discoverer: Discoverer?

  /// endpointId -> nazwa z rozgłoszenia (Dart potrzebuje jej przy połączeniu wychodzącym).
  private var names: [EndpointID: String] = [:]
  /// endpointId -> połączenie przyszło do nas (zdarzenia `ad.*`) albo wyszło od nas (`dis.*`).
  private var incoming: [EndpointID: Bool] = [:]
  /// Połączenia czekające na `acceptConnection` / `rejectConnection` z Darta.
  private var decisions: [EndpointID: (Bool) -> Void] = [:]
  /// Przychodzące połączenia przyjęte już przez Darta: ich kod weryfikacyjny akceptujemy sami.
  private var acceptedIncoming: Set<EndpointID> = []

  init(messenger: FlutterBinaryMessenger) {
    methods = FlutterMethodChannel(name: "nearby_connections", binaryMessenger: messenger)
    events = FlutterEventChannel(name: "nearby_connections/events", binaryMessenger: messenger)
    super.init()
    methods.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      self.handle(call, result)
    }
    events.setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  // MARK: - Metody z Darta

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let endpointId = args["endpointId"] as? String
    let nickName = Data((args["userNickName"] as? String ?? "").utf8)

    switch call.method {
    case "startAdvertising":
      let reply = Reply(result)
      advertiser(for: manager(for: args)).startAdvertising(using: nickName) { error in
        reply.finish(error: error, success: true)
      }

    case "stopAdvertising":
      guard let advertiser else { return result(nil) }
      let reply = Reply(result, timeout: 5, fallback: nil)
      advertiser.stopAdvertising { _ in reply.finish(nil) }

    case "startDiscovery":
      let reply = Reply(result)
      discoverer(for: manager(for: args)).startDiscovery { error in
        reply.finish(error: error, success: true)
      }

    case "stopDiscovery":
      guard let discoverer else { return result(nil) }
      let reply = Reply(result, timeout: 5, fallback: nil)
      discoverer.stopDiscovery { _ in reply.finish(nil) }

    case "requestConnection":
      guard let endpointId, let manager else { return result(statusError(.outOfOrderApiCall)) }
      incoming[endpointId] = false
      let reply = Reply(result)
      discoverer(for: manager).requestConnection(to: endpointId, using: nickName) { error in
        reply.finish(error: error, success: true)
      }

    case "acceptConnection", "rejectConnection":
      guard let endpointId, let decide = decisions.removeValue(forKey: endpointId) else {
        return result(statusError(.endpointUnknown))
      }
      let accept = call.method == "acceptConnection"
      // Przed decide(): biblioteka od razu pyta o kod weryfikacyjny przychodzącego połączenia.
      if accept && incoming[endpointId] == true { acceptedIncoming.insert(endpointId) }
      decide(accept)
      result(true)

    case "disconnectFromEndpoint":
      if let endpointId { manager?.disconnect(from: endpointId) }
      result(nil)

    case "stopAllEndpoints":
      for id in incoming.keys { manager?.disconnect(from: id) }
      result(nil)

    case "sendPayload":
      guard let endpointId, let manager, let bytes = args["bytes"] as? FlutterStandardTypedData
      else { return result(statusError(.notConnectedToEndpoint)) }
      // Jak na Androidzie: odpowiedź od razu, błąd wysyłki tylko w logu.
      _ = manager.send(bytes.data, to: [endpointId]) { error in
        if let error { NSLog("nearby_connections: wysyłka do %@ nieudana: %@", endpointId, "\(error)") }
      }
      result(true)

    default:
      // Pliki i strumienie (sendFilePayload, cancelPayload, copyFileAndDeleteOriginal) nie są używane.
      result(FlutterMethodNotImplemented)
    }
  }

  /// Jeden `ConnectionManager` na usługę i strategię; Dart podaje te same przy rozgłaszaniu i wykrywaniu.
  private func manager(for args: [String: Any]) -> ConnectionManager {
    let given = args["serviceId"] as? String ?? ""
    let serviceId = given.isEmpty ? "com.pkmnapps.nearby_connections" : given
    let strategy = Self.strategy(args["strategy"] as? Int ?? 0)
    if let manager, manager.serviceID == serviceId, manager.strategy == strategy { return manager }

    let created = ConnectionManager(serviceID: serviceId, strategy: strategy)
    created.delegate = self
    manager = created
    advertiser = nil
    discoverer = nil

    return created
  }

  private func advertiser(for manager: ConnectionManager) -> Advertiser {
    if let advertiser { return advertiser }
    let created = Advertiser(connectionManager: manager)
    created.delegate = self
    advertiser = created

    return created
  }

  private func discoverer(for manager: ConnectionManager) -> Discoverer {
    if let discoverer { return discoverer }
    let created = Discoverer(connectionManager: manager)
    created.delegate = self
    discoverer = created

    return created
  }

  /// Indeksy enuma `Strategy` z Darta: P2P_CLUSTER, P2P_STAR, P2P_POINT_TO_POINT.
  private static func strategy(_ index: Int) -> Strategy {
    switch index {
    case 1: return .star
    case 2: return .pointToPoint
    default: return .cluster
    }
  }

  // MARK: - Zdarzenia do Darta

  private func emit(_ method: String, _ endpointId: EndpointID, _ args: [String: Any] = [:]) {
    var event = args
    event["method"] = method
    event["endpointId"] = endpointId
    sink?(event)
  }

  private func forget(_ endpointId: EndpointID) {
    incoming.removeValue(forKey: endpointId)
    decisions.removeValue(forKey: endpointId)
    acceptedIncoming.remove(endpointId)
  }
}

// MARK: - Delegaci biblioteki

extension NearbyConnectionsBridge: AdvertiserDelegate {
  func advertiser(
    _ advertiser: Advertiser, didReceiveConnectionRequestFrom endpointID: EndpointID,
    with context: Data, connectionRequestHandler: @escaping (Bool) -> Void
  ) {
    let name = String(decoding: context, as: UTF8.self)
    names[endpointID] = name
    incoming[endpointID] = true
    acceptedIncoming.remove(endpointID)
    decisions[endpointID] = connectionRequestHandler
    // Kod weryfikacyjny przychodzi dopiero po akceptacji; Dart go nie używa.
    emit(
      "ad.onConnectionInitiated", endpointID,
      ["endpointName": name, "authenticationToken": "", "isIncomingConnection": true])
  }
}

extension NearbyConnectionsBridge: DiscovererDelegate {
  func discoverer(_ discoverer: Discoverer, didFind endpointID: EndpointID, with context: Data) {
    let name = String(decoding: context, as: UTF8.self)
    names[endpointID] = name
    emit(
      "dis.onEndpointFound", endpointID,
      ["endpointName": name, "serviceId": manager?.serviceID ?? ""])
  }

  func discoverer(_ discoverer: Discoverer, didLose endpointID: EndpointID) {
    emit("dis.onEndpointLost", endpointID)
  }
}

extension NearbyConnectionsBridge: ConnectionManagerDelegate {
  func connectionManager(
    _ connectionManager: ConnectionManager, didReceive verificationCode: String,
    from endpointID: EndpointID, verificationHandler: @escaping (Bool) -> Void
  ) {
    if incoming[endpointID] == true {
      // Przychodzące: Dart zdecydował już po ad.onConnectionInitiated.
      verificationHandler(acceptedIncoming.remove(endpointID) != nil)
      return
    }
    incoming[endpointID] = false
    decisions[endpointID] = verificationHandler
    emit(
      "dis.onConnectionInitiated", endpointID,
      [
        "endpointName": names[endpointID] ?? "",
        "authenticationToken": verificationCode,
        "isIncomingConnection": false,
      ])
  }

  func connectionManager(
    _ connectionManager: ConnectionManager, didReceive data: Data, withID payloadID: PayloadID,
    from endpointID: EndpointID
  ) {
    emit(
      "onPayloadReceived", endpointID,
      [
        "payloadId": payloadID,
        "type": PayloadType.bytes,
        "bytes": FlutterStandardTypedData(bytes: data),
      ])
  }

  func connectionManager(
    _ connectionManager: ConnectionManager, didReceive stream: InputStream,
    withID payloadID: PayloadID, from endpointID: EndpointID, cancellationToken token: CancellationToken
  ) {
    token.cancel()
  }

  func connectionManager(
    _ connectionManager: ConnectionManager, didStartReceivingResourceWithID payloadID: PayloadID,
    from endpointID: EndpointID, at localURL: URL, withName name: String,
    cancellationToken token: CancellationToken
  ) {
    token.cancel()
  }

  func connectionManager(
    _ connectionManager: ConnectionManager, didReceiveTransferUpdate update: TransferUpdate,
    from endpointID: EndpointID, forPayload payloadID: PayloadID
  ) {
    var transferred: Int64 = 0
    var total: Int64 = 0
    let status: Int
    switch update {
    case .success: status = PayloadStatus.success
    case .failure: status = PayloadStatus.failure
    case .canceled: status = PayloadStatus.canceled
    case .progress(let progress):
      status = PayloadStatus.inProgress
      transferred = progress.completedUnitCount
      total = progress.totalUnitCount
    }
    emit(
      "onPayloadTransferUpdate", endpointID,
      [
        "payloadId": payloadID,
        "status": status,
        "bytesTransferred": transferred,
        "totalBytes": total,
      ])
  }

  func connectionManager(
    _ connectionManager: ConnectionManager, didChangeTo state: ConnectionState,
    for endpointID: EndpointID
  ) {
    let side = incoming[endpointID] == true ? "ad." : "dis."
    switch state {
    case .connecting:
      break
    case .connected:
      emit(side + "onConnectionResult", endpointID, ["statusCode": ConnectionStatus.connected])
    case .rejected:
      forget(endpointID)
      emit(side + "onConnectionResult", endpointID, ["statusCode": ConnectionStatus.rejected])
    case .disconnected:
      forget(endpointID)
      emit(side + "onDisconnected", endpointID)
    }
  }
}

// MARK: - Wartości protokołu kanału (indeksy enumów z lib/src/defs.dart wtyczki)

private enum PayloadType {
  static let bytes = 1
}

private enum PayloadStatus {
  static let success = 1
  static let failure = 2
  static let inProgress = 3
  static let canceled = 4
}

private enum ConnectionStatus {
  static let connected = 0
  static let rejected = 1
}

/// Kody `NearbyError` (GNCError.h) w kolejności z biblioteki, nazwane jak statusy Androida.
/// Dart szuka w treści błędu m.in. „ALREADY” i „ALREADY_CONNECTED”.
private enum NearbyStatus: Int {
  case error, outOfOrderApiCall, alreadyHaveActiveStrategy, alreadyAdvertising, alreadyDiscovering
  case alreadyListening, endpointIoError, endpointUnknown, connectionRejected
  case alreadyConnectedToEndpoint, notConnectedToEndpoint, bluetoothError, bleError, wifiLanError
  case payloadUnknown, reset, timeout, wifiAwareError

  var androidName: String {
    let snake = String(describing: self).unicodeScalars.reduce(into: "") { name, c in
      if CharacterSet.uppercaseLetters.contains(c) { name += "_" }
      name += String(c).uppercased()
    }

    return "STATUS_\(snake)"
  }
}

private func statusError(_ status: NearbyStatus) -> FlutterError {
  FlutterError(code: "Failure", message: "\(status.rawValue): \(status.androidName)", details: nil)
}

private func flutterError(from error: Error) -> FlutterError {
  let status = NearbyStatus(rawValue: (error as NSError).code) ?? .error
  return statusError(status)
}

/// Odpowiedź do Darta dokładnie raz, na głównym wątku. Gdyby biblioteka nie wywołała zakończenia,
/// po `timeout` s Dart dostaje `fallback` zamiast czekać w nieskończoność: NearbyTransport wykonuje
/// operacje po kolei, więc jedno zawieszenie zatrzymałoby cały transport.
private final class Reply {
  private var result: FlutterResult?

  init(
    _ result: @escaping FlutterResult, timeout: TimeInterval = 30,
    fallback: Any? = statusError(.timeout)
  ) {
    self.result = result
    DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { self.finish(fallback) }
  }

  func finish(error: Error?, success: Any?) {
    if let error {
      finish(flutterError(from: error))
    } else {
      finish(success)
    }
  }

  func finish(_ value: Any?) {
    DispatchQueue.main.async {
      guard let result = self.result else { return }
      self.result = nil
      result(value)
    }
  }
}
