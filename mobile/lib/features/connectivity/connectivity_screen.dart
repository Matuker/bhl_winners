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
    final backgroundOn = ref.watch(relayRunningProvider).value ?? false;
    final settingsBroken = ref.watch(appStackProvider.select((stack) => stack?.settingsProblem != null));

    return Scaffold(
      appBar: const InnerScreenHeader(title: 'Łączność'),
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
          const _Section('Przesłane dane'),
          Padding(
            padding: _inset,
            child: _KeyNumbers(status: s),
          ),
          InfoRow(
            label: 'Na łączu (odebrane / wysłane)',
            icon: Icons.swap_vert_outlined,
            value: '${formatBytes(s.bytesIn)} / ${formatBytes(s.bytesOut)}',
          ),
          const _Section('Połączenie'),
          InfoRow(label: 'Ostatni kontakt z serwerem', icon: Icons.cloud_outlined, value: _serverText(s, now)),
          InfoRow(label: 'Urządzenia w pobliżu', icon: Icons.devices_outlined, value: '${s.peersInRange}'),
          InfoRow(label: 'Zdarzenia do wysłania', icon: Icons.upload_outlined, value: '${s.pendingOut}'),
          InfoRow(
            label: 'Różnica zegara względem serwera',
            icon: Icons.schedule_outlined,
            value: _skewText(s.clockSkewMs),
          ),
          const _Section('Radio'),
          InfoRow(
            label: 'Tryb samolotowy',
            icon: Icons.flight_outlined,
            value: s.airplaneMode ? 'Włączony (działamy przez Bluetooth)' : 'Wyłączony',
          ),
          InfoRow(label: 'Bluetooth', icon: Icons.bluetooth_outlined, value: s.bluetoothOn ? 'Włączony' : 'Wyłączony'),
          InfoRow(
            label: 'Lokalizacja',
            icon: Icons.location_on_outlined,
            value: s.locationOn ? 'Włączona' : 'Wyłączona',
          ),
          InfoRow(label: 'Praca w tle', icon: Icons.sync_outlined, value: backgroundOn ? 'włączona' : 'wyłączona'),
          const _Section('Odrzucone komunikaty'),
          if (rejectedTotal(s.rejected) == 0)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s8),
              child: Text('Nic nie odrzucono.', style: SzText.body),
            )
          else
            ...s.rejected.entries
                .where((e) => e.value > 0)
                .map(
                  (e) => InfoRow(
                    label: 'Przyczyna',
                    icon: Icons.gpp_bad_outlined,
                    value: '${rejectionLabel(e.key)}: ${e.value}',
                  ),
                ),
          if (settingsBroken)
            const InfoRow(
              label: 'Ustawienia',
              icon: Icons.info_outline,
              value: 'Plik ustawień był uszkodzony i został odłożony na bok; przywrócono ustawienia domyślne.',
            ),
          const _Section('Tryb energii'),
          Padding(
            padding: _inset,
            child: Column(
              children: SyncMode.values
                  .map(
                    (m) => Padding(
                      padding: const EdgeInsets.only(bottom: SzSpace.s8),
                      child: _ModeOption(
                        label: syncModeLabel(m),
                        detail: _modeDetail(m),
                        selected: s.mode == m,
                        onTap: () => repo.setSyncMode(m),
                      ),
                    ),
                  )
                  .toList(),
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
  final (value, unit) = _splitBytes(n);

  return '$value $unit';
}

/// Liczba i jednostka osobno (liczba kluczowa duża, jednostka mniejsza): („18,0”, „KB”).
(String, String) _splitBytes(int n) {
  if (n < 1024) return ('$n', 'B');
  if (n < 1024 * 1024) return ((n / 1024).toStringAsFixed(1).replaceAll('.', ','), 'KB');

  return ((n / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ','), 'MB');
}

/// Poziome wcięcie treści ekranu (wiersze `InfoRow` mają własne).
const EdgeInsets _inset = EdgeInsets.symmetric(horizontal: SzSpace.s16);

/// Nagłówek sekcji z wcięciem ekranu (`SectionHeader` nie ma własnego).
class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(padding: _inset, child: SectionHeader(title));
  }
}

/// Trzy liczby kluczowe: bajty na łączu (odebrane + wysłane), przed kompresją, odpowiednik JSON.
/// Obok siebie, a gdy najdłuższe słowo etykiety nie mieści się w kaflu (wąski ekran, duża skala tekstu),
/// jedna pod drugą w wierszach, żeby nie łamać słów.
class _KeyNumbers extends StatelessWidget {
  const _KeyNumbers({required this.status});

  final SyncStatus status;

  static const String _wireLabel = 'Na łączu';
  static const String _rawLabel = 'Przed kompresją';
  static const String _jsonLabel = 'Odpowiednik JSON';
  static const int _count = 3;
  static const EdgeInsets _tilePadding = EdgeInsets.all(SzSpace.s12);

  /// Szerokość najdłuższego słowa etykiet przy bieżącej skali tekstu.
  static double _getLongestWordWidth(TextScaler scaler) => [_wireLabel, _rawLabel, _jsonLabel]
      .expand((label) => label.split(' '))
      .map((word) {
        final painter = TextPainter(
          text: TextSpan(text: word, style: SzText.label),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout();
        final width = painter.width;
        painter.dispose();

        return width;
      })
      .reduce((a, b) => a > b ? a : b);

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = (constraints.maxWidth - (_count - 1) * SzSpace.s8) / _count - _tilePadding.horizontal;
        final sideBySide = _getLongestWordWidth(scaler) <= tileWidth;
        final tiles = [
          _KeyNumber(label: _wireLabel, bytes: status.bytesIn + status.bytesOut, row: !sideBySide, emphasized: true),
          _KeyNumber(label: _rawLabel, bytes: status.rawBytes, row: !sideBySide),
          _KeyNumber(label: _jsonLabel, bytes: status.jsonEquivBytes, row: !sideBySide),
        ];

        if (!sideBySide) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: SzSpace.s8, children: tiles);
        }

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: SzSpace.s8,
            children: tiles.map((tile) => Expanded(child: tile)).toList(),
          ),
        );
      },
    );
  }
}

/// Kafel liczby kluczowej: etykieta, liczba (tabelaryczna) i jednostka. W kaflu liczba zmniejsza się, zamiast
/// przepełniać; w wierszu ([row]) etykieta stoi po lewej, a liczba z jednostką po prawej.
/// Wyróżniony ([emphasized]) leży wyżej odcieniem: to dane, które naprawdę szły.
class _KeyNumber extends StatelessWidget {
  const _KeyNumber({required this.label, required this.bytes, this.row = false, this.emphasized = false});

  final String label;
  final int bytes;
  final bool row;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final (value, unit) = _splitBytes(bytes);
    final number = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: value, style: SzText.number),
          TextSpan(text: ' $unit', style: SzText.labelStrong),
        ],
      ),
    );

    return Semantics(
      label: '$label: $value $unit',
      excludeSemantics: true,
      child: Surface(
        tone: emphasized ? SurfaceTone.raised : SurfaceTone.base,
        padding: _KeyNumbers._tilePadding,
        child: row
            ? Row(
                children: [
                  Expanded(child: Text(label, style: SzText.label)),
                  const SizedBox(width: SzSpace.s12),
                  number,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(label, style: SzText.label)),
                  const SizedBox(height: SzSpace.s8),
                  FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: number),
                ],
              ),
      ),
    );
  }
}

/// Baner brakującego radia (Bluetooth, lokalizacja): ikona i zdanie w ramce ostrzegawczej, pod nimi przycisk
/// do ustawień systemu.
class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, required this.buttonLabel, required this.onPressed});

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

/// Opcja trybu energii. Zaznaczona: tło [SzColors.accentSubtle], ramka akcentu 2 dp i pełne kółko
/// (kształt ikony, nie tylko kolor).
class _ModeOption extends StatelessWidget {
  const _ModeOption({required this.label, required this.detail, required this.selected, required this.onTap});

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final side = selected
        ? const BorderSide(color: SzColors.accent, width: SzSize.borderSelected)
        : const BorderSide(color: SzColors.border, width: SzSize.border);

    return Semantics(
      button: true,
      selected: selected,
      label: 'Tryb energii: $label',
      excludeSemantics: true,
      child: Material(
        color: selected ? SzColors.accentSubtle : SzColors.surface,
        shape: RoundedRectangleBorder(borderRadius: SzRadius.normalAll, side: side),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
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

/// Wiersz z przełącznikiem: etykieta (i opis) po lewej, `Switch` po prawej, cel dotyku min. 56 dp.
/// Dotknięcie całego wiersza przełącza. Własny `Material` (przezroczysty), bo wiersz leży na `Surface`.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;

    return MergeSemantics(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          onTap: () => onChanged(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SzSize.touch),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16, vertical: SzSpace.s8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title, style: SzText.body),
                        if (subtitle != null) Text(subtitle, style: SzText.caption),
                      ],
                    ),
                  ),
                  const SizedBox(width: SzSpace.s12),
                  Switch(value: value, onChanged: onChanged),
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
            _SwitchRow(
              title: 'Odetnij serwer',
              subtitle: 'Telefon działa tylko przez sąsiadów',
              value: status.serverCut,
              onChanged: repo.setServerCut,
            ),
            _SwitchRow(title: 'Symulacja jazdy po trasie (×20)', value: drive, onChanged: onDrive),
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
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text('Wysłano fałszywkę: ${_fakeLabel(v).toLowerCase()}')));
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
                    onPressed: () => Navigator.of(
                      context,
                    ).push(MaterialPageRoute<void>(builder: (_) => const DemoActivationScreen())),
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
                          content: const Text('Skasuje klucz i lokalny dziennik. Telefon wróci do roli mieszkańca.'),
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
  /// Podpowiedź i błąd pod polem zawijają się zamiast ucinać.
  static const int _messageMaxLines = 3;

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
        helperMaxLines: _messageMaxLines,
        errorText: _error,
        errorMaxLines: _messageMaxLines,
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
