import 'package:flutter/material.dart';

import 'mesh_permissions.dart';

/// Ekran startowy: jeden przycisk, po odmowie lista braków i przycisk do ustawień systemu.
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
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const Text('SZTAFETA', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              const Text(
                'Do przekazywania danych między telefonami bez internetu potrzebne są '
                'uprawnienia do Bluetooth i lokalizacji. Lokalizacja służy tylko do wykrywania '
                'urządzeń w pobliżu.',
                style: TextStyle(fontSize: 18, height: 1.35),
              ),
              const SizedBox(height: 24),
              if (denied) ...[
                const Text('Brakuje:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final m in r.missing)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text('• $m', style: const TextStyle(fontSize: 17)),
                  ),
                const SizedBox(height: 20),
              ],
              SizedBox(
                height: 60,
                child: FilledButton(
                  onPressed: _busy ? null : _request,
                  child: const Text('Włącz łączność awaryjną', style: TextStyle(fontSize: 20)),
                ),
              ),
              if (denied) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 54,
                  child: OutlinedButton(
                    onPressed: openMeshAppSettings,
                    child: const Text('Otwórz ustawienia systemu', style: TextStyle(fontSize: 18)),
                  ),
                ),
              ],
              const Spacer(flex: 2),
            ],
          ),
        ),
      ),
    );
  }
}
