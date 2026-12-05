import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Domyślnie testy renderują wszystko czcionką Ahem (1 em na znak), co zawyża szerokości
/// i dawałoby fałszywe przepełnienia. Ładujemy prawdziwy Inter, żeby test sprawdzał
/// realne wymiary. Używamy półgrubej odmiany (szerszej niż zwykła), czyli ostrożnie.
Future<void> loadInterForTests() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bytes = await File('assets/fonts/Inter-SemiBold.ttf').readAsBytes();
  final loader = FontLoader('Inter')..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}
