import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/transport/nearby/radio_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  const channel = MethodChannel('pl.sztafeta/radio');

  setUp(() {
    calls.clear();
    RadioChannel.instance.supportedOverride = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    RadioChannel.instance.supportedOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('otwieranie ustawień Bluetooth wywołuje kanał z rodzajem bluetooth', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(radioSettingsOpenerProvider)(RadioSetting.bluetooth);
    expect(calls.single.method, 'openSettings');
    expect(calls.single.arguments, {'kind': 'bluetooth'});
  });

  test('otwieranie ustawień lokalizacji wywołuje kanał z rodzajem location', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(radioSettingsOpenerProvider)(RadioSetting.location);
    expect(calls.single.arguments, {'kind': 'location'});
  });
}
