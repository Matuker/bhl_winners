// SyncEngine (docs/spec/07 §4): łączy węzeł z transportami. Dla każdego łącza (Nearby, LAN) prowadzi
// sesje uzgadniania (rozdz. 03 §5), a gdy serwer jest osiągalny, wykonuje `POST /v1/sync`.
// Okna i tryby energii prowadzi harmonogram (transport/scheduler). Telefon z dostępem do serwera
// jest bramą samoczynnie: zdarzenia z meshu trafiają do magazynu, stamtąd na serwer, i odwrotnie
// (zakresy pilnuje weryfikacja i magazyn: serwerowe nie wychodzą do meshu, bezpośrednie tylko na serwer).

import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:protobuf/protobuf.dart' show InvalidProtocolBufferException;

import '../contracts/models.dart';
import '../contracts/peer_link.dart';
import '../core/codec.dart' show jsonEquivLen, signEvent;
import '../core/compress.dart' show decodeBatch, encodeBatch;
import '../core/crypto.dart' show Keypair;
import '../core/hlc.dart';
import '../core/keys.dart' show demoSeed;
import '../core/priority.dart' show classOf, kindOf, scopeOf;
import '../core/ranges.dart' show Have, bytesEqual, eventKeyOf;
import '../core/session.dart';
import '../core/store.dart' as st show Via;
import '../core/sync_client.dart';
import '../core/trust.dart' show Verified;
import '../domain/domain.dart';
import '../domain/observable_node.dart' show NodeChange;
import '../gen/sztafeta.pb.dart' as pb;
import '../gen/sztafeta.pbenum.dart' as pbe;
import '../transport/lan/lan_transport.dart';
import '../transport/scheduler/sync_scheduler.dart' as sch;
import '../transport/server/server_client.dart';
import 'demo_scenario.dart';
import 'settings_store.dart';

/// Klucze w [KeyValueStore].
const String kSettingServer = 'server.address';
const String kSettingMode = 'sync.mode';
const String kSettingLanPeers = 'lan.peers';

/// Ile rund `POST /v1/sync` najwyżej w jednym kontakcie.
const int _maxRounds = 8;

/// Ile ostatnich stanów serwera pamiętamy do ustalenia chwili potwierdzenia ([SyncEngine.serverAckAt]).
const int _maxAckSnapshots = 128;

st.Via _viaOf(TransportKind k) => switch (k) {
      TransportKind.nearby => st.Via.nearby,
      TransportKind.lan => st.Via.lan,
      TransportKind.loopback => st.Via.sim,
    };

/// Migawka liczników sesji do liczenia przyrostów.
class _Snap {
  int wireIn = 0, wireOut = 0, batchWireIn = 0, batchWireOut = 0, batchRawIn = 0, batchRawOut = 0, eventsSent = 0;
  final Map<String, int> rejected = {};
}

class _LinkCtx {
  _LinkCtx(this.link);
  final PeerLink link;
  Session? session;

  /// Sesja zaczęta przez nas czeka na `Hello` rozmówcy (jego odpowiedź); gdy zaczął rozmówca, nie czeka.
  bool expectReply = false;
  bool helloSeen = false;
  bool dirty = false;

  /// Nowa sesja czeka w kolejce łącza (nie zaczynamy drugiej: nadmiarowy `Hello` rozmówca
  /// uznałby za kolejne zaproszenie i odpowiedział własnym, bez końca).
  bool beginPending = false;
  bool closed = false;

  /// Strażnik niedokończonej sesji: odpala, gdy przez `sessionStall` nie przyszła żadna ramka.
  Timer? stall;
  StreamSubscription<Uint8List>? sub;
  Future<void> chain = Future<void>.value();

  /// Przyrosty liczone względem tej migawki (dotyczy [session]).
  _Snap snap = _Snap();

  /// Odpowiednik JSON zdarzeń z bieżącej sesji (tylko w trybie demo).
  int sessionJson = 0;

  bool get busy => session != null && !session!.isDone;
}

class SyncEngine implements SyncControl {
  SyncEngine({
    required this.node,
    required this.keys,
    this.transports = const [],
    String serverUrl = '',
    http.Client? httpClient,
    KeyValueStore? settings,
    SyncMode mode = SyncMode.demo,
    int Function()? nowMs,
    this.demoPhrase = kDemoPhrase,
    this.onDriveSimulation,
    this.serverTimeout = const Duration(seconds: 8),
    this.sessionStall = const Duration(seconds: 15),
    Duration statusEvery = const Duration(milliseconds: 100),
  })  : _settings = settings ?? MemoryKeyValueStore(),
        _http = httpClient,
        _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _statusEvery = statusEvery,
        _mode = _restoreMode(settings, mode) {
    _scheduler = sch.SyncScheduler(
      onServerTick: _serverTick,
      onMeshWindow: _onMeshWindow,
      transports: transports,
      onError: _onError,
      mode: sch.SyncMode.values.byName(_mode.name),
      now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs()),
    );
    node.demo = _mode == SyncMode.demo;
    final saved = _settings.get(kSettingServer);
    _applyServerAddress(saved != null && saved.isNotEmpty ? saved : serverUrl, persist: false);
    _flushStatus(); // stan początkowy zna już adres, tryb i zapamiętane ustawienia
  }

  final ObservableNode node;
  final DeviceKeySource keys;
  final List<MeshTransport> transports;

  /// Fraza scenariusza: z niej powstają klucze do fałszywek (zły podpis, brak uprawnień).
  final String demoPhrase;

  /// Wywoływane przy [setDriveSimulation] (źródło pozycji jedzie po trasie).
  final void Function(bool on)? onDriveSimulation;
  final Duration serverTimeout;

  /// Po tylu sekundach bez żadnej ramki niedokończona sesja na łączu jest zaczynana od nowa.
  final Duration sessionStall;

  final KeyValueStore _settings;
  final http.Client? _http;
  final int Function() _nowMs;
  final Duration _statusEvery;
  late final sch.SyncScheduler _scheduler;

  SyncMode _mode;
  bool _cut = false;
  bool _drive = false;
  bool _running = false;
  bool _disposed = false;

  // serwer
  ServerClient? _server;
  String _serverAddress = '';
  late SyncClient _client = SyncClient(hopTelemetry: _mode == SyncMode.demo);
  bool _needBootstrap = true;
  bool _serverBusy = false;
  bool _serverRerun = false;
  DateTime? _lastContact;
  int _skewMs = 0;
  Have? _serverHave;
  final List<({DateTime at, Have have})> _acks = [];
  _Snap _serverSnap = _Snap();

  // łącza
  final List<_LinkCtx> _links = [];
  final List<StreamSubscription<Object?>> _subs = [];
  final Map<MeshTransport, int> _peers = {};
  final Map<MeshTransport, RadioState> _radio = {};

  // liczniki
  int _wireIn = 0, _wireOut = 0, _batchWireIn = 0, _batchWireOut = 0, _batchRawIn = 0, _batchRawOut = 0;
  int _jsonEvents = 0;
  int _relayed = 0;
  final Map<String, int> _rejected = {};
  int _lastWire = 0, _lastRaw = 0, _lastJson = 0;

  // stan wyliczany
  int _pendingOut = 0;
  int _pendingAtMs = 0;

  // status
  SyncStatus _status = const SyncStatus();
  final StreamController<SyncStatus> _statusCtl = StreamController<SyncStatus>.broadcast(sync: true);
  Timer? _statusTimer;

  /// Ostatni błąd transportu albo serwera (diagnostyka).
  String? lastError;

  static SyncMode _restoreMode(KeyValueStore? s, SyncMode fallback) {
    final name = s?.get(kSettingMode);
    return SyncMode.values.where((m) => m.name == name).firstOrNull ?? fallback;
  }

  // ───────────────────────── cykl życia ─────────────────────────

  /// Uruchamia silnik: nasłuch łączy, harmonogram okien, kontakt z serwerem.
  Future<void> start() async {
    if (_running || _disposed) return;
    _running = true;
    for (final t in transports) {
      _subs.add(t.links.listen((l) => _onLink(l)));
      _subs.add(t.peersInRange.listen((n) {
        _peers[t] = n;
        _markStatus();
      }));
      _subs.add(t.radio.listen((r) {
        _radio[t] = r;
        _flushStatus();
      }));
    }
    _subs.add(node.changes.listen(_onNodeChange));
    for (final hp in _savedLanPeers()) {
      _lanPeer(hp);
    }
    _scheduler.start();
    _flushStatus();
  }

  /// Zatrzymuje silnik i zamyka łącza. Idempotentne.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _running = false;
    _statusTimer?.cancel();
    await _scheduler.stop();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    for (final c in List.of(_links)) {
      await _drop(c);
    }
    _server?.close();
    await _statusCtl.close();
  }

  SyncMode get mode => _mode;
  bool get meshWindowOpen => _scheduler.meshOpen;
  int get linkCount => _links.length;

  /// Łącza z niedokończoną sesją uzgadniania (diagnostyka i testy: w spoczynku ma być 0).
  int get busyLinkCount => _links.where((c) => c.busy).length;

  // ───────────────────────── SyncControl ─────────────────────────

  @override
  Stream<SyncStatus> get status => Stream<SyncStatus>.multi((c) {
        c.add(_status);
        final sub = _statusCtl.stream.listen(c.add);
        c.onCancel = sub.cancel;
      }, isBroadcast: true);

  @override
  Future<void> setSyncMode(SyncMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    node.demo = mode == SyncMode.demo;
    _client.hopTelemetry = mode == SyncMode.demo;
    _settings.set(kSettingMode, mode.name);
    _scheduler.setMode(sch.SyncMode.values.byName(mode.name));
    _flushStatus();
  }

  @override
  Future<void> setServerCut(bool cut) async {
    _cut = cut;
    _server?.cut = cut;
    _flushStatus();
    if (!cut && _running) unawaited(_serverTick());
  }

  @override
  Future<void> setDriveSimulation(bool on) async {
    _drive = on;
    onDriveSimulation?.call(on);
    _flushStatus();
  }

  @override
  Future<void> setServerAddress(String url) async {
    _applyServerAddress(url, persist: true);
    _flushStatus();
    if (_running) unawaited(_serverTick());
  }

  @override
  Future<void> addManualLanPeer(String hostPort) async {
    final hp = _parseHostPort(hostPort);
    final list = _savedLanPeers();
    final text = '${hp.$1}:${hp.$2}';
    if (!list.contains(text)) {
      list.add(text);
      _settings.set(kSettingLanPeers, list.join(','));
    }
    _lanPeer(text);
  }

  @override
  DateTime? serverAckAt(Uint8List author, int seq) {
    for (final a in _acks) {
      if (a.have.contains(author, seq)) return a.at;
    }
    return null;
  }

  /// Natychmiastowa wymiana: nowe sesje na wszystkich łączach i kontakt z serwerem.
  Future<void> syncNow() async {
    _pokeLinks();
    if (_running) await _serverTick();
  }

  /// `POST /v1/enroll` na bieżący serwer (dla `IdentityService.requestEnrollment`).
  Future<String> enroll(String pubkeyHex, String label) async {
    final s = _server;
    if (s == null) throw StateError('Brak adresu serwera: ustaw go w ekranie łączności.');
    return s.enroll(pubkeyHex, label);
  }

  // ───────────────────────── serwer ─────────────────────────

  void _applyServerAddress(String raw, {required bool persist}) {
    var url = raw.trim();
    if (url.isEmpty) {
      _server?.close();
      _server = null;
      _serverAddress = '';
      if (persist) _settings.remove(kSettingServer);
    } else {
      if (!url.contains('://')) url = 'http://$url';
      final uri = Uri.parse(url);
      if (uri.host.isEmpty) throw FormatException('Podaj adres serwera, np. http://192.168.0.10:8080', raw);
      final s = _server;
      if (s == null) {
        _server = ServerClient(baseUrl: uri, client: _http, timeout: serverTimeout)..cut = _cut;
      } else {
        s.baseUrl = uri;
      }
      _serverAddress = uri.toString();
      if (persist) _settings.set(kSettingServer, _serverAddress);
    }
    // Inny serwer: zaczynamy znajomość od nowa.
    _client = SyncClient(hopTelemetry: _mode == SyncMode.demo);
    _serverSnap = _Snap();
    _serverHave = null;
    _acks.clear();
    _needBootstrap = true;
    _lastContact = null;
    _skewMs = 0;
  }

  /// Jeden kontakt z serwerem: do [_maxRounds] rund `POST /v1/sync`. Nie nakłada się sam na siebie.
  Future<void> _serverTick() async {
    if (_disposed) return;
    if (_serverBusy) {
      _serverRerun = true;
      return;
    }
    _serverBusy = true;
    try {
      do {
        _serverRerun = false;
        // Limit rund osiągnięty, a serwer ma jeszcze dane: kolejny kontakt od razu, nie w następnym oknie.
        if (await _serverRound()) _serverRerun = true;
      } while (_serverRerun && !_disposed);
    } finally {
      _serverBusy = false;
    }
  }

  /// Zwraca true, gdy po osiągnięciu [_maxRounds] serwer ma jeszcze dane do wymiany.
  Future<bool> _serverRound() async {
    var more = false;
    final server = _server;
    if (server == null || _cut) {
      _markStatus();
      return false;
    }
    try {
      if (_needBootstrap) await _bootstrap(server);
      var rounds = 0;
      while (true) {
        final req = _client.buildRequest(node, _nowMs());
        final sent = req.hasBatch() && req.batch.data.isNotEmpty ? decodeBatch(req.batch) : <pb.SignedEvent>[];
        final body = await server.postSync(req.writeToBuffer());
        final resp = pb.SyncResponse.fromBuffer(body);
        final again = await _client.applyResponse(node, resp, _nowMs());
        _trackServerHave(resp, sent);
        if (_mode == SyncMode.demo) {
          _jsonEvents += _jsonOf(sent);
          if (resp.hasBatch()) {
            try {
              _jsonEvents += _jsonOf(decodeBatch(resp.batch));
            } on FormatException {
              // paczka nieczytelna: klient ją pominął
            }
          }
        }
        _lastContact = DateTime.fromMillisecondsSinceEpoch(_nowMs());
        if (!again) break;
        if (++rounds >= _maxRounds) {
          more = true;
          break;
        }
      }
      lastError = null;
    } on ServerUnreachable catch (e) {
      lastError = e.toString();
      _needBootstrap = true;
    } on ServerHttpError catch (e) {
      lastError = e.toString();
    } on FormatException catch (e) {
      lastError = 'Odpowiedź serwera nieczytelna: ${e.message}';
    } on InvalidProtocolBufferException catch (e) {
      lastError = 'Odpowiedź serwera nieczytelna: ${e.message}';
    } finally {
      _absorbServerStats();
      _pendingAtMs = 0;
      _flushStatus();
    }
    return more;
  }

  /// Zapomina potwierdzenia serwera dla starych zdarzeń (po resecie urządzenia).
  void forgetAcks() {
    _acks.clear();
    _flushStatus();
  }

  Future<void> _bootstrap(ServerClient server) async {
    final t0 = _nowMs();
    Object? raw;
    try {
      final m = await server.bootstrap();
      raw = m['server_ms'];
    } on ServerHttpError {
      _needBootstrap = false; // serwer bez bootstrapu nie blokuje synchronizacji
      return;
    } on FormatException {
      _needBootstrap = false;
      return;
    }
    final t1 = _nowMs();
    if (raw != null && raw is! num) {
      // Nieoczekiwany kształt odpowiedzi to nieudany kontakt: łapie go _serverRound (lastError), bootstrap powtórzymy.
      throw FormatException('pole server_ms ma zły typ (${raw.runtimeType})');
    }
    if (raw is num) _skewMs = raw.toInt() - (t0 + (t1 - t0) ~/ 2);
    _needBootstrap = false;
  }

  /// Odtwarza wiedzę klienta o stanie serwera z odpowiedzi (klient jej nie wystawia):
  /// pełny `have` w odpowiedzi albo dotychczasowy stan plus to, co wysłaliśmy, jeśli skrót się zgadza.
  void _trackServerHave(pb.SyncResponse resp, List<pb.SignedEvent> sent) {
    if (resp.hasHave()) {
      _serverHave = Have.fromProto(resp.have);
    } else if (_serverHave != null) {
      final sh = _serverHave!;
      for (final ev in sent) {
        final k = eventKeyOf(ev);
        if (k != null) sh.insert(k.author, k.seq);
      }
      if (!bytesEqual(resp.haveHash, sh.hash())) _serverHave = null;
    }
    final sh = _serverHave;
    if (sh == null) return;
    if (_acks.isNotEmpty && _acks.last.have.hashEquals(sh.hash())) return;
    _acks.add((at: DateTime.fromMillisecondsSinceEpoch(_nowMs()), have: sh.clone()));
    if (_acks.length > _maxAckSnapshots) _acks.removeAt(0);
  }

  void _absorbServerStats() => _absorbStats(_client.stats, _serverSnap);

  // ───────────────────────── łącza i sesje ─────────────────────────

  void _onMeshWindow(bool open) => _markStatus();

  void _onError(Object e) {
    lastError = '$e';
  }

  void _onLink(PeerLink link) {
    if (_disposed) return;
    final ctx = _LinkCtx(link);
    _links.add(ctx);
    ctx.sub = link.frames.listen(
      (bytes) => _enqueue(ctx, () => _onFrame(ctx, bytes)),
      onDone: () => unawaited(_drop(ctx)),
      onError: (Object e) => unawaited(_drop(ctx)),
      cancelOnError: true,
    );
    _requestSession(ctx);
  }

  /// Zaczyna sesję z inicjatywy tej strony, o ile żadna nie trwa ani nie czeka w kolejce.
  void _requestSession(_LinkCtx ctx) {
    if (ctx.closed || ctx.beginPending) return;
    ctx.beginPending = true;
    _enqueue(ctx, () => _beginSession(ctx, initiator: true));
  }

  void _enqueue(_LinkCtx ctx, Future<void> Function() job) {
    ctx.chain = ctx.chain.then((_) async {
      if (ctx.closed || _disposed) return;
      try {
        await job();
      } catch (e) {
        lastError = '$e';
        await _drop(ctx);
      }
    });
  }

  Future<void> _drop(_LinkCtx ctx) async {
    if (ctx.closed) return;
    ctx.closed = true;
    ctx.stall?.cancel();
    ctx.stall = null;
    _absorb(ctx);
    _links.remove(ctx);
    await ctx.sub?.cancel();
    try {
      await ctx.link.close();
    } catch (_) {
      // łącze już zamknięte
    }
    _markStatus();
  }

  Future<void> _send(_LinkCtx ctx, pb.Frame f) => ctx.link.send(f.writeToBuffer());

  /// Nowa sesja: `Hello` od nas. Zaczęta z naszej inicjatywy ([initiator]) czeka na `Hello`
  /// rozmówcy; zaczęta w odpowiedzi na jego `Hello` nie, więc odpowiedź nie rodzi kolejnej odpowiedzi.
  Future<void> _beginSession(_LinkCtx ctx, {required bool initiator}) async {
    if (initiator) ctx.beginPending = false;
    _absorb(ctx);
    final s = Session(hopTelemetry: _mode == SyncMode.demo);
    ctx.session = s;
    ctx.expectReply = initiator;
    ctx.helloSeen = false;
    ctx.dirty = false;
    ctx.snap = _Snap();
    ctx.sessionJson = 0;
    final hello = s.start(node);
    _absorb(ctx);
    _armStall(ctx);
    await _send(ctx, hello);
  }

  /// Pilnuje niedokończonej sesji na łączu. Sesja czeka na ramki rozmówcy bez własnego limitu
  /// czasu, więc gdyby rozmówca zamilkł w połowie (zgubiona ramka, starsza wersja aplikacji, która
  /// sama zawisła), łącze zostałoby zajęte na stałe i nie przeniosłoby już niczego. Po
  /// [sessionStall] bez żadnej ramki zaczynamy sesję od nowa: nowe `Hello` zaczyna ją od nowa
  /// także u rozmówcy. Każda odebrana ramka przesuwa termin, więc długi transfer nie jest przerywany.
  void _armStall(_LinkCtx ctx) {
    ctx.stall?.cancel();
    ctx.stall = null;
    if (ctx.closed || _disposed || !ctx.busy) return;
    final watched = ctx.session;
    ctx.stall = Timer(sessionStall, () {
      ctx.stall = null;
      if (ctx.closed || _disposed || !identical(ctx.session, watched) || !ctx.busy) return;
      lastError = 'Sesja z ${ctx.link.peerId} stanęła na ${sessionStall.inSeconds} s: zaczynam ją od nowa';
      _requestSession(ctx);
    });
  }

  Future<void> _onFrame(_LinkCtx ctx, Uint8List bytes) async {
    final pb.Frame f;
    try {
      f = pb.Frame.fromBuffer(bytes);
    } catch (_) {
      _rejected['malformed'] = (_rejected['malformed'] ?? 0) + 1;
      _markStatus();
      return;
    }
    final kind = f.whichKind();
    // `Hello` jest odpowiedzią na nasz, jeśli czekamy na niego w otwartej sesji; w każdym innym
    // przypadku (brak sesji, sesja skończona, `Hello` już był) rozmówca zaczyna nową sesję.
    if (kind == pb.Frame_Kind.hello) {
      final cur = ctx.session;
      final isReply = cur != null && !cur.isDone && ctx.expectReply && !ctx.helloSeen;
      if (!isReply) await _beginSession(ctx, initiator: false);
    }
    final cur = ctx.session;
    final Session s;
    final _Snap snap;
    final bool stray;
    if (cur == null || cur.isDone) {
      // Ramka poza sesją: przyjmujemy tylko paczkę (np. fałszywkę wysłaną do sąsiadów); resztę pomijamy.
      if (kind != pb.Frame_Kind.batch) return;
      s = Session(hopTelemetry: _mode == SyncMode.demo);
      snap = _Snap();
      stray = true;
    } else {
      s = cur;
      snap = ctx.snap;
      stray = false;
    }
    if (kind == pb.Frame_Kind.hello) ctx.helloSeen = true;
    final demo = _mode == SyncMode.demo;
    if (demo && kind == pb.Frame_Kind.batch) ctx.sessionJson += _jsonOfBatch(f.batch);
    final out = await s.onFrame(node, f, _viaOf(ctx.link.kind), _nowMs());
    for (final o in out.frames) {
      if (demo && o.whichKind() == pb.Frame_Kind.batch) ctx.sessionJson += _jsonOfBatch(o.batch);
      await _send(ctx, o);
    }
    _absorbStats(s.stats, snap);
    if (!stray && out.done) _onSessionDone(ctx, s);
    _armStall(ctx);
    _markStatus();
  }

  void _onSessionDone(_LinkCtx ctx, Session s) {
    final st = s.stats;
    _lastWire = st.wireBytesIn + st.wireBytesOut;
    _lastRaw = _lastWire - st.batchWireIn - st.batchWireOut + st.batchRawIn + st.batchRawOut;
    _lastJson = _lastWire - st.batchWireIn - st.batchWireOut + ctx.sessionJson;
    _jsonEvents += ctx.sessionJson;
    ctx.sessionJson = 0;
    // Coś nowego doszło w trakcie (z innego łącza): jeszcze jedna, zwykle krótka, sesja.
    if (ctx.dirty && !ctx.closed) _requestSession(ctx);
  }

  /// Dolicza przyrosty liczników bieżącej sesji łącza [ctx] do sum silnika.
  void _absorb(_LinkCtx ctx) {
    final s = ctx.session?.stats;
    if (s != null) _absorbStats(s, ctx.snap);
  }

  void _absorbStats(TransferStats s, _Snap p) {
    _wireIn += s.wireBytesIn - p.wireIn;
    _wireOut += s.wireBytesOut - p.wireOut;
    _batchWireIn += s.batchWireIn - p.batchWireIn;
    _batchWireOut += s.batchWireOut - p.batchWireOut;
    _batchRawIn += s.batchRawIn - p.batchRawIn;
    _batchRawOut += s.batchRawOut - p.batchRawOut;
    _relayed += s.eventsSent - p.eventsSent;
    _addRejected(s.rejectedByReason, p.rejected);
    p
      ..wireIn = s.wireBytesIn
      ..wireOut = s.wireBytesOut
      ..batchWireIn = s.batchWireIn
      ..batchWireOut = s.batchWireOut
      ..batchRawIn = s.batchRawIn
      ..batchRawOut = s.batchRawOut
      ..eventsSent = s.eventsSent;
  }

  void _addRejected(Map<String, int> now, Map<String, int> before) {
    for (final e in now.entries) {
      final d = e.value - (before[e.key] ?? 0);
      if (d > 0) _rejected[e.key] = (_rejected[e.key] ?? 0) + d;
      before[e.key] = e.value;
    }
  }

  /// Zmiana w magazynie: lokalne zdarzenie klasy 0/1 otwiera okno natychmiast (spec 07 §4);
  /// każda zmiana odświeża sesje na otwartych łączach (przekazanie dalej).
  void _onNodeChange(NodeChange c) {
    if (_disposed || !_running) return;
    _pendingAtMs = 0;
    if (c.opensSyncWindow) {
      _scheduler.kick(priorityClass: c.cls);
    } else if (!c.local && c.cls <= 1 && _server != null && !_cut) {
      // Pilne zdarzenie z meshu: brama nie czeka do następnego okna serwera.
      unawaited(_serverTick());
    }
    _pokeLinks();
    _markStatus();
  }

  void _pokeLinks() {
    for (final ctx in List.of(_links)) {
      if (ctx.closed) continue;
      if (ctx.beginPending) continue; // nowa sesja i tak zobaczy aktualny stan
      if (ctx.busy) {
        ctx.dirty = true;
      } else {
        _requestSession(ctx);
      }
    }
  }

  // ───────────────────────── fałszywki ─────────────────────────

  @override
  Future<void> injectFake(FakeVariant variant) async {
    final now = _nowMs();
    final hlc = Hlc.of(now, 0);
    const fakeSeq = 1 << 40; // poza zakresem prawdziwych numerów; i tak nie zostanie zapisane
    final pb.SignedEvent ev;
    switch (variant) {
      case FakeVariant.badSignature:
        // Autor znany (sztab), podpis zepsuty.
        final hq = await _demoKey(pbe.Role.HQ, 0);
        final good = await signEvent(hq, fakeSeq, hlc, 0, (b) => b.chat = pb.ChatMessage(text: 'fałszywka: zły podpis'));
        final sig = Uint8List.fromList(good.sig)..[0] ^= 0xff;
        ev = pb.SignedEvent(body: good.body, sig: sig);
      case FakeVariant.unknownAuthor:
        final kp = await Keypair.fromSeed(Uint8List.fromList(List<int>.generate(32, (i) => (now + i * 7) & 0xff)));
        ev = await signEvent(kp, fakeSeq, hlc, 0, (b) => b.chat = pb.ChatMessage(text: 'fałszywka: nieznany autor'));
      case FakeVariant.unauthorized:
        // Kierowca ogłaszający komunikat sztabu.
        final drv = await _demoKey(pbe.Role.DRIVER, 1);
        ev = await signEvent(drv, fakeSeq, hlc, 0, (b) => b.announcement = pb.Announcement(text: 'fałszywka: brak uprawnień'));
    }
    final frame = pb.Frame(batch: encodeBatch([ev], 0));
    for (final ctx in List.of(_links)) {
      if (ctx.closed) continue;
      try {
        await _send(ctx, frame);
      } catch (e) {
        lastError = '$e';
      }
    }
  }

  Future<Keypair> _demoKey(pbe.Role role, int subject) async =>
      Keypair.fromSeed(await demoSeed(demoPhrase, role, subject));

  // ───────────────────────── LAN ─────────────────────────

  List<String> _savedLanPeers() {
    final s = _settings.get(kSettingLanPeers);
    return s == null || s.isEmpty ? <String>[] : s.split(',');
  }

  void _lanPeer(String hostPort) {
    final hp = _parseHostPort(hostPort);
    for (final t in transports) {
      if (t is LanTransport) t.addManualPeer(hp.$1, hp.$2);
    }
  }

  (String, int) _parseHostPort(String raw) {
    final m = RegExp(r'^\s*(?:tcp://)?([^\s:]+(?:\.[^\s:]+)*|\[[0-9a-fA-F:.]+\]):(\d{1,5})\s*$').firstMatch(raw);
    final port = m == null ? null : int.parse(m.group(2)!);
    if (m == null || port == null || port < 1 || port > 65535) {
      throw FormatException('Podaj adres w postaci host:port, np. 192.168.0.23:47500', raw);
    }
    var host = m.group(1)!;
    if (host.startsWith('[')) host = host.substring(1, host.length - 1);
    return (host, port);
  }

  // ───────────────────────── odpowiednik JSON ─────────────────────────

  int _jsonOfBatch(pb.Batch b) {
    try {
      return _jsonOf(decodeBatch(b));
    } on FormatException {
      return 0;
    }
  }

  int _jsonOf(List<pb.SignedEvent> events) {
    var n = 0;
    for (final e in events) {
      try {
        final b = pb.EventBody.fromBuffer(e.body);
        n += jsonEquivLen(Verified(
          author: Uint8List.fromList(b.author),
          seq: b.seq.toInt(),
          hlc: Hlc(b.hlc),
          ttlS: b.ttlS,
          body: b,
          cls: classOf(b),
          scope: scopeOf(b),
          kind: kindOf(b),
          raw: e,
        ));
      } catch (_) {
        // zdarzenie nieczytelne: nie wchodzi do porównania
      }
    }
    return n;
  }

  // ───────────────────────── status ─────────────────────────

  void _markStatus() {
    if (_disposed || _statusTimer != null) return;
    _statusTimer = Timer(_statusEvery, () {
      _statusTimer = null;
      _flushStatus();
    });
  }

  void _flushStatus() {
    if (_disposed) return;
    _statusTimer?.cancel();
    _statusTimer = null;
    final now = _nowMs();
    if (now - _pendingAtMs > 1000 || _pendingAtMs == 0) {
      _pendingAtMs = now;
      _pendingOut = _server == null ? node.store.pendingForServer(null, now) : _client.pendingCount(node, now);
    }
    var airplane = false, bluetooth = true, location = true;
    for (final r in _radio.values) {
      airplane = airplane || r.airplaneMode;
      bluetooth = bluetooth && r.bluetoothOn;
      location = location && r.locationOn;
    }
    final wire = _wireIn + _wireOut;
    final batchWire = _batchWireIn + _batchWireOut;
    final raw = wire - batchWire + _batchRawIn + _batchRawOut;
    _status = SyncStatus(
      lastServerContact: _lastContact,
      peersInRange: _peers.values.fold(0, (a, b) => a + b),
      pendingOut: _pendingOut,
      relayedCount: _relayed,
      rejected: Map<String, int>.unmodifiable(_rejected),
      mode: _mode,
      serverCut: _cut,
      airplaneMode: airplane,
      bluetoothOn: bluetooth,
      locationOn: location,
      bytesIn: _wireIn,
      bytesOut: _wireOut,
      rawBytes: raw,
      jsonEquivBytes: wire - batchWire + _jsonEvents,
      clockSkewMs: _skewMs,
      lastSessionBytes: _lastWire,
      lastSessionRawBytes: _lastRaw,
      lastSessionJsonBytes: _lastJson,
      driveSimulation: _drive,
      serverAddress: _serverAddress,
    );
    if (!_statusCtl.isClosed) _statusCtl.add(_status);
  }
}
