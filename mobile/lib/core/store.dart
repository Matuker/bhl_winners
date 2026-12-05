// Magazyn zdarzeń na SQLite (spec 03 §6 i §8). Lustro `SqliteStore` z `sz-sync/store.rs`.
import 'dart:collection';
import 'dart:typed_data';

import 'package:protobuf/protobuf.dart' show CodedBufferReader, CodedBufferWriter, GeneratedMessageGenericExtensions, PbFieldType;
import 'package:sqlite3/sqlite3.dart';

import '../gen/sztafeta.pb.dart' as pb;
import 'compress.dart' show wireCost;
import 'hlc.dart';
import 'ranges.dart';
import 'priority.dart' show Scope;
import 'trust.dart' show Verified;

/// Ile ostatnich rozmówców pamiętamy (spec 03 §5).
const int peerMemory = 16;

/// Ile ostatnich raportów przeskoków przekazujemy dalej.
const int hopRing = 50;

/// Droga, którą zdarzenie dotarło (kolumna `events.via`).
enum Via {
  local(0),
  server(1),
  nearby(2),
  lan(3),
  sim(4),
  http(5);

  const Via(this.code);
  final int code;

  static Via fromCode(int c) => Via.values.firstWhere((v) => v.code == c, orElse: () => Via.local);
}

/// Zakres wynikający z numeru pola `payload` (spec 03 §2).
Scope scopeOfKind(int kind) {
  if (kind == 40) return Scope.direct;
  if (kind >= 41 && kind <= 43) return Scope.server;
  return Scope.mesh;
}

/// Moment wygaśnięcia w ms (0 = nigdy): część czasowa `hlc` + `ttl_s`.
int expiresMs(Hlc hlc, int ttlS) => ttlS == 0 ? 0 : hlc.wallMs + ttlS * 1000;

/// Wygasłe = `teraz` >= moment wygaśnięcia (jak w Rust po poprawce granicy).
bool isExpiredAt(int expiresMs, int nowMs) => expiresMs != 0 && nowMs >= expiresMs;

/// Zdarzenie odczytane z magazynu (bez ponownej weryfikacji).
class StoredEvent {
  StoredEvent({
    required this.author,
    required this.seq,
    required this.hlc,
    required this.ttlS,
    required this.body,
    required this.cls,
    required this.kind,
    required this.scope,
    required this.raw,
    required this.via,
    required this.receivedMs,
  });
  final Uint8List author;
  final int seq;
  final Hlc hlc;
  final int ttlS;
  final pb.EventBody body;
  final int cls;
  final int kind;
  final Scope scope;
  final pb.SignedEvent raw;
  final Via via;
  final int receivedMs;

  /// Zdarzenie jako [Verified] (dla projekcji; magazyn nie weryfikuje ponownie).
  Verified get verified => Verified(
        author: author,
        seq: seq,
        hlc: hlc,
        ttlS: ttlS,
        body: body,
        cls: cls,
        scope: scope,
        kind: kind,
        raw: raw,
      );
}

class _Cand {
  _Cand(this.cls, this.rank, this.hlc, this.author, this.seq, this.ev);
  final int cls;
  final int rank;
  final int hlc;
  final Uint8List author;
  final int seq;
  final pb.SignedEvent ev;
}

int _cmpBytes(List<int> a, List<int> b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
  }
  return a.length.compareTo(b.length);
}

int _rankOf(int cls, int kind) {
  if (cls != 0) return 0;
  switch (kind) {
    case 11:
      return 0; // KeyRevoked
    case 10:
      return 1; // KeyGrant
    default:
      return 2;
  }
}

/// Sortuje wg spec 03 §6 i obcina do `maxBytes` (0 = bez limitu). Obcięcie jest ścisłe:
/// pierwsze zdarzenie, które się nie mieści, kończy listę.
List<pb.SignedEvent> _pick(List<_Cand> cands, int maxBytes) {
  cands.sort((a, b) {
    var c = a.cls.compareTo(b.cls);
    if (c != 0) return c;
    c = a.rank.compareTo(b.rank);
    if (c != 0) return c;
    c = b.hlc.compareTo(a.hlc); // nowsze najpierw
    if (c != 0) return c;
    c = _cmpBytes(a.author, b.author);
    if (c != 0) return c;
    return a.seq.compareTo(b.seq);
  });
  final out = <pb.SignedEvent>[];
  var used = 0;
  for (final c in cands) {
    final cost = wireCost(c.ev);
    if (maxBytes != 0 && used + cost > maxBytes) break;
    used += cost;
    out.add(c.ev);
  }
  return out;
}

bool _hopEq(pb.HopReport a, pb.HopReport b) =>
    bytesEqual(a.fromDevice, b.fromDevice) &&
    bytesEqual(a.toDevice, b.toDevice) &&
    a.atMs == b.atMs &&
    a.bytes == b.bytes &&
    a.events == b.events;

/// Magazyn zdarzeń SQLite (WAL, `synchronous = NORMAL`) z pamięcią rozmówców i raportów
/// przeskoków. Stany `Have` trzyma też w pamięci.
class EventStore {
  EventStore._(this._db) {
    _db.execute(_schema);
    _reloadHave();
    _loadPeers();
  }

  static const String _schema = '''
CREATE TABLE IF NOT EXISTS events (
  author      BLOB    NOT NULL,
  seq         INTEGER NOT NULL,
  hlc         INTEGER NOT NULL,
  kind        INTEGER NOT NULL,
  class       INTEGER NOT NULL,
  expires_ms  INTEGER NOT NULL,
  via         INTEGER NOT NULL,
  received_ms INTEGER NOT NULL,
  body        BLOB    NOT NULL,
  sig         BLOB    NOT NULL,
  PRIMARY KEY (author, seq)
);
CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value BLOB);
''';

  /// Otwiera (lub tworzy) bazę w pliku.
  static EventStore open(String path) {
    final db = sqlite3.open(path);
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');
    return EventStore._(db);
  }

  /// Baza w pamięci (testy, symulator).
  static EventStore openInMemory() => EventStore._(sqlite3.openInMemory());

  final Database _db;
  Have _have = Have();
  Have _mesh = Have();

  /// Tryb demo (krótsze TTL w `Node.emit`); domyślnie wyłączony. Jak w Rust leży w magazynie.
  bool demo = false;

  // Pamięć rozmówców i raportów przeskoków.
  final List<(Uint8List, Have)> _peers = [];
  final Queue<({int idx, Uint8List? from, pb.HopReport hop})> _hops = Queue();
  int _nextHop = 0;
  final Map<String, int> _cursors = {};

  void close() => _db.dispose();

  void _reloadHave() {
    final have = Have();
    final mesh = Have();
    for (final r in _db.select('SELECT author, seq, kind FROM events')) {
      final a = r['author'] as Uint8List;
      if (a.length != 8) continue;
      final s = r['seq'] as int;
      have.insert(a, s);
      if (scopeOfKind(r['kind'] as int) == Scope.mesh) mesh.insert(a, s);
    }
    _have = have;
    _mesh = mesh;
  }

  /// Zapisuje zdarzenie. `true` = nowe; duplikat (ten sam autor i `seq`) daje `false`.
  bool insert(Verified v, Via via, int nowMs) {
    final cls = v.scope == Scope.server ? 9 : v.cls;
    _db.execute(
      'INSERT OR IGNORE INTO events '
      '(author, seq, hlc, kind, class, expires_ms, via, received_ms, body, sig) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        v.author,
        v.seq,
        v.hlc.value.toInt(),
        v.kind,
        cls,
        expiresMs(v.hlc, v.ttlS),
        via.code,
        nowMs,
        Uint8List.fromList(v.raw.body),
        Uint8List.fromList(v.raw.sig),
      ],
    );
    if (_db.updatedRows == 0) return false;
    _have.insert(v.author, v.seq);
    if (scopeOfKind(v.kind) == Scope.mesh) _mesh.insert(v.author, v.seq);
    return true;
  }

  /// Wszystko, co zapisane (każdy zakres).
  Have have() => _have.clone();

  /// Stan tylko z zakresu mesh: to, co telefony wymieniają między sobą (skrót w `Hello`).
  Have meshHave() => _mesh.clone();

  int nextSeq(List<int> author) => (_have.rangesOf(author)?.max ?? 0) + 1;

  List<_Cand> _candidates(Have peer, int nowMs, bool direct) {
    final cands = <_Cand>[];
    final rows = _db.select(
      'SELECT author, seq, class, kind, hlc, body, sig FROM events '
      'WHERE class < 9 AND (expires_ms = 0 OR expires_ms > ?)',
      [nowMs],
    );
    for (final r in rows) {
      final author = r['author'] as Uint8List;
      if (author.length != 8) continue;
      final seq = r['seq'] as int;
      final kind = r['kind'] as int;
      if (peer.contains(author, seq) || (scopeOfKind(kind) == Scope.direct && !direct)) continue;
      final cls = r['class'] as int;
      cands.add(_Cand(
        cls,
        _rankOf(cls, kind),
        r['hlc'] as int,
        author,
        seq,
        pb.SignedEvent(body: r['body'] as Uint8List, sig: r['sig'] as Uint8List),
      ));
    }
    return cands;
  }

  /// Zakres mesh, niewygasłe, wg priorytetu (spec 03 §6), do `maxBytes` (0 = bez limitu;
  /// koszt zdarzenia = jego rozmiar na przewodzie wewnątrz `EventList`).
  List<pb.SignedEvent> missingFor(Have peerHave, int nowMs, int maxBytes) =>
      _pick(_candidates(peerHave, nowMs, false), maxBytes);

  /// Dla klienta bramy: zakres mesh ORAZ bezpośredni (stany magazynów idą autor → serwer),
  /// nigdy zakres serwer.
  List<pb.SignedEvent> missingForServer(Have serverHave, int nowMs, int maxBytes) =>
      _pick(_candidates(serverHave, nowMs, true), maxBytes);

  /// Ile zdarzeń czeka na serwer przy założeniu, że ma on [serverHave] (null = nic).
  int pendingForServer(Have? serverHave, int nowMs) =>
      _candidates(serverHave ?? Have(), nowMs, true).length;

  /// Rosnąco wg `(hlc, author, seq)`.
  void replay(void Function(StoredEvent e) f) {
    final rows = _db.select(
      'SELECT author, seq, class, kind, hlc, body, sig, via, received_ms FROM events '
      'ORDER BY hlc, author, seq',
    );
    for (final r in rows) {
      final body = r['body'] as Uint8List;
      final pb.EventBody eb;
      try {
        eb = pb.EventBody.fromBuffer(body);
      } catch (_) {
        continue;
      }
      final kind = r['kind'] as int;
      f(StoredEvent(
        author: r['author'] as Uint8List,
        seq: r['seq'] as int,
        hlc: Hlc(eb.hlc),
        ttlS: eb.ttlS,
        body: eb,
        cls: r['class'] as int,
        kind: kind,
        scope: scopeOfKind(kind),
        raw: pb.SignedEvent(body: body, sig: r['sig'] as Uint8List),
        via: Via.fromCode(r['via'] as int),
        receivedMs: r['received_ms'] as int,
      ));
    }
  }

  /// Usuwa zdarzenia autora o `seq > lastValidSeq` (po `KeyRevoked`).
  void purgeAuthorAfter(List<int> author, int lastValidSeq) {
    _db.execute('DELETE FROM events WHERE author = ? AND seq > ?', [Uint8List.fromList(author), lastValidSeq]);
    _reloadHave();
  }

  // ───────────── pamięć rozmówców ─────────────

  void _loadPeers() {
    final rows = _db.select("SELECT value FROM meta WHERE key = 'peers'");
    if (rows.isEmpty) return;
    try {
      final list = CodedBufferReader(rows.first['value'] as Uint8List);
      while (!list.isAtEnd()) {
        final tag = list.readTag();
        if (tag >> 3 != 1) {
          list.skipField(tag);
          continue;
        }
        final r = CodedBufferReader(Uint8List.fromList(list.readBytes()));
        Uint8List? dev;
        Have? have;
        while (!r.isAtEnd()) {
          final t = r.readTag();
          if (t >> 3 == 1) {
            dev = Uint8List.fromList(r.readBytes());
          } else if (t >> 3 == 2) {
            have = Have.fromProto(pb.Have.fromBuffer(r.readBytes()));
          } else {
            r.skipField(t);
          }
        }
        if (dev != null && dev.length == 8 && have != null) _peers.add((dev, have));
      }
    } catch (_) {
      _peers.clear(); // to tylko optymalizacja transferu
    }
  }

  void _persistPeers() {
    final w = CodedBufferWriter();
    for (final (d, h) in _peers) {
      final pm = CodedBufferWriter()
        ..writeField(1, PbFieldType.OY, d)
        ..writeField(2, PbFieldType.OY, h.toProto().writeToBuffer());
      w.writeField(1, PbFieldType.OY, pm.toBuffer());
    }
    _db.execute(
      "INSERT OR REPLACE INTO meta (key, value) VALUES ('peers', ?)",
      [w.toBuffer()],
    );
  }

  /// Zapamiętuje `Have` rozmówcy (16 ostatnich, najnowszy na końcu).
  void rememberPeer(Uint8List device, Have have) {
    _peers.removeWhere((p) => bytesEqual(p.$1, device));
    _peers.add((Uint8List.fromList(device), have.clone()));
    if (_peers.length > peerMemory) _peers.removeRange(0, _peers.length - peerMemory);
    _persistPeers();
  }

  Have? recallPeer(Uint8List device) {
    for (final p in _peers) {
      if (bytesEqual(p.$1, device)) return p.$2.clone();
    }
    return null;
  }

  /// Zapamiętany `Have`, którego skrót równa się [hash8].
  Have? recallByHash(List<int> hash8) {
    for (final p in _peers.reversed) {
      if (p.$2.hashEquals(hash8)) return p.$2.clone();
    }
    return null;
  }

  /// Ostatni rozmówca (do `known_peer_hash` w `Hello`, gdy rozmówca jest jeszcze nieznany).
  (Uint8List, Have)? lastPeer() => _peers.isEmpty ? null : (_peers.last.$1, _peers.last.$2.clone());

  int get peerCount => _peers.length;

  // ───────────── raporty przeskoków ─────────────

  /// Dopisuje raporty przeskoków (ostatnie 50). [from] = urządzenie, od którego przyszły
  /// (nie odsyłamy mu ich z powrotem). Duplikaty są pomijane.
  void pushHops(Iterable<pb.HopReport> hops, Uint8List? from) {
    for (final h in hops) {
      if (_hops.any((e) => _hopEq(e.hop, h))) continue;
      _hops.add((idx: _nextHop++, from: from, hop: h.deepCopy()));
      while (_hops.length > hopRing) {
        _hops.removeFirst();
      }
    }
  }

  /// Raporty, których [peer] jeszcze nie dostał (najwyżej 50); oznacza je jako przekazane.
  /// Nie wracają do urządzenia, które je przysłało ani które jest ich nadawcą/odbiorcą.
  List<pb.HopReport> hopsForPeer(Uint8List peer) {
    final key = byteKeyHex(peer);
    final cursor = _cursors[key];
    final out = <pb.HopReport>[
      for (final e in _hops)
        if ((cursor == null || e.idx > cursor) &&
            !(e.from != null && bytesEqual(e.from!, peer)) &&
            !bytesEqual(e.hop.fromDevice, peer) &&
            !bytesEqual(e.hop.toDevice, peer))
          e.hop.deepCopy(),
    ];
    if (_nextHop > 0) _cursors[key] = _nextHop - 1;
    return out;
  }
}
