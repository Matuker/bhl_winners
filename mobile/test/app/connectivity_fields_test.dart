// M10: pola „adres serwera” i „sąsiad LAN” w ekranie łączności są aktywne i wołają repozytorium.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/features/connectivity/connectivity_screen.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/ui/theme.dart';

import '../test_fonts.dart';

class _Repo extends MockRepository {
  final servers = <String>[];
  final peers = <String>[];

  @override
  Future<void> setServerAddress(String url) async => servers.add(url);

  @override
  Future<void> addManualLanPeer(String hostPort) async {
    if (!hostPort.contains(':')) throw const FormatException('Podaj adres w postaci host:port');
    peers.add(hostPort);
  }
}

void main() {
  setUpAll(loadInterForTests);

  testWidgets('adres serwera i sąsiad LAN wołają setServerAddress / addManualLanPeer', (tester) async {
    final repo = _Repo();
    tester.view.physicalSize = const Size(360, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(repo),
        syncStatusProvider.overrideWith((ref) => Stream.value(const SyncStatus(serverAddress: 'http://10.0.2.2:8080'))),
      ],
      child: MaterialApp(theme: buildSztafetaTheme(), home: const ConnectivityScreen()),
    ));
    await tester.pump();
    await tester.pump();

    // pole serwera pokazuje zapamiętany adres
    expect(find.widgetWithText(TextField, 'http://10.0.2.2:8080'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'http://10.0.2.2:8080'), 'http://192.168.0.10:8080');
    await tester.tap(find.byTooltip('Zapisz: Adres serwera'));
    await tester.pump();
    expect(repo.servers, ['http://192.168.0.10:8080']);
    expect(find.text('Zapisano'), findsOneWidget);

    final lan = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Ręczny adres sąsiada (LAN)');
    await tester.enterText(lan, 'bez-portu');
    await tester.tap(find.byTooltip('Zapisz: Ręczny adres sąsiada (LAN)'));
    await tester.pump();
    expect(repo.peers, isEmpty);
    expect(find.text('Podaj adres w postaci host:port'), findsOneWidget);

    await tester.enterText(lan, '192.168.0.23:47500');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(repo.peers, ['192.168.0.23:47500']);
    expect(find.text('Dodano: 192.168.0.23:47500'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
