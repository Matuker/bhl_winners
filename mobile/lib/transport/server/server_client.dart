// Klient HTTP serwera sztabu (docs/spec/05-serwer-api.md, sekcja 2). Przenosi bajty i JSON;
// nie ponawia — o ponowieniu decyduje harmonogram.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ServerUnreachable implements Exception {
  ServerUnreachable(this.reason);
  final String reason;
  @override
  String toString() => 'Serwer nieosiągalny: $reason';
}

/// Serwer odpowiedział, ale kodem innym niż 2xx.
class ServerHttpError implements Exception {
  ServerHttpError(this.status, this.body);
  final int status;
  final String body;
  @override
  String toString() => 'Serwer odpowiedział $status';
}

class ServerReachability {
  const ServerReachability({this.lastSuccess, this.lastError, this.lastErrorAt, this.reachable = false});
  final DateTime? lastSuccess;
  final String? lastError;
  final DateTime? lastErrorAt;

  /// Osiągalny, gdy ostatnim zdarzeniem był sukces.
  final bool reachable;
}

class ServerClient {
  ServerClient({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 8),
    DateTime Function()? now,
  })  : _client = client ?? http.Client(),
        _now = now ?? DateTime.now;

  final http.Client _client; // jedno utrzymywane połączenie
  final Duration timeout;
  final DateTime Function() _now;
  /// Adres bazowy, zmienialny w locie.
  Uri baseUrl;
  /// „Odetnij serwer": żadne żądanie nie wychodzi, metody rzucają [ServerUnreachable].
  bool cut = false;
  ServerReachability _state = const ServerReachability();
  final StreamController<ServerReachability> _states = StreamController<ServerReachability>.broadcast();


  /// „Odetnij serwer": żadne żądanie nie wychodzi, metody rzucają [ServerUnreachable].

  ServerReachability get reachability => _state;

  Stream<ServerReachability> get reachabilityStream async* {
    yield _state;
    yield* _states.stream;
  }

  Uri _url(String path) => baseUrl.replace(path: '${baseUrl.path.replaceAll(RegExp(r'/+$'), '')}$path');

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    if (cut) {
      _fail('odcięty przełącznikiem');
      throw ServerUnreachable('odcięty przełącznikiem');
    }
    http.Response r;
    try {
      r = await call().timeout(timeout);
    } on TimeoutException {
      _fail('limit czasu ${timeout.inMilliseconds} ms');
      throw ServerUnreachable('limit czasu ${timeout.inMilliseconds} ms');
    } on http.ClientException catch (e) {
      _fail(e.message);
      throw ServerUnreachable(e.message);
    } on Exception catch (e) {
      _fail('$e');
      throw ServerUnreachable('$e');
    }
    _emit(ServerReachability(
        lastSuccess: _now(), lastError: _state.lastError, lastErrorAt: _state.lastErrorAt, reachable: true));
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw ServerHttpError(r.statusCode, r.body);
    }
    return r;
  }

  void _fail(String why) =>
      _emit(ServerReachability(lastSuccess: _state.lastSuccess, lastError: why, lastErrorAt: _now()));

  void _emit(ServerReachability s) {
    _state = s;
    if (!_states.isClosed) _states.add(s);
  }

  Future<Uint8List> postSync(Uint8List body) async {
    final r = await _send(() => _client.post(
          _url('/v1/sync'),
          headers: {'Content-Type': 'application/x-protobuf'},
          body: body,
        ));
    return r.bodyBytes;
  }

  Future<Map<String, dynamic>> bootstrap() async {
    final r = await _send(() => _client.get(_url('/v1/bootstrap')));
    return _jsonObject(r.bodyBytes, 'bootstrap');
  }

  /// Zwraca kod do pokazania sztabowi.
  Future<String> enroll(String pubkeyHex, String label) async {
    final r = await _send(() => _client.post(
          _url('/v1/enroll'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'pubkey': pubkeyHex, 'label': label}),
        ));
    final m = _jsonObject(r.bodyBytes, 'enroll');
    final code = m['code'];
    if (code is! String) throw const FormatException('Odpowiedź serwera nie zawiera kodu');
    return code;
  }

  void close() {
    _client.close();
    _states.close();
  }
}

/// Dekoduje ciało odpowiedzi jako obiekt JSON; inny kształt to FormatException.
Map<String, dynamic> _jsonObject(List<int> bytes, String what) {
  final v = jsonDecode(utf8.decode(bytes));
  if (v is! Map<String, dynamic>) {
    throw FormatException("Odpowiedź $what nie jest obiektem JSON");
  }
  return v;
}
