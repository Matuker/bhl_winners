import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/contracts/app_repository.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/mock/mock_repository.dart';
import 'package:sztafeta/ui/theme.dart';

/// Repozytorium rejestrujące wywołania metod ZAPISU; odczyty przekazuje do mocka.
class RecordingRepository implements AppRepository {
  RecordingRepository(this.inner);

  final AppRepository inner;
  final List<String> writes = [];

  @override
  Stream<Identity> get identity => inner.identity;
  @override
  Stream<SyncStatus> get syncStatus => inner.syncStatus;
  @override
  Stream<List<SiteVM>> get sites => inner.sites;
  @override
  Stream<List<AnnouncementVM>> get announcements => inner.announcements;
  @override
  Stream<List<ObstructionVM>> get obstructions => inner.obstructions;
  @override
  Stream<GeoPoint?> get myPosition => inner.myPosition;
  @override
  Stream<SiteVM?> get mySite => inner.mySite;
  @override
  Stream<List<NeedVM>> get myNeeds => inner.myNeeds;
  @override
  Stream<List<QueueItemVM>> get queue => inner.queue;
  @override
  Stream<List<ProposalVM>> get proposals => inner.proposals;
  @override
  Stream<RouteVM?> get currentRoute => inner.currentRoute;
  @override
  Stream<RerouteVM?> get rerouteProposal => inner.rerouteProposal;
  @override
  Stream<List<StockVM>> get myStock => inner.myStock;
  @override
  Stream<List<PickupVM>> get pickups => inner.pickups;

  Future<void> _w(String name, Future<void> Function() f) {
    writes.add(name);
    return f();
  }

  @override
  Future<void> setMyStatus(Availability avail, List<Product> lacking, String note, {int? freePlaces}) =>
      _w('setMyStatus', () => inner.setMyStatus(avail, lacking, note, freePlaces: freePlaces));
  @override
  Future<void> reportNeed({
    required Product product,
    required int qty,
    required int lastsMin,
    bool lifeThreat = false,
    int ratePerH = 0,
    String note = '',
  }) =>
      _w('reportNeed', () => inner.reportNeed(product: product, qty: qty, lastsMin: lastsMin));
  @override
  Future<void> confirmDelivery(int orderId, {required int qtyReceived, int lastsMin = 0}) =>
      _w('confirmDelivery', () => inner.confirmDelivery(orderId, qtyReceived: qtyReceived));
  @override
  Future<void> answerProposal(int proposalId, bool accept) =>
      _w('answerProposal', () => inner.answerProposal(proposalId, accept));
  @override
  Future<void> progress(int orderId, Stage stage) => _w('progress', () => inner.progress(orderId, stage));
  @override
  Future<void> reportObstruction({ObstructionKind kind = ObstructionKind.blocked, GeoPoint? at}) =>
      _w('reportObstruction', () => inner.reportObstruction(kind: kind, at: at));
  @override
  Future<void> voteObstruction(int edgeId, {required bool passable}) =>
      _w('voteObstruction', () => inner.voteObstruction(edgeId, passable: passable));
  @override
  Future<void> answerReroute(bool accept) => _w('answerReroute', () => inner.answerReroute(accept));
  @override
  Future<void> setStock(Product product, int qty) => _w('setStock', () => inner.setStock(product, qty));
  @override
  Future<void> setSyncMode(SyncMode mode) => _w('setSyncMode', () => inner.setSyncMode(mode));
  @override
  Future<void> setServerCut(bool cut) => _w('setServerCut', () => inner.setServerCut(cut));
  @override
  Future<void> injectFake(FakeVariant variant) => _w('injectFake', () => inner.injectFake(variant));
  @override
  Future<void> setDriveSimulation(bool on) => _w('setDriveSimulation', () => inner.setDriveSimulation(on));

  @override
  Future<void> setServerAddress(String url) => _w('setServerAddress', () => inner.setServerAddress(url));

  @override
  Future<void> addManualLanPeer(String hostPort) => _w('addManualLanPeer', () => inner.addManualLanPeer(hostPort));
}

class Env {
  Env() : identityService = MockIdentityService() {
    repo = RecordingRepository(MockRepository(identityService: identityService));
  }

  final MockIdentityService identityService;
  late final RecordingRepository repo;

  List<Override> get overrides => [
        identityServiceProvider.overrideWithValue(identityService),
        appRepositoryProvider.overrideWithValue(repo),
      ];
}

/// 360 dp szerokości, skala tekstu 1,3: najgorszy przypadek z wymagań.
Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen,
  Env env, {
  bool scaffold = true,
  double height = 780,
  List<Override> extra = const [],
}) async {
  tester.view.physicalSize = Size(360, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [...env.overrides, ...extra],
      child: MaterialApp(
        theme: buildSztafetaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: scaffold ? Scaffold(body: screen) : screen,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}
