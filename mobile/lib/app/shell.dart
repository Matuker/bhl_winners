// Powłoka: rola jest NADANA (identityProvider), nie wybierana. Bez nadania: mieszkaniec.
// Góra: pasek łączności i nagłówek roli. Dół: nawigacja odpowiednia dla roli.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../contracts/models.dart';
import '../features/activation/activation_screen.dart';
import '../features/connectivity/connectivity_screen.dart';
import '../ui/ui.dart';
import 'providers.dart';
import 'role_destinations.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _index = 0;
  Role? _role;

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(identityProvider).value ?? Identity.resident;

    // Zmiana roli (nowe nadanie, unieważnienie) zaczyna od ekranu startowego roli.
    if (_role != identity.role) {
      _role = identity.role;
      _index = 0;
    }

    final destinations = destinationsFor(identity.role);
    final index = _index.clamp(0, destinations.length - 1);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ConnectivityBar(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ConnectivityScreen()),
              ),
            ),
            RoleHeader(
              identity: identity,
              trailing: IconButton(
                tooltip: 'Aktywacja urządzenia',
                iconSize: SzSize.icon,
                constraints: const BoxConstraints(minWidth: SzSize.touch, minHeight: SzSize.touch),
                icon: const Icon(Icons.vpn_key_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ActivationScreen()),
                ),
              ),
            ),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey('${identity.role.name}/$index'),
                child: destinations[index].builder(context),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: SzColors.border, width: SzSize.border)),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            for (final d in destinations) NavigationDestination(icon: Icon(d.icon), label: d.label),
          ],
        ),
      ),
    );
  }
}
