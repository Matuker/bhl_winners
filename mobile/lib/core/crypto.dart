// Ed25519 i SHA-256 — cienka warstwa nad pakietem `cryptography` (zgodna z sz-core).
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// 8 B = SHA-256(klucz publiczny)[0..8].
typedef AuthorId = Uint8List;

const _hexChars = '0123456789abcdef';

/// Małe litery hex.
String hexOf(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    sb.write(_hexChars[(b >> 4) & 15]);
    sb.write(_hexChars[b & 15]);
  }
  return sb.toString();
}

Uint8List hexToBytes(String s) {
  if (s.length.isOdd) throw const FormatException('hex o nieparzystej długości');
  final out = Uint8List(s.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(s.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

String authorHex(AuthorId a) => hexOf(a);

/// SHA-256 (synchronicznie).
Uint8List sha256Sync(List<int> data) =>
    Uint8List.fromList(const DartSha256().hashSync(data).bytes);

/// AuthorId klucza publicznego: SHA-256(klucz)[0..8].
AuthorId authorOf(List<int> pubkey) =>
    Uint8List.fromList(sha256Sync(pubkey).sublist(0, 8));

/// Para kluczy Ed25519 z ziarna.
class Keypair {
  Keypair._(this._pair, this.publicKey) : authorId = authorOf(publicKey);

  final SimpleKeyPair _pair;
  final Uint8List publicKey;
  final AuthorId authorId;

  static Future<Keypair> fromSeed(Uint8List seed32) async {
    if (seed32.length != 32) throw ArgumentError('ziarno musi mieć 32 B');
    final pair = await Ed25519().newKeyPairFromSeed(seed32);
    final pub = await pair.extractPublicKey();
    return Keypair._(pair, Uint8List.fromList(pub.bytes));
  }

  /// Podpis Ed25519 (64 B) nad podanymi bajtami.
  Future<Uint8List> sign(Uint8List bytes) async {
    final s = await Ed25519().sign(bytes, keyPair: _pair);
    return Uint8List.fromList(s.bytes);
  }
}

final BigInt _p = (BigInt.one << 255) - BigInt.from(19);
final BigInt _l =
    (BigInt.one << 252) + BigInt.parse('27742317777372353535851937790883648493');
final BigInt _d =
    (BigInt.from(-121665) * _powMod(BigInt.from(121666), _p - BigInt.two)) % _p;

/// Potęgowanie modularne (własne: `BigInt.modPow` daje tu błędne wyniki, np. dla podstawy 2).
BigInt _powMod(BigInt base, BigInt exp) {
  var result = BigInt.one;
  var b = base % _p;
  var e = exp;
  while (e > BigInt.zero) {
    if (e.isOdd) result = (result * b) % _p;
    b = (b * b) % _p;
    e >>= 1;
  }
  return result;
}

/// Czy 32 B to punkt krzywej Ed25519 (jak `VerifyingKey::from_bytes` w dalek: dekompresja).
bool isValidEd25519Point(List<int> key) {
  if (key.length != 32) return false;
  var y = BigInt.zero;
  for (var i = 31; i >= 0; i--) {
    var b = key[i];
    if (i == 31) b &= 0x7f;
    y = (y << 8) | BigInt.from(b);
  }
  y %= _p;
  final y2 = (y * y) % _p;
  final u = (y2 - BigInt.one) % _p;
  final v = (_d * y2 + BigInt.one) % _p;
  if (u == BigInt.zero) return true;
  final r = (u * _powMod(v, _p - BigInt.two)) % _p;
  // r jest resztą kwadratową <=> r^((p-1)/2) == 1
  return _powMod(r, (_p - BigInt.one) >> 1) == BigInt.one;
}

/// Weryfikacja podpisu; odrzuca też S >= L (niekanoniczny podpis), jak `verify_strict`.
Future<bool> verifySignature(
    Uint8List pubkey, Uint8List message, Uint8List sig) async {
  if (sig.length != 64) return false;
  var s = BigInt.zero;
  for (var i = 63; i >= 32; i--) {
    s = (s << 8) | BigInt.from(sig[i]);
  }
  if (s >= _l) return false;
  try {
    return await Ed25519().verify(
      message,
      signature: Signature(sig,
          publicKey: SimplePublicKey(pubkey, type: KeyPairType.ed25519)),
    );
  } catch (_) {
    return false;
  }
}
