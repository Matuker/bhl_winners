// Riverpod: jedyne miejsce, gdzie ekrany dostają repozytorium i tożsamość.
// Domyślne wartości to dane wzorcowe (testy ekranów); `main.dart` przez `bootApp` (app/boot.dart)
// podstawia stos produkcyjny: węzeł z SQLite, `LiveRepository`, `SyncEngine`, `DeviceIdentityService`.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contracts/app_repository.dart';
import '../contracts/identity_service.dart';
import '../contracts/models.dart';
import '../mock/mock_repository.dart';
import '../routing/road_graph.dart' show RoadGraph;
import '../transport/nearby/radio_channel.dart';
import 'app_stack.dart';

/// Stos produkcyjny (węzeł, silnik synchronizacji, źródło pozycji); `null` w trybie wzorcowym
/// (`MOCK=true`) i w testach ekranów.
final appStackProvider = Provider<AppStack?>((ref) => null);

/// Graf drogowy offline (podkład mapy ekranów); `null` = brak grafu (mapa pokazuje komunikat).
final roadGraphProvider = Provider<RoadGraph?>((ref) => null);

final identityServiceProvider = Provider<IdentityService>((ref) => MockIdentityService());

final appRepositoryProvider = Provider<AppRepository>(
  (ref) => MockRepository(identityService: ref.watch(identityServiceProvider)),
);

/// Bieżąca tożsamość: rola jest NADANA przez sztab; bez nadania mieszkaniec.
final identityProvider = StreamProvider<Identity>(
  (ref) => ref.watch(identityServiceProvider).identity,
);

// ── Strumienie repozytorium jako providery (skróty dla ekranów) ──

final syncStatusProvider = StreamProvider<SyncStatus>(
  (ref) => ref.watch(appRepositoryProvider).syncStatus,
);
final sitesProvider = StreamProvider<List<SiteVM>>(
  (ref) => ref.watch(appRepositoryProvider).sites,
);
final announcementsProvider = StreamProvider<List<AnnouncementVM>>(
  (ref) => ref.watch(appRepositoryProvider).announcements,
);
final obstructionsProvider = StreamProvider<List<ObstructionVM>>(
  (ref) => ref.watch(appRepositoryProvider).obstructions,
);
final myPositionProvider = StreamProvider<GeoPoint?>(
  (ref) => ref.watch(appRepositoryProvider).myPosition,
);
final mySiteProvider = StreamProvider<SiteVM?>(
  (ref) => ref.watch(appRepositoryProvider).mySite,
);
final myNeedsProvider = StreamProvider<List<NeedVM>>(
  (ref) => ref.watch(appRepositoryProvider).myNeeds,
);
final queueProvider = StreamProvider<List<QueueItemVM>>(
  (ref) => ref.watch(appRepositoryProvider).queue,
);
final proposalsProvider = StreamProvider<List<ProposalVM>>(
  (ref) => ref.watch(appRepositoryProvider).proposals,
);
final currentRouteProvider = StreamProvider<RouteVM?>(
  (ref) => ref.watch(appRepositoryProvider).currentRoute,
);
final rerouteProposalProvider = StreamProvider<RerouteVM?>(
  (ref) => ref.watch(appRepositoryProvider).rerouteProposal,
);
final myStockProvider = StreamProvider<List<StockVM>>(
  (ref) => ref.watch(appRepositoryProvider).myStock,
);
final pickupsProvider = StreamProvider<List<PickupVM>>(
  (ref) => ref.watch(appRepositoryProvider).pickups,
);

/// Ustawienia radia, które aplikacja potrafi otworzyć jednym dotknięciem (07 §8).
enum RadioSetting { bluetooth, location }

/// Otwiera systemowe ustawienie radia: na Androidzie intencje `ACTION_BLUETOOTH_SETTINGS`
/// i `ACTION_LOCATION_SOURCE_SETTINGS` (kanał `pl.sztafeta/radio` w `MainActivity.kt`); na innych
/// platformach nic nie robi.
final radioSettingsOpenerProvider = Provider<Future<void> Function(RadioSetting)>(
  (ref) => (setting) => RadioChannel.instance.openSettings(switch (setting) {
        RadioSetting.bluetooth => 'bluetooth',
        RadioSetting.location => 'location',
      }),
);
