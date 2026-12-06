// Wybór motywu interfejsu: systemowy (domyślnie), ciemny albo jasny. Zapamiętany w ustawieniach
// urządzenia (`ui.theme`); bez stosu produkcyjnego (dane wzorcowe, wzornik) działa tylko w pamięci.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/choice_option.dart';
import '../ui/tokens.dart';
import 'providers.dart';

/// Klucz w [KeyValueStore] ustawień.
const String themeChoiceKey = 'ui.theme';

enum ThemeChoice {
  system('Systemowy'),
  dark('Ciemny'),
  light('Jasny');

  const ThemeChoice(this.label);

  final String label;

  /// Jasność dla wyboru; [platform] to jasność systemu (dla [system]).
  Brightness resolve(Brightness platform) => switch (this) {
    ThemeChoice.system => platform,
    ThemeChoice.dark => Brightness.dark,
    ThemeChoice.light => Brightness.light,
  };

  /// Nieznana albo brakująca wartość daje wybór systemowy.
  static ThemeChoice parse(String? raw) => values.where((c) => c.name == raw).firstOrNull ?? ThemeChoice.system;
}

class ThemeChoiceController extends Notifier<ThemeChoice> {
  @override
  ThemeChoice build() => ThemeChoice.parse(ref.read(appStackProvider)?.settings.get(themeChoiceKey));

  void choose(ThemeChoice choice) {
    if (choice == state) return;
    ref.read(appStackProvider)?.settings.set(themeChoiceKey, choice.name);
    state = choice;
  }
}

final themeChoiceProvider = NotifierProvider<ThemeChoiceController, ThemeChoice>(ThemeChoiceController.new);

/// Trzy opcje motywu (Systemowy, Ciemny, Jasny), jedna pod drugą; cel dotyku 56 dp.
class ThemeChoiceSelector extends ConsumerWidget {
  const ThemeChoiceSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeChoiceProvider);

    return Column(
      children: [
        for (final c in ThemeChoice.values)
          Padding(
            padding: const EdgeInsets.only(bottom: SzSpace.s8),
            child: ChoiceOption(
              group: 'Wygląd',
              label: c.label,
              selected: c == current,
              onTap: () => ref.read(themeChoiceProvider.notifier).choose(c),
            ),
          ),
      ],
    );
  }
}
