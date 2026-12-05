// Trwałe ustawienia urządzenia (klucz, adres serwera, tryb, sąsiedzi LAN): prosty magazyn klucz → tekst.
// Plik JSON w katalogu aplikacji albo pamięć (testy, tryb bez dysku). Bez nowych pakietów.

import 'dart:convert';
import 'dart:io';

abstract class KeyValueStore {
  String? get(String key);
  void set(String key, String value);
  void remove(String key);
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _m = {};

  @override
  String? get(String key) => _m[key];

  @override
  void set(String key, String value) => _m[key] = value;

  @override
  void remove(String key) => _m.remove(key);
}

/// Plik JSON; każdy zapis jest od razu zapisywany na dysk (przez plik tymczasowy i zamianę nazwy,
/// żeby przerwany zapis nie zostawił uciętego pliku). Po każdym zapisie obok leży kopia
/// ostatniego dobrego stanu (`<plik>.bak`). Uszkodzony plik nie jest po cichu podmieniany:
/// zostaje zachowany jako `<plik>.uszkodzony-<czas>`, ustawienia wracają z kopii (o ile jest
/// czytelna), a przyczynę opisuje [loadProblem].
class FileKeyValueStore implements KeyValueStore {
  FileKeyValueStore(this.path) {
    final f = File(path);
    if (!f.existsSync()) return;
    if (_load(f)) return;
    // Uszkodzony plik: zachowujemy go do analizy zamiast nadpisać.
    final saved = '$path.uszkodzony-${DateTime.now().millisecondsSinceEpoch}';
    try {
      f.renameSync(saved);
    } on FileSystemException {
      // nie da się przenieść: zostaje na miejscu i zostanie nadpisany dopiero przy zapisie
    }
    _m.clear();
    final bak = File('$path.bak');
    if (bak.existsSync() && _load(bak)) {
      loadProblem = 'Plik ustawień był uszkodzony (kopia: $saved); przywrócono ostatni dobry stan.';
      _flush();
    } else {
      loadProblem = 'Plik ustawień był uszkodzony (kopia: $saved) i nie ma czytelnej kopii zapasowej; '
          'ustawienia, w tym klucz urządzenia, powstaną od nowa.';
    }
  }

  /// Wczytuje plik JSON do pamięci; `false`, gdy nie jest obiektem JSON.
  bool _load(File f) {
    try {
      final j = jsonDecode(f.readAsStringSync());
      if (j is! Map) return false;
      for (final e in j.entries) {
        if (e.value is String) _m[e.key as String] = e.value as String;
      }
      return true;
    } on FormatException {
      return false;
    }
  }

  final String path;
  final Map<String, String> _m = {};

  /// Opis problemu z wczytaniem ustawień (`null` = wszystko w porządku); do pokazania użytkownikowi.
  String? loadProblem;

  @override
  String? get(String key) => _m[key];

  @override
  void set(String key, String value) {
    _m[key] = value;
    _flush();
  }

  @override
  void remove(String key) {
    if (_m.remove(key) != null) _flush();
  }

  void _flush() {
    final tmp = File('$path.tmp');
    tmp.writeAsStringSync(jsonEncode(_m), flush: true);
    tmp.renameSync(path);
    File(path).copySync('$path.bak');
  }
}
