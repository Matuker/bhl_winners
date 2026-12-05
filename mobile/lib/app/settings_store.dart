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
/// żeby przerwany zapis nie zostawił uciętego pliku).
class FileKeyValueStore implements KeyValueStore {
  FileKeyValueStore(this.path) {
    final f = File(path);
    if (f.existsSync()) {
      try {
        final j = jsonDecode(f.readAsStringSync());
        if (j is Map) {
          for (final e in j.entries) {
            if (e.value is String) _m[e.key as String] = e.value as String;
          }
        }
      } on FormatException {
        // uszkodzony plik: zaczynamy od pustego (klucz powstanie od nowa)
      }
    }
  }

  final String path;
  final Map<String, String> _m = {};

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
  }
}
