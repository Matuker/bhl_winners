import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../contracts/models.dart';
import 'big_action_button.dart';
import 'icon_tile.dart';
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
///
/// Jedna linia 56 dp: ikona stanu na kwadracie i zdanie ze specyfikacji z pogrubionymi wartościami.
/// Gdy zdanie się nie mieści, końcowe fragmenty zwijają się do ikony z wartością
/// (pełne zdanie zostaje w semantyce). Zmiana „W pobliżu” podświetla liczbę akcentem.
class ConnectivityBarView extends StatefulWidget {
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
  static String summary(SyncStatus s, DateTime now) =>
      _BarContent.of(s, now).parts.map((p) => p.text).join(_BarLine.separator);

  @override
  State<ConnectivityBarView> createState() => _ConnectivityBarViewState();
}

class _ConnectivityBarViewState extends State<ConnectivityBarView> with SingleTickerProviderStateMixin {
  late final AnimationController _highlight;
  late final Animation<Color?> _peersColor;

  @override
  void initState() {
    super.initState();
    _highlight = AnimationController(vsync: this, duration: SzMotion.normal * 2 + SzMotion.highlight);
    _peersColor = TweenSequence<Color?>([
      TweenSequenceItem(
        tween: ColorTween(begin: SzColors.text, end: SzColors.accent).chain(CurveTween(curve: SzMotion.enter)),
        weight: SzMotion.normal.inMilliseconds.toDouble(),
      ),
      TweenSequenceItem(
        tween: ConstantTween<Color?>(SzColors.accent),
        weight: SzMotion.highlight.inMilliseconds.toDouble(),
      ),
      TweenSequenceItem(
        tween: ColorTween(begin: SzColors.accent, end: SzColors.text).chain(CurveTween(curve: SzMotion.exit)),
        weight: SzMotion.normal.inMilliseconds.toDouble(),
      ),
    ]).animate(_highlight);
  }

  @override
  void didUpdateWidget(ConnectivityBarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status.peersInRange != widget.status.peersInRange) _highlight.forward(from: 0);
  }

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final onTap = widget.onTap;
    final content = _BarContent.of(status, widget.now ?? DateTime.now());
    final (IconData stateIcon, Color stateColor) = switch (status) {
      SyncStatus(airplaneMode: true) => (Icons.flight_outlined, SzColors.accent),
      SyncStatus(serverCut: true) => (Icons.cloud_off_outlined, SzColors.warning),
      SyncStatus(lastServerContact: null) => (Icons.cloud_off_outlined, SzColors.textSecondary),
      _ => (Icons.cloud_done_outlined, SzColors.positive),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: SzColors.surface,
          child: Semantics(
            button: onTap != null,
            label: content.parts.map((p) => p.text).join(_BarLine.separator),
            onTap: onTap,
            excludeSemantics: true,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: SzSize.touch),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
                  child: Row(
                    children: [
                      IconTile(icon: stateIcon, color: stateColor),
                      const SizedBox(width: SzSpace.s12),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) => _buildLine(context, constraints, content),
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: SzSpace.s8),
                        const Icon(Icons.chevron_right, size: SzSize.iconSmall, color: SzColors.textSecondary),
                      ],
                    ],
                  ),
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
            onPressed: widget.onEnableBluetooth,
          ),
        if (!status.locationOn)
          _RadioBanner(
            text: 'Włącz lokalizację, żeby wykrywać urządzenia w pobliżu',
            buttonLabel: 'Włącz lokalizację',
            icon: Icons.location_off_outlined,
            onPressed: widget.onEnableLocation,
          ),
      ],
    );
  }

  Widget _buildLine(BuildContext context, BoxConstraints constraints, _BarContent content) {
    final collapsed = _collapsedToFit(context, content, constraints.maxWidth);

    return AnimatedBuilder(
      animation: _peersColor,
      builder: (context, _) =>
          _BarLine(parts: content.parts, collapsed: collapsed, highlight: _peersColor.value ?? SzColors.text),
    );
  }

  /// Najmniej zwiniętych fragmentów, przy których linia mieści się w [maxWidth].
  /// Gdy nie mieści się nawet po zwinięciu wszystkich, tekst główny dostaje wielokropek.
  static Set<_BarPart> _collapsedToFit(BuildContext context, _BarContent content, double maxWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);

    for (var n = 0; n < content.collapseOrder.length; n++) {
      final collapsed = content.collapseOrder.take(n).toSet();
      if (_BarLine.width(content.parts, collapsed, scaler, direction) <= maxWidth) return collapsed;
    }

    return content.collapseOrder.toSet();
  }
}

/// Fragment zdania paska: zwykła [label] i pogrubiona [value], np. „W pobliżu: ” i „3”.
/// Fragment z [icon] można zwinąć do ikony (z wartością albo bez).
class _BarPart {
  const _BarPart(
    this.label,
    this.value, {
    this.icon,
    this.iconColor = SzColors.textSecondary,
    this.valueWhenCollapsed = true,
    this.highlighted = false,
  });

  final String label;
  final String value;
  final IconData? icon;
  final Color iconColor;

  /// Czy zwinięty fragment pokazuje wartość obok ikony.
  final bool valueWhenCollapsed;

  /// Liczba „W pobliżu”: podświetlana po zmianie.
  final bool highlighted;

  String get text => '$label$value';
}

/// Treść paska dla danego stanu: fragmenty w kolejności zdania i kolejność ich zwijania.
class _BarContent {
  const _BarContent(this.parts, this.collapseOrder);

  factory _BarContent.of(SyncStatus s, DateTime now) {
    final peers = _BarPart('W pobliżu: ', '${s.peersInRange}', icon: Icons.devices_outlined, highlighted: true);

    if (s.airplaneMode) {
      final bluetooth = s.bluetoothOn
          ? const _BarPart(
              'Bluetooth ',
              'włączony',
              icon: Icons.bluetooth_outlined,
              iconColor: SzColors.positive,
              valueWhenCollapsed: false,
            )
          : const _BarPart(
              'Bluetooth ',
              'wyłączony',
              icon: Icons.bluetooth_disabled_outlined,
              iconColor: SzColors.warning,
              valueWhenCollapsed: false,
            );
      const airplane = _BarPart('', 'Tryb samolotowy');

      return s.bluetoothOn
          ? _BarContent([airplane, bluetooth, peers], [bluetooth, peers])
          : _BarContent([airplane, bluetooth], [bluetooth]);
    }

    final pending = _BarPart('Do wysłania: ', '${s.pendingOut}', icon: Icons.upload_outlined);

    return _BarContent([_BarPart('Serwer: ', _serverText(s, now)), peers, pending], [pending, peers]);
  }

  final List<_BarPart> parts;
  final List<_BarPart> collapseOrder;

  static String _serverText(SyncStatus s, DateTime now) {
    final contact = s.lastServerContact;
    if (s.serverCut) return 'odcięty';
    if (contact == null) return 'brak kontaktu';

    final age = formatAge(now.difference(contact));

    return age == 'teraz' ? age : '$age temu';
  }
}

/// Linia paska: fragmenty niezwinięte jako jedno zdanie, zwinięte jako ikony z wartościami.
class _BarLine extends StatelessWidget {
  const _BarLine({required this.parts, required this.collapsed, required this.highlight});

  final List<_BarPart> parts;
  final Set<_BarPart> collapsed;

  /// Bieżący kolor liczby „W pobliżu” (podświetlenie zmiany).
  final Color highlight;

  static const String separator = ' · ';

  /// Odstęp przed zwiniętym fragmentem.
  static const double _collapsedGap = SzSpace.s12;

  /// Szerokość linii przy danym zestawie zwiniętych fragmentów.
  static double width(List<_BarPart> parts, Set<_BarPart> collapsed, TextScaler scaler, TextDirection direction) {
    final sentence = _measure(_sentence(parts, collapsed, SzColors.text), scaler, direction);
    final icons = collapsed.map((p) => _collapsedWidth(p, scaler, direction)).fold(0.0, (a, b) => a + b);

    return sentence + icons;
  }

  static double _collapsedWidth(_BarPart part, TextScaler scaler, TextDirection direction) {
    final value = part.valueWhenCollapsed
        ? SzSpace.s4 + _measure(TextSpan(text: part.value, style: SzText.labelStrong), scaler, direction)
        : 0.0;

    return _collapsedGap + SzSize.iconSmall + value;
  }

  static double _measure(InlineSpan span, TextScaler scaler, TextDirection direction) {
    final painter = TextPainter(text: span, textDirection: direction, textScaler: scaler, maxLines: 1)..layout();
    final width = painter.width;
    painter.dispose();

    return width;
  }

  static TextSpan _sentence(List<_BarPart> parts, Set<_BarPart> collapsed, Color highlight) {
    final visible = parts.where((p) => !collapsed.contains(p)).toList();

    return TextSpan(
      children: visible.indexed
          .expand((entry) => _partSpans(entry.$2, first: entry.$1 == 0, highlight: highlight))
          .toList(),
    );
  }

  static List<InlineSpan> _partSpans(_BarPart part, {required bool first, required Color highlight}) => [
    if (!first) const TextSpan(text: separator, style: SzText.label),
    if (part.label.isNotEmpty) TextSpan(text: part.label, style: SzText.label),
    TextSpan(
      text: part.value,
      style: SzText.labelStrong.copyWith(color: part.highlighted ? highlight : SzColors.text),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: Text.rich(
            _sentence(parts, collapsed, highlight),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ...parts.where(collapsed.contains).map((p) => _CollapsedPart(part: p, highlight: highlight)),
      ],
    );
  }
}

/// Zwinięty fragment: ikona i (opcjonalnie) pogrubiona wartość.
class _CollapsedPart extends StatelessWidget {
  const _CollapsedPart({required this.part, required this.highlight});

  final _BarPart part;
  final Color highlight;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: _BarLine._collapsedGap),
        Icon(part.icon, size: SzSize.iconSmall, color: part.iconColor),
        if (part.valueWhenCollapsed) ...[
          const SizedBox(width: SzSpace.s4),
          Text(
            part.value,
            maxLines: 1,
            style: SzText.labelStrong.copyWith(color: part.highlighted ? highlight : SzColors.text),
          ),
        ],
      ],
    );
  }
}

class _RadioBanner extends StatelessWidget {
  const _RadioBanner({required this.text, required this.buttonLabel, required this.icon, required this.onPressed});

  final String text;
  final String buttonLabel;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: SzColors.surface,
        border: Border(
          bottom: BorderSide(color: SzColors.warning, width: SzSize.border),
        ),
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
            BigActionButton(label: buttonLabel, onPressed: onPressed, variant: BigActionVariant.secondary),
          ],
        ),
      ),
    );
  }
}
