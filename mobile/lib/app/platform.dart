// Platforma uruchomienia. Nearby, kanał radia, GPS i ekran uprawnień działają tylko na telefonach;
// Windows i testy na komputerze używają samego transportu LAN.

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Android lub iOS.
bool get isPhonePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// iPhone (inna lista uprawnień niż na Androidzie).
bool get isIosPlatform => !kIsWeb && Platform.isIOS;
