// Riverpod: jedyne miejsce, gdzie ekrany dostają repozytorium i tożsamość.
// Domyślnie mocki; main.dart (a później SyncEngine/LiveRepository) je podpina.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contracts/app_repository.dart';
import '../contracts/identity_service.dart';
import '../contracts/models.dart';
import '../mock/mock_repository.dart';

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

/// Otwiera systemowe ustawienie radia. Domyślnie nic nie robi: intencje systemowe
/// Androida (ACTION_BLUETOOTH_SETTINGS, ACTION_LOCATION_SOURCE_SETTINGS) wymagają
/// kodu platformowego albo pakietu spoza zamrożonej listy. Podmienia je paczka łączności.
final radioSettingsOpenerProvider = Provider<Future<void> Function(RadioSetting)>(
  (ref) => (setting) async {},
);
