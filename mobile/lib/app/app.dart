import 'package:flutter/material.dart';

import '../ui/gallery_screen.dart';
import '../ui/theme.dart';
import 'shell.dart';

/// Korzeń aplikacji: jeden, ciemny motyw. `gallery` otwiera wzornik zamiast powłoki.
class SztafetaApp extends StatelessWidget {
  const SztafetaApp({super.key, this.gallery = false});

  final bool gallery;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SZTAFETA',
      debugShowCheckedModeBanner: false,
      theme: buildSztafetaTheme(),
      darkTheme: buildSztafetaTheme(),
      themeMode: ThemeMode.dark,
      home: gallery ? const GalleryScreen() : const Shell(),
    );
  }
}
