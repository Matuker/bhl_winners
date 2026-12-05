import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/background_relay.dart';
import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';
import '../activation/demo_activation_screen.dart';
import 'rejection_labels.dart';

/// Łączność i diagnostyka: wspólna dla wszystkich ról (07 §6). Ekran pełny (ze Scaffold).
class ConnectivityScreen extends ConsumerStatefulWidget {
  const ConnectivityScreen({super.key});

  @override
  ConsumerState<ConnectivityScreen> createState() => _ConnectivityScreenState();
}

class _ConnectivityScreenState extends ConsumerState<ConnectivityScreen> {
  // Kontrakt nie wystawia stanu symulacji jazdy, więc pamiętamy go lokalnie.
  bool _drive = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(syncStatusProvider).value ?? const SyncStatus();
    final repo = ref.read(appRepositoryProvider);
    final open = ref.read(radioSettingsOpenerProvider);
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(title: const Text('Łączność')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: SzSpace.s32),
        children: [
          if (!s.bluetoothOn)
            _Banner(
              icon: Icons.bluetooth_disabled_outlined,
              text: 'Włącz Bluetooth, żeby przekazywać dane',
              buttonLabel: 'Włącz Bluetooth',
              onPressed: () => open(RadioSetting.bluetooth),
            ),
          if (!s.locationOn)
            _Banner(
              icon: Icons.location_off_outlined,
              text: 'Włącz lokalizację, żeby wykrywać urządzenia w pobliżu',
              buttonLabel: 'Włącz lokalizację',
              onPressed: () => open(RadioSetting.location),
            ),
          const SectionHeader('Połączenie'),
          InfoRow(
            label: 'Ostatni kontakt z serwerem',
            icon: Icons.cloud_outlined,
            value: _serverText(s, now),
          ),
          InfoRow(
            label: 'Urządzenia w pobliżu',
            icon: Icons.devices_outlined,
            value: '${s.peersInRange}',
          ),
          InfoRow(
            label: 'Zdarzenia do wysłania',
            icon: Icons.upload_outlined,
            value: '${s.pendingOut}',
          ),
          InfoRow(
            label: 'Różnica zegara względem serwera',
            icon: Icons.schedule_outlined,
            value: _skewText(s.clockSkewMs),
          ),
          const SectionHeader('Radio'),
          InfoRow(
            label: 'Tryb samolotowy',
            icon: Icons.flight_outlined,
            value: s.airplaneMode ? 'Włączony (działamy przez Bluetooth)' : 'Wyłączony',
          ),
          InfoRow(
            label: 'Bluetooth',
            icon: Icons.bluetooth_outlined,
            value: s.bluetoothOn ? 'Włączony' : 'Wyłączony',
          ),
          InfoRow(
            label: 'Lokalizacja',
            icon: Icons.location_on_outlined,
            value: s.locationOn ? 'Włączona' : 'Wyłączona',
          ),
          InfoRow(
            label: 'Praca w tle',
            icon: Icons.sync_outlined,
            value: (ref.watch(relayRunningProvider).value ?? false) ? 'włączona' : 'wyłączona',
          ),
          const SectionHeader('Przesłane dane'),
          InfoRow(
            label: 'Na łączu (odebrane / wysłane)',
            icon: Icons.swap_vert_outlined,
            value: '${formatBytes(s.bytesIn)} / ${formatBytes(s.bytesOut)}',
          ),
          InfoRow(
            label: 'Przed kompresją',
            icon: Icons.compress_outlined,
            value: formatBytes(s.rawBytes),
          ),
          InfoRow(
            label: 'Odpowiednik JSON',
            icon: Icons.data_object_outlined,
            value: formatBytes(s.jsonEquivBytes),
          ),
          const SectionHeader('Odrzucone komunikaty'),
          if (rejectedTotal(s.rejected) == 0)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s8),
              child: Text('Nic nie odrzucono.', style: SzText.body),
            )
          else
            for (final e in s.rejected.entries.where((e) => e.value > 0))
              InfoRow(
                label: 'Przyczyna',
                icon: Icons.gpp_bad_outlined,
                value: '${rejectionLabel(e.key)}: ${e.value}',
              ),
          if (ref.watch(appStackProvider)?.settingsProblem != null)
            const InfoRow(
              label: 'Ustawienia',
              icon: Icons.info_outline,
              value: 'Plik ustawień był uszkodzony i został odłożony na bok; przywrócono ustawienia domyślne.',
            ),
          const SectionHeader('Tryb energii'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
            child: Column(
              children: [
                for (final m in SyncMode.values) ...[
                  _ModeOption(
                    label: syncModeLabel(m),
                    detail: _modeDetail(m),
                    selected: s.mode == m,
                    onTap: () => repo.setSyncMode(m),
                  ),
                  const SizedBox(height: SzSpace.s8),
                ],
              ],
            ),
          ),
          _DemoSection(
            status: s,
            drive: _drive,
            onDrive: (v) {
              setState(() => _drive = v);
              repo.setDriveSimulation(v);
            },
          ),
        ],
      ),
    );
  }

  static String _serverText(SyncStatus s, DateTime now) {
    if (s.serverCut) return 'Odcięty (demo)';
    final at = s.lastServerContact;
    if (at == null) return 'Brak kontaktu';
    final age = formatAge(now.difference(at));
    return age == 'teraz' ? 'Teraz' : '$age temu';
  }

  static String _skewText(int ms) {
    if (ms == 0) return 'Nieznana';
    final sign = ms > 0 ? '+' : '−';
    final abs = ms.abs();
    if (abs < 1000) return '$sign$abs ms';
    return '$sign${(abs / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';
  }

  static String _modeDetail(SyncMode m) => switch (m) {
        SyncMode.demo => 'Mesh ciągle, serwer co 3 s',
        SyncMode.normal => 'Okno mesh 15 s co minutę, serwer co 30 s',
        SyncMode.saver => 'Okno mesh 10 s co 5 min, serwer co 2 min',
      };
}

/// „18,0 KB”, „2,1 MB”, „512 B”.
String formatBytes(int n) {
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1).replaceAll('.', ',')} KB';
  return '${(n / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.text,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String text;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s16, SzSpace.s16, 0),
      child: Surface(
        borderColor: SzColors.warning,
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
            BigActionButton(label: buttonLabel, onPressed: onPressed, variant: BigActionVariant.secondary),
          ],
        ),
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Tryb energii: $label',
      excludeSemantics: true,
      child: Material(
        color: SzColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: SzRadius.normalAll,
          side: BorderSide(color: selected ? SzColors.accent : SzColors.border, width: SzSize.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s12),
              child: Row(
                children: [
                  Icon(
                    selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    size: SzSize.icon,
                    color: selected ? SzColors.accent : SzColors.textSecondary,
                  ),
                  const SizedBox(width: SzSpace.s16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: SzText.bodyStrong),
                        Text(detail, style: SzText.caption),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sekcja demo: wyraźnie oddzielona ramką i podpisana „Demo”.
class _DemoSection extends ConsumerWidget {
  const _DemoSection({required this.status, required this.drive, required this.onDrive});

  final SyncStatus status;
  final bool drive;
  final ValueChanged<bool> onDrive;

  static String _fakeLabel(FakeVariant v) => switch (v) {
        FakeVariant.badSignature => 'Zły podpis',
        FakeVariant.unknownAuthor => 'Nieznany autor',
        FakeVariant.unauthorized => 'Brak uprawnień',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(appRepositoryProvider);
    final identity = ref.read(identityServiceProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(SzSpace.s16, SzSpace.s32, SzSpace.s16, 0),
      child: Surface(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(SzSpace.s16),
              child: Row(
                children: [
                  const Icon(Icons.science_outlined, size: SzSize.icon, color: SzColors.textSecondary),
                  const SizedBox(width: SzSpace.s12),
                  Expanded(
                    child: Semantics(header: true, child: const Text('Demo', style: SzText.title)),
                  ),
                ],
              ),
            ),
            const Divider(),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
              title: const Text('Odetnij serwer', style: SzText.body),
              subtitle: const Text('Telefon działa tylko przez sąsiadów', style: SzText.caption),
              value: status.serverCut,
              onChanged: (v) => repo.setServerCut(v),
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
              title: const Text('Symulacja jazdy po trasie (×20)', style: SzText.body),
              value: drive,
              onChanged: onDrive,
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(SzSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Wyślij fałszywkę do sąsiadów', style: SzText.bodyStrong),
                  const SizedBox(height: SzSpace.s12),
                  for (final v in FakeVariant.values) ...[
                    BigActionButton(
                      label: _fakeLabel(v),
                      icon: Icons.gpp_maybe_outlined,
                      variant: BigActionVariant.secondary,
                      onPressed: () {
                        repo.injectFake(v);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Wysłano fałszywkę: ${_fakeLabel(v).toLowerCase()}')),
                        );
                      },
                    ),
                    const SizedBox(height: SzSpace.s8),
                  ],
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(SzSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AddressField(
                    label: 'Adres serwera',
                    hint: 'np. http://192.168.0.10:8080',
                    helper: 'Puste pole wyłącza serwer. Adres jest zapamiętany.',
                    initial: status.serverAddress,
                    onSubmit: repo.setServerAddress,
                  ),
                  const SizedBox(height: SzSpace.s16),
                  _AddressField(
                    label: 'Ręczny adres sąsiada (LAN)',
                    hint: 'np. 192.168.0.23:47475',
                    helper: 'Gdy sieć blokuje rozgłoszenia: host:port sąsiada.',
                    initial: '',
                    clearOnSubmit: true,
                    onSubmit: repo.addManualLanPeer,
                  ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(SzSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BigActionButton(
                    label: 'Aktywacja demo',
                    icon: Icons.badge_outlined,
                    variant: BigActionVariant.secondary,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const DemoActivationScreen()),
                    ),
                  ),
                  const SizedBox(height: SzSpace.s8),
                  BigActionButton(
                    label: 'Reset urządzenia',
                    icon: Icons.restart_alt_outlined,
                    variant: BigActionVariant.danger,
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Zresetować urządzenie?'),
                          content: const Text(
                            'Skasuje klucz i lokalny dziennik. Telefon wróci do roli mieszkańca.',
                          ),
                          actions: [
                            TextButton(
                              style: TextButton.styleFrom(minimumSize: const Size(SzSize.touch, SzSize.touch)),
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('Anuluj'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(minimumSize: const Size(SzSize.touch, SzSize.touch)),
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('Resetuj'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      await identity.resetDevice();
                      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pole adresu z przyciskiem „Zapisz”. Błąd adresu (`FormatException`) pokazuje pod polem.
class _AddressField extends StatefulWidget {
  const _AddressField({
    required this.label,
    required this.hint,
    required this.helper,
    required this.initial,
    required this.onSubmit,
    this.clearOnSubmit = false,
  });

  final String label;
  final String hint;
  final String helper;

  /// Wartość z zapamiętanego stanu; pole ją przejmuje, dopóki użytkownik niczego nie wpisał.
  final String initial;
  final Future<void> Function(String) onSubmit;
  final bool clearOnSubmit;

  @override
  State<_AddressField> createState() => _AddressFieldState();
}

class _AddressFieldState extends State<_AddressField> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);
  bool _edited = false;
  String? _error;
  String? _done;

  @override
  void didUpdateWidget(_AddressField old) {
    super.didUpdateWidget(old);
    if (!_edited && widget.initial != old.initial) _c.text = widget.initial;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _c.text.trim();
    try {
      await widget.onSubmit(text);
      if (!mounted) return;
      setState(() {
        _error = null;
        _done = widget.clearOnSubmit ? 'Dodano: $text' : (text.isEmpty ? 'Serwer wyłączony' : 'Zapisano');
        _edited = false;
        if (widget.clearOnSubmit) _c.clear();
      });
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      style: SzText.body,
      keyboardType: TextInputType.url,
      autocorrect: false,
      onChanged: (_) => setState(() {
        _edited = true;
        _error = null;
        _done = null;
      }),
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        helperText: _done ?? widget.helper,
        errorText: _error,
        suffixIcon: IconButton(
          tooltip: 'Zapisz: ${widget.label}',
          constraints: const BoxConstraints(minWidth: SzSize.touch, minHeight: SzSize.touch),
          icon: const Icon(Icons.check),
          onPressed: _submit,
        ),
      ),
    );
  }
}
