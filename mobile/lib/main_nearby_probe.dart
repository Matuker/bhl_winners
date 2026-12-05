// Aplikacja próbna M4a: czy Nearby Connections przenosi bajty między telefonami
// w trybie samolotowym z włączonym Bluetooth.
// Uruchomienie: flutter build apk --debug -t lib/main_nearby_probe.dart

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'contracts/peer_link.dart';
import 'features/permissions/permissions_screen.dart';
import 'transport/nearby/nearby_transport.dart';
import 'transport/nearby/radio_channel.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProbeApp());
}

class ProbeApp extends StatelessWidget {
  const ProbeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SZTAFETA — próba Nearby',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B0F14),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D6B), brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: const _Gate(),
    );
  }
}

class _Gate extends StatefulWidget {
  const _Gate();

  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  bool _granted = false;

  @override
  Widget build(BuildContext context) {
    if (_granted) return const ProbeScreen();
    return PermissionsScreen(onGranted: () {
      if (mounted && !_granted) setState(() => _granted = true);
    });
  }
}

// Ramki próbne: [1][seq u32][wypełnienie...] = dane, [2][seq u32] = echo (potwierdzenie).
const int _kData = 1;
const int _kEcho = 2;

class _LogLine {
  _LogLine(this.time, this.text);
  final DateTime time;
  final String text;
  bool get isError => text.contains('BŁĄD') || text.contains('nieudane') || text.contains('Przekroczono');
  bool get isGood => text.startsWith('POŁĄCZONO') || text.startsWith('Potwierdzenie');
}

class ProbeScreen extends StatefulWidget {
  const ProbeScreen({super.key});

  @override
  State<ProbeScreen> createState() => _ProbeScreenState();
}

class _ProbeScreenState extends State<ProbeScreen> {
  late final NearbyTransport _transport;
  final List<_LogLine> _log = [];
  final Map<String, PeerLink> _links = {};
  final Map<String, int> _sentTo = {};
  final Map<String, int> _recvFrom = {};
  final Map<String, Stopwatch> _inFlight = {}; // "peer#seq"
  final List<StreamSubscription<dynamic>> _subs = [];

  RadioState _radio = const RadioState();
  bool _radioKnown = false;
  int _peers = 0;
  int _sentBytes = 0;
  int _recvBytes = 0;
  int _seq = 0;
  String _lastRtt = '—';

  @override
  void initState() {
    super.initState();
    _transport = NearbyTransport(onLog: _addLog);
    _subs.add(_transport.radio.listen((r) => setState(() {
          _radio = r;
          _radioKnown = true;
        })));
    _subs.add(_transport.peersInRange.listen((n) => setState(() => _peers = n)));
    _subs.add(_transport.links.listen(_onLink));
    _addLog('Urządzenie: ${_transport.deviceId}');
    _transport.start().catchError((Object e) => _addLog('BŁĄD startu transportu: $e'));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _transport.stop();
    super.dispose();
  }

  void _addLog(String text) {
    debugPrint('[nearby] $text');
    if (!mounted) return;
    setState(() {
      _log.insert(0, _LogLine(DateTime.now(), text));
      if (_log.length > 600) _log.removeRange(600, _log.length);
    });
  }

  void _onLink(PeerLink link) {
    final id = link.peerId;
    setState(() => _links[id] = link);
    link.frames.listen(
      (f) => _onFrame(link, f),
      onError: (Object e) => _addLog('BŁĄD strumienia od $id: $e'),
      onDone: () {
        _addLog('Strumień od $id zakończony (połączenie zerwane)');
        if (!mounted) return;
        setState(() {
          if (identical(_links[id], link)) _links.remove(id);
        });
      },
    );
  }

  void _onFrame(PeerLink link, Uint8List f) {
    final id = link.peerId;
    if (f.isEmpty) return;
    setState(() {
      _recvBytes += f.length;
      _recvFrom[id] = (_recvFrom[id] ?? 0) + f.length;
    });
    final seq = f.length >= 5 ? ByteData.sublistView(f).getUint32(1) : -1;
    if (f[0] == _kData) {
      _addLog('Odebrano ${f.length} B od $id (nr $seq)');
      final echo = Uint8List(5)
        ..[0] = _kEcho
        ..buffer.asByteData().setUint32(1, seq);
      link.send(echo).catchError((Object e) => _addLog('BŁĄD odesłania echa do $id: $e'));
    } else if (f[0] == _kEcho) {
      final sw = _inFlight.remove('$id#$seq');
      if (sw != null) {
        final ms = sw.elapsedMilliseconds;
        setState(() => _lastRtt = '$ms ms (nr $seq, $id)');
        _addLog('Potwierdzenie od $id po $ms ms (nr $seq)');
      } else {
        _addLog('Echo od $id (nr $seq) bez wysłanej ramki');
      }
    } else {
      _addLog('Odebrano ${f.length} B od $id o nieznanym typie ${f[0]}');
    }
  }

  Future<void> _sendAll(int size) async {
    if (_links.isEmpty) {
      _addLog('Brak połączeń — nie ma do kogo wysłać');
      return;
    }
    final seq = ++_seq;
    for (final link in _links.values.toList()) {
      final id = link.peerId;
      final frame = Uint8List(size);
      for (var i = 5; i < size; i++) {
        frame[i] = (i * 31 + seq) & 0xFF;
      }
      frame[0] = _kData;
      ByteData.sublistView(frame).setUint32(1, seq);
      _inFlight['$id#$seq'] = Stopwatch()..start();
      _addLog('Wysyłam $size B do $id (nr $seq)');
      try {
        await link.send(frame);
        if (!mounted) return;
        setState(() {
          _sentBytes += size;
          _sentTo[id] = (_sentTo[id] ?? 0) + size;
        });
        _addLog('Wysłano $size B do $id (nr $seq), czekam na potwierdzenie');
        Future<void>.delayed(const Duration(seconds: 20), () {
          if (_inFlight.remove('$id#$seq') != null) {
            _addLog('BŁĄD: brak potwierdzenia od $id po 20 s (nr $seq, $size B)');
          }
        });
      } catch (e) {
        _inFlight.remove('$id#$seq');
        _addLog('BŁĄD wysyłania $size B do $id: $e');
      }
    }
  }

  String _hms(DateTime t) {
    String p(int v, [int w = 2]) => v.toString().padLeft(w, '0');
    return '${p(t.hour)}:${p(t.minute)}:${p(t.second)}.${p(t.millisecond, 3)}';
  }

  Future<void> _copyLog() async {
    final text = _log.reversed.map((l) => '${_hms(l.time)} ${l.text}').join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Dziennik skopiowany do schowka')));
  }

  @override
  Widget build(BuildContext context) {
    final r = _radio;
    final ok = _radioKnown && r.bluetoothOn && r.locationOn && r.permissionsGranted;
    final statusColor = !_radioKnown ? Colors.grey : (ok ? const Color(0xFF6FE3B5) : const Color(0xFFFFB454));
    final statusText = 'Tryb samolotowy: ${r.airplaneMode ? "TAK" : "NIE"} · '
        'Bluetooth: ${r.bluetoothOn ? "włączony" : "WYŁĄCZONY"} · '
        'Lokalizacja: ${r.locationOn ? "włączona" : "WYŁĄCZONA"} · '
        'Uprawnienia: ${r.permissionsGranted ? "OK" : "BRAK"}';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(statusText, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: statusColor, height: 1.3)),
              if (_radioKnown && !r.bluetoothOn)
                _fixButton('Włącz Bluetooth', () => RadioChannel.instance.openSettings('bluetooth')),
              if (_radioKnown && !r.locationOn)
                _fixButton('Włącz lokalizację', () => RadioChannel.instance.openSettings('location')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text('W pobliżu: $_peers', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                  ),
                  Text('moje ID: ${_transport.deviceId}', style: const TextStyle(fontSize: 16, color: Colors.white70)),
                ],
              ),
              Text('Połączone: ${_links.length}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              if (_links.isEmpty)
                const Text('brak połączeń', style: TextStyle(fontSize: 18, color: Colors.white54))
              else
                for (final id in _links.keys)
                  Text('• $id   wysł. ${_sentTo[id] ?? 0} B   odebr. ${_recvFrom[id] ?? 0} B',
                      style: const TextStyle(fontSize: 18)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _sendButton('Wyślij 1 KB', 1024)),
                  const SizedBox(width: 10),
                  Expanded(child: _sendButton('Wyślij 16 KB', 16 * 1024)),
                ],
              ),
              const SizedBox(height: 8),
              Text('Wysłano: $_sentBytes B · Odebrano: $_recvBytes B', style: const TextStyle(fontSize: 18)),
              Text('Czas do potwierdzenia: $_lastRtt', style: const TextStyle(fontSize: 18)),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(child: Text('Dziennik', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                  TextButton(onPressed: _copyLog, child: const Text('Kopiuj', style: TextStyle(fontSize: 16))),
                  TextButton(onPressed: () => setState(_log.clear), child: const Text('Wyczyść', style: TextStyle(fontSize: 16))),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: _log.length,
                  itemBuilder: (context, i) {
                    final l = _log[i];
                    final color = l.isError ? const Color(0xFFFF7B7B) : (l.isGood ? const Color(0xFF6FE3B5) : Colors.white);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text('${_hms(l.time)}  ${l.text}', style: TextStyle(fontSize: 15, color: color, height: 1.25)),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sendButton(String label, int size) => SizedBox(
        height: 60,
        child: FilledButton(
          onPressed: () => _sendAll(size),
          child: Text(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        ),
      );

  Widget _fixButton(String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: OutlinedButton(onPressed: onTap, child: Text(label, style: const TextStyle(fontSize: 17))),
      );
}
