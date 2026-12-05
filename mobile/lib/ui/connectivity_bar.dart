import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../contracts/models.dart';
import 'big_action_button.dart';
import 'labels.dart';
import 'tokens.dart';

/// Pasek łączności na górze każdego ekranu (07 §5 i §8). Czyta `SyncStatus`
/// z repozytorium; dotknięcie wywołuje `onTap` (otwiera ekran łączności).
class ConnectivityBar extends ConsumerWidget {
  const ConnectivityBar({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider).value;
    final open = ref.read(radioSettingsOpenerProvider);
    return ConnectivityBarView(
      status: status ?? const SyncStatus(),
      onTap: onTap,
      onEnableBluetooth: () => open(RadioSetting.bluetooth),
      onEnableLocation: () => open(RadioSetting.location),
    );
  }
}

/// Czysty widok paska (bez Riverpoda): używany też we wzorniku.
class ConnectivityBarView extends StatelessWidget {
  const ConnectivityBarView({
    super.key,
    required this.status,
    this.now,
    this.onTap,
    this.onEnableBluetooth,
    this.onEnableLocation,
  });

  final SyncStatus status;
  final DateTime? now;
  final VoidCallback? onTap;
  final VoidCallback? onEnableBluetooth;
  final VoidCallback? onEnableLocation;

  /// „Serwer: 2 min temu · W pobliżu: 3 · Do wysłania: 4” albo, w trybie samolotowym,
  /// „Tryb samolotowy · Bluetooth włączony · W pobliżu: 2”.
  static String summary(SyncStatus s, DateTime now) {
    if (s.airplaneMode) {
      return s.bluetoothOn
          ? 'Tryb samolotowy · Bluetooth włączony · W pobliżu: ${s.peersInRange}'
          : 'Tryb samolotowy · Bluetooth wyłączony';
    }
    final String server;
    if (s.serverCut) {
      server = 'odcięty';
    } else if (s.lastServerContact == null) {
      server = 'brak kontaktu';
    } else {
      final age = formatAge(now.difference(s.lastServerContact!));
      server = age == 'teraz' ? age : '$age temu';
    }
    return 'Serwer: $server · W pobliżu: ${s.peersInRange} · Do wysłania: ${s.pendingOut}';
  }

  @override
  Widget build(BuildContext context) {
    final clock = now ?? DateTime.now();
    final text = summary(status, clock);
    final IconData icon = status.airplaneMode
        ? Icons.flight_outlined
        : (status.serverCut || status.lastServerContact == null)
            ? Icons.cloud_off_outlined
            : Icons.cloud_done_outlined;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: SzColors.surface,
          shape: const Border(bottom: BorderSide(color: SzColors.border, width: SzSize.border)),
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: SzSize.touch),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s8),
                child: Row(
                  children: [
                    Icon(icon, size: 20, color: SzColors.textSecondary),
                    const SizedBox(width: SzSpace.s12),
                    Expanded(child: Text(text, style: SzText.label.copyWith(color: SzColors.text))),
                    if (onTap != null)
                      const Icon(Icons.chevron_right, size: 20, color: SzColors.textSecondary),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!status.bluetoothOn)
          _RadioBanner(
            text: 'Włącz Bluetooth, żeby przekazywać dane',
            buttonLabel: 'Włącz Bluetooth',
            icon: Icons.bluetooth_disabled_outlined,
            onPressed: onEnableBluetooth,
          ),
        if (!status.locationOn)
          _RadioBanner(
            text: 'Włącz lokalizację, żeby wykrywać urządzenia w pobliżu',
            buttonLabel: 'Włącz lokalizację',
            icon: Icons.location_off_outlined,
            onPressed: onEnableLocation,
          ),
      ],
    );
  }
}

class _RadioBanner extends StatelessWidget {
  const _RadioBanner({
    required this.text,
    required this.buttonLabel,
    required this.icon,
    required this.onPressed,
  });

  final String text;
  final String buttonLabel;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: SzColors.surface,
        border: Border(bottom: BorderSide(color: SzColors.warning, width: SzSize.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(SzSpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: SzSize.icon, color: SzColors.warning),
                const SizedBox(width: SzSpace.s12),
                Expanded(child: Text(text, style: SzText.bodyStrong)),
              ],
            ),
            const SizedBox(height: SzSpace.s12),
            BigActionButton(
              label: buttonLabel,
              onPressed: onPressed,
              variant: BigActionVariant.secondary,
            ),
          ],
        ),
      ),
    );
  }
}
