import 'package:flutter/material.dart';

import 'tokens.dart';

/// Pozycja dolnej nawigacji.
class SzNavItem {
  const SzNavItem({required this.label, required this.icon, this.badge = 0});

  final String label;
  final IconData icon;

  /// Liczba nowych elementów na plakietce ikony; 0 = bez plakietki.
  final int badge;
}

/// Dolna nawigacja (zamiast `NavigationBar`): 64 dp nad dolnym marginesem systemu,
/// pasek akcentu 2 dp nad wybraną pozycją, etykieta 14/w600 w jednej linii.
/// Długa etykieta zmniejsza się zamiast zawijać, więc mieści się 5 pozycji przy 360 dp.
class SzBottomNav extends StatelessWidget {
  const SzBottomNav({super.key, required this.items, required this.selectedIndex, required this.onSelected});

  final List<SzNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SzColors.surface,
      shape: const Border(
        top: BorderSide(color: SzColors.border, width: SzSize.border),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: SzSize.navBar,
          child: Row(
            children: items.indexed
                .map(
                  (entry) => Expanded(
                    child: _NavButton(
                      item: entry.$2,
                      selected: entry.$1 == selectedIndex,
                      onTap: () => onSelected(entry.$1),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
      ),
    );
  }
}

/// Jedna pozycja: pasek akcentu u góry (tylko wybrana), ikona i etykieta.
class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap});

  final SzNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? SzColors.text : SzColors.textSecondary;

    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: SzSpace.s12),
                child: SizedBox(
                  height: SzSize.borderSelected,
                  width: double.infinity,
                  child: ColoredBox(color: selected ? SzColors.accent : Colors.transparent),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: SzSpace.s4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Badge(
                        isLabelVisible: item.badge > 0,
                        label: Text('${item.badge}'),
                        child: Icon(item.icon, size: SzSize.icon, color: color),
                      ),
                      const SizedBox(height: SzSpace.s4),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(item.label, maxLines: 1, style: SzText.labelStrong.copyWith(color: color)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
