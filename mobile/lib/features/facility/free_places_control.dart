import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/ui.dart';

/// Kontrolka „Wolne miejsca”: liczba z przyciskami −/+ i możliwością wpisania.
/// Zmiana jest zgłaszana przez [onCommit] po krótkiej przerwie od ostatniego
/// dotknięcia albo od razu po zatwierdzeniu wpisanej liczby.
class FreePlacesControl extends StatefulWidget {
  const FreePlacesControl({
    super.key,
    required this.value,
    required this.enabled,
    required this.onCommit,
    this.onPending,
    this.debounce = const Duration(milliseconds: 1500),
  });

  /// Wartość znana z punktu; null = nie podano.
  final int? value;
  final bool enabled;
  final ValueChanged<int> onCommit;

  /// Wywoływane przy każdej zmianie, jeszcze przed zatwierdzeniem (do wysłania przy opuszczeniu ekranu).
  final ValueChanged<int>? onPending;
  final Duration debounce;

  @override
  State<FreePlacesControl> createState() => _FreePlacesControlState();
}

class _FreePlacesControlState extends State<FreePlacesControl> {
  static const _max = 100000;
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  int? _local;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _local = widget.value;
    _syncText();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commitText();
    });
  }

  @override
  void didUpdateWidget(FreePlacesControl old) {
    super.didUpdateWidget(old);
    if (!_dirty && widget.value != _local) {
      _local = widget.value;
      _syncText();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _syncText() => _text.text = _local?.toString() ?? '';

  void _step(int delta) {
    final n = ((_local ?? (delta > 0 ? 0 : 1)) + delta).clamp(0, _max);
    setState(() {
      _local = n;
      _dirty = true;
      _syncText();
    });
    _timer?.cancel();
    widget.onPending?.call(n);
    _timer = Timer(widget.debounce, _flush);
  }

  void _commitText() {
    final n = int.tryParse(_text.text);
    if (n == null) {
      _syncText();
      return;
    }
    if (n == _local && !_dirty) return;
    _local = n.clamp(0, _max);
    _dirty = true;
    _flush();
  }

  void _flush() {
    _timer?.cancel();
    final v = _local;
    if (!_dirty || v == null) return;
    _dirty = false;
    _syncText();
    widget.onCommit(v);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _StepButton(icon: Icons.remove, label: 'Mniej wolnych miejsc', onTap: widget.enabled ? () => _step(-1) : null),
        const SizedBox(width: SzSpace.s12),
        Expanded(
          child: TextField(
            controller: _text,
            focusNode: _focus,
            enabled: widget.enabled,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            style: SzText.title,
            onChanged: (s) {
              _dirty = true;
              final n = int.tryParse(s);
              if (n != null) widget.onPending?.call(n.clamp(0, _max));
            },
            onSubmitted: (_) => _commitText(),
            decoration: const InputDecoration(hintText: 'nie podano', border: OutlineInputBorder()),
          ),
        ),
        const SizedBox(width: SzSpace.s12),
        _StepButton(icon: Icons.add, label: 'Więcej wolnych miejsc', onTap: widget.enabled ? () => _step(1) : null),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: SzColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: SzRadius.normalAll,
            side: const BorderSide(color: SzColors.border, width: SzSize.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 64, height: 64, child: Icon(icon, size: SzSize.icon)),
          ),
        ),
      );
}
