import 'package:flutter/material.dart';

import '../ui/ui.dart';

/// Ekran awaryjny, gdy start aplikacji się nie powiódł (uszkodzona baza, brak katalogu danych):
/// komunikat zamiast białego ekranu.
class BootErrorApp extends StatelessWidget {
  const BootErrorApp({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildSztafetaTheme(),
      darkTheme: buildSztafetaTheme(),
      themeMode: ThemeMode.dark,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(SzSpace.s16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Nie udało się uruchomić aplikacji', style: SzText.display),
                const SizedBox(height: SzSpace.s12),
                const Text(
                  'Dane urządzenia nie dały się wczytać. Zamknij aplikację i uruchom ją ponownie. '
                  'Jeśli błąd się powtarza, zgłoś go sztabowi.',
                  style: SzText.body,
                ),
                const SizedBox(height: SzSpace.s16),
                Surface(
                  borderColor: SzColors.critical,
                  child: Text('$error', style: SzText.caption),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
