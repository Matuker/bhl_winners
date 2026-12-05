import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/settings_store.dart';

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sztafeta_settings_');
    path = '${dir.path}${Platform.pathSeparator}settings.json';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  int corruptCopies() => dir.listSync().where((e) => e.path.contains('uszkodzony')).length;

  test('uszkodzony plik z kopią zapasową: ustawienia wracają, uszkodzony plik zostaje zachowany', () {
    FileKeyValueStore(path).set('a', '1');
    File(path).writeAsStringSync('{"a": "');
    final s = FileKeyValueStore(path);
    expect(s.get('a'), '1');
    expect(s.loadProblem, isNotNull);
    expect(corruptCopies(), 1);
  });

  test('uszkodzony plik bez kopii: ustawienia puste, ale problem zgłoszony i plik zachowany', () {
    File(path).writeAsStringSync('{"a": "');
    final s = FileKeyValueStore(path);
    expect(s.get('a'), isNull);
    expect(s.loadProblem, contains('nie ma czytelnej kopii'));
    expect(corruptCopies(), 1);
  });

  test('poprawny plik: brak zgłoszenia problemu', () {
    FileKeyValueStore(path).set('a', '1');
    expect(FileKeyValueStore(path).loadProblem, isNull);
  });
}
