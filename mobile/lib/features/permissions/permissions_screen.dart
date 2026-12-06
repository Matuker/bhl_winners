import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../app/platform.dart';
import '../../ui/ui.dart';
import 'mesh_permissions.dart';

/// Ekran startowy: jeden przycisk, po odmowie lista braków i przycisk do ustawień systemu.
/// Tym samym dotknięciem prosi (na Androidzie 13+) o opcjonalną zgodę na powiadomienia.
class PermissionsScreen extends StatefulWidget {
  /// Wywoływane, gdy wszystkie uprawnienia są nadane.
  final VoidCallback onGranted;
  const PermissionsScreen({super.key, required this.onGranted});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> with WidgetsBindingObserver {
  MeshPermissionResult? _result;
  bool _busy = false;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recheck();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Powrót z ustawień systemu: sprawdź ponownie.
    if (state == AppLifecycleState.resumed) _recheck();
  }

  Future<void> _recheck() async {
    final r = await checkMeshPermissions();
    if (!mounted) return;
    setState(() => _result = r);
    if (r.granted) widget.onGranted();
  }

  Future<void> _request() async {
    setState(() => _busy = true);
    final r = await ensureMeshPermissions();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _asked = true;
      _result = r;
    });
    if (r.granted) widget.onGranted();
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final denied = r != null && !r.granted && _asked;
    // System nie pokaże już okna zgody: główną akcją staje się przejście do ustawień.
    final settingsFirst = denied && r.permanentlyDenied;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(SzSpace.s24, SzSpace.s24, SzSpace.s24, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Spacer(),
                          const Text('SZTAFETA', style: SzText.display),
                          const SizedBox(height: SzSpace.s24),
                          const _ReasonLine(
                            icon: Icons.bluetooth_outlined,
                            text:
                                'Do przekazywania danych między telefonami bez internetu potrzebne są '
                                'uprawnienia do Bluetooth i lokalizacji. Lokalizacja służy tylko do wykrywania '
                                'urządzeń w pobliżu.',
                          ),
                          if (!isIosPlatform) ...[
                            const SizedBox(height: SzSpace.s16),
                            const _ReasonLine(
                              icon: Icons.notifications_none_outlined,
                              text:
                                  'Zgoda na powiadomienia jest opcjonalna: dzięki niej komunikaty sztabu dotrą także '
                                  'wtedy, gdy aplikacja działa w tle.',
                              secondary: true,
                            ),
                          ],
                          if (denied) ...[const SizedBox(height: SzSpace.s24), _MissingList(missing: r.missing)],
                          const Spacer(),
                          const SizedBox(height: SzSpace.s24),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Akcje przypięte do dołu: po odmowie lista braków się przewija, przyciski zostają na ekranie.
            Padding(
              padding: const EdgeInsets.fromLTRB(SzSpace.s24, SzSpace.s12, SzSpace.s24, SzSpace.s24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BigActionButton(
                    label: 'Włącz łączność awaryjną',
                    icon: Icons.wifi_tethering,
                    variant: settingsFirst ? BigActionVariant.secondary : BigActionVariant.primary,
                    onPressed: _busy ? null : _request,
                  ),
                  if (denied) ...[
                    const SizedBox(height: SzSpace.s12),
                    BigActionButton(
                      label: 'Otwórz ustawienia systemu',
                      icon: Icons.settings_outlined,
                      variant: settingsFirst ? BigActionVariant.primary : BigActionVariant.secondary,
                      onPressed: openMeshAppSettings,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Linia „co i po co włączamy”: ikona i zdanie. Opcjonalne ([secondary]) przygaszone.
class _ReasonLine extends StatelessWidget {
  const _ReasonLine({required this.icon, required this.text, this.secondary = false});

  final IconData icon;
  final String text;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconTile(icon: icon, color: secondary ? SzColors.textSecondary : SzColors.accent),
        const SizedBox(width: SzSpace.s16),
        Expanded(
          child: Text(text, style: secondary ? SzText.body.copyWith(color: SzColors.textSecondary) : SzText.body),
        ),
      ],
    );
  }
}

/// Lista braków po odmowie: każdy brak z ikoną uprawnienia i znakiem „brak” (nie tylko kolor).
class _MissingList extends StatelessWidget {
  const _MissingList({required this.missing});

  final List<String> missing;

  /// Etykieta braku → uprawnienie (etykiety pochodzą z tych samych list co w `mesh_permissions.dart`).
  static final Map<String, Permission> _permissionByLabel = {
    for (final p in [...requiredMeshPermissions(0), ...iosMeshPermissions]) p.label: p.permission,
  };

  static IconData _getIcon(String label) => switch (_permissionByLabel[label]) {
    Permission.locationWhenInUse => Icons.location_on_outlined,
    Permission.nearbyWifiDevices => Icons.wifi_outlined,
    null => Icons.block_outlined,
    _ => Icons.bluetooth_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Surface(
      borderColor: SzColors.critical,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline, size: SzSize.icon, color: SzColors.critical),
              const SizedBox(width: SzSpace.s12),
              Expanded(
                child: Semantics(header: true, child: const Text('Brakuje:', style: SzText.bodyStrong)),
              ),
            ],
          ),
          ...missing.map(
            (label) => Padding(
              padding: const EdgeInsets.only(top: SzSpace.s12),
              child: Row(
                children: [
                  IconTile(icon: _getIcon(label), color: SzColors.critical),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(child: Text(label, style: SzText.body)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
