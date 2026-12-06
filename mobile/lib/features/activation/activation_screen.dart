import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../contracts/models.dart';
import '../../ui/ui.dart';

/// Aktywacja urządzenia: kod dla sztabu i stan nadania roli. Roli się nie wybiera.
/// Gdy w trakcie otwartego ekranu sztab nada rolę, pokazuje pełnoekranowe potwierdzenie.
class ActivationScreen extends ConsumerStatefulWidget {
  const ActivationScreen({super.key});

  @override
  ConsumerState<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends ConsumerState<ActivationScreen> {
  bool _requested = false;
  bool _busy = false;
  String? _error;
  Role? _initialRole;
  Identity? _granted;

  /// „Kierowca K3 · SpedPol”, „Placówka Szpital Praski”, „Magazynier W1 Odolany”.
  static String grantedLabel(Identity i) {
    final short = switch (i.role) {
      Role.driver => i.name.split(' · ').first,
      Role.warehouse => i.name.replaceFirst('Magazynier ', ''),
      _ => i.name,
    };
    final base = '${roleLabel(i.role)} $short'.trim();
    return i.orgName.isEmpty ? base : '$base · ${i.orgName}';
  }

  Future<void> _request() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(identityServiceProvider).requestEnrollment('Telefon');
      if (mounted) setState(() => _requested = true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is StateError
              ? e.message
              : 'Nie udało się wysłać prośby. Sprawdź połączenie z serwerem i spróbuj ponownie.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(identityProvider).value;
    final identity = loaded ?? Identity.resident;
    // Rola początkowa to pierwsza wczytana tożsamość (nie wartość zastępcza sprzed wczytania).
    if (loaded != null) _initialRole ??= loaded.role;

    // Zmiana roli na nadaną, gdy ekran jest otwarty: potwierdzenie na cały ekran.
    if (identity.role != _initialRole && identity.role != Role.resident) {
      _granted = identity;
    }
    final granted = _granted;
    if (granted != null) {
      return Scaffold(
        body: SafeArea(
          child: FullScreenConfirmation(
            title: 'Rola nadana przez sztab: ${grantedLabel(granted)}',
            continueLabel: 'Dalej',
            onContinue: () => Navigator.of(context).popUntil((r) => r.isFirst),
          ),
        ),
      );
    }

    final code = ref.watch(identityServiceProvider).deviceCode;
    final hasRole = identity.role != Role.resident;
    final error = _error;

    return Scaffold(
      appBar: const InnerScreenHeader(title: 'Aktywacja urządzenia'),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: SzSpace.s16),
                children: [
                  _CodeCard(code: code),
                  const SizedBox(height: SzSpace.s16),
                  const Text('Podaj ten kod sztabowi. Rola pojawi się sama.', style: SzText.body),
                  const SectionHeader('Stan'),
                  _StatusRow(hasRole: hasRole, requested: _requested, identity: identity),
                  if (error != null) ...[
                    const SizedBox(height: SzSpace.s12),
                    StateNotice(icon: Icons.error_outline, text: error, color: SzColors.critical),
                  ],
                  const SizedBox(height: SzSpace.s16),
                ],
              ),
            ),
            if (!hasRole)
              Padding(
                padding: const EdgeInsets.all(SzSpace.s16),
                child: BigActionButton(
                  label: _requested ? 'Poproś ponownie' : 'Poproś o rolę',
                  icon: Icons.how_to_reg_outlined,
                  onPressed: _busy ? null : _request,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Kod urządzenia dla sztabu: liczba kluczowa ekranu, 48 sp, cyfry tabelaryczne.
class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.code});

  final String code;

  static const double _codeSize = 48;
  static const double _codeLetterSpacing = 2;

  @override
  Widget build(BuildContext context) {
    return Surface(
      tone: SurfaceTone.raised,
      padding: const EdgeInsets.all(SzSpace.s24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Czytnik ekranu dostaje etykietę razem z kodem (niżej).
          ExcludeSemantics(child: Text('Kod urządzenia'.toUpperCase(), style: SzText.sectionLabel)),
          const SizedBox(height: SzSpace.s8),
          Semantics(
            label: 'Kod urządzenia $code',
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  code,
                  style: SzText.display.copyWith(fontSize: _codeSize, letterSpacing: _codeLetterSpacing),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Stan nadania roli: ikona w kolorze stanu na kwadracie i słowo (kolor nie jest jedynym nośnikiem).
class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.hasRole, required this.requested, required this.identity});

  final bool hasRole;
  final bool requested;
  final Identity identity;

  @override
  Widget build(BuildContext context) {
    final grantedBy = identity.grantedBy.isEmpty ? 'sztab' : identity.grantedBy;
    final (IconData icon, Color color, String title, String detail) = hasRole
        ? (
            Icons.check_circle_outline,
            SzColors.positive,
            'Nadano',
            'Rola nadana przez $grantedBy: ${_ActivationScreenState.grantedLabel(identity)}',
          )
        : requested
        ? (
            Icons.hourglass_empty_outlined,
            SzColors.warning,
            'Czeka na sztab',
            'Prośba wysłana. Rola pojawi się, gdy sztab ją nada.',
          )
        : (
            Icons.person_outline,
            SzColors.textSecondary,
            'Bez roli',
            'To urządzenie działa jako mieszkaniec (tylko odczyt).',
          );

    return Surface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, color: color),
          const SizedBox(width: SzSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: SzText.bodyStrong),
                const SizedBox(height: SzSpace.s4),
                Text(detail, style: SzText.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
