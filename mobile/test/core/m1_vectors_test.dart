// M1: zgodność Dart z Rustem (sz-core) na wektorach testdata/vectors/core_*.json.
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/codec.dart';
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/hlc.dart';
import 'package:sztafeta/core/keys.dart';
import 'package:sztafeta/core/priority.dart';
import 'package:sztafeta/core/trust.dart';

import 'm1_vectors.dart';

Origin originOf(String s) => Origin.values.firstWhere((o) => o.name == s);
Scope scopeByName(String s) => Scope.values.firstWhere((o) => o.name == s);

String rejectName(Reject r) {
  final n = r.name;
  return n[0].toUpperCase() + n.substring(1);
}

void main() {
  group('core_keys.json', () {
    final v = loadVector('core_keys.json');
    final phrase = v['demo_seed'] as String;
    for (final k in (v['keys'] as List).cast<Map<String, dynamic>>()) {
      test('${k['role_name']}-${k['subject_id']}', () async {
        final role = roleByName(k['role_name'] as String);
        expect(role.value, k['role']);
        final seed = await demoSeed(phrase, role, k['subject_id'] as int);
        expect(hexOf(seed), k['seed_hex']);
        final kp = await Keypair.fromSeed(seed);
        expect(hexOf(kp.publicKey), k['pubkey_hex']);
        expect(authorHex(kp.authorId), k['author_id_hex']);
      });
    }
  });

  group('core_events.json', () {
    final v = loadVector('core_events.json');
    final phrase = v['demo_seed'] as String;
    final nowMs = v['now_ms'] as int;
    final events = (v['events'] as List).cast<Map<String, dynamic>>();

    late Trust trust;
    setUpAll(() async {
      trust = Trust(u8(v['hq_pubkey_hex'] as String));
      for (final g in (v['grants'] as List).cast<Map<String, dynamic>>()) {
        final ver = await trust.verify(signedFromJson(g), nowMs, Origin.local);
        trust.apply(ver);
      }
    });

    test('są wszystkie 18 rodzajów ładunku', () {
      expect(events.map((e) => e['kind']).toSet().length, 18);
    });

    for (final e in events) {
      test('${e['name']}: bajty body i sig, weryfikacja, klasa/zakres/kind', () async {
        final a = e['author'] as Map<String, dynamic>;
        final role = roleByName(a['role_name'] as String);
        final kp = await Keypair.fromSeed(await demoSeed(phrase, role, a['subject_id'] as int));
        expect(authorHex(kp.authorId), a['author_id_hex']);

        final hlc = Hlc(Int64(e['hlc'] as int));
        expect(hlc.wallMs, e['hlc_ms']);
        expect(hlc.counter, e['hlc_counter']);

        final ev = await signEvent(kp, e['seq'] as int, hlc, e['ttl_s'] as int, (b) {
          setPayloadFromJson(b, e['type'] as String, (e['payload'] as Map).cast<String, dynamic>());
        });
        expect(hexOf(ev.body), e['body_hex'], reason: 'body');
        expect(hexOf(ev.sig), e['sig_hex'], reason: 'sig');

        // Weryfikacja nad bajtami z wektora (nie z własnej serializacji).
        final ver = await trust.verify(signedFromJson(e), nowMs, Origin.local);
        expect(ver.cls, e['class']);
        expect(ver.scope, scopeByName(e['scope'] as String));
        expect(ver.kind, e['kind']);
        expect(ver.seq, e['seq']);
        expect(ver.hlc, hlc);
        expect(ver.ttlS, e['ttl_s']);
        expect(authorHex(ver.author), a['author_id_hex']);
        expect(classOf(ver.body), e['class']);
        expect(scopeOf(ver.body), scopeByName(e['scope'] as String));
        expect(kindOf(ver.body), e['kind']);
        expect(kindName(ver.body), e['type']);
        // Mapa JSON ładunku odtworzona z bajtów równa się wejściowej z wektora.
        expect(payloadToMap(ver.body), e['payload']);
        expect(jsonEquivLen(ver), greaterThan(0));
      });
    }

    test('weryfikacja po ponownej serializacji nie jest używana: bajty raw zachowane', () async {
      final e = events.first;
      final ver = await trust.verify(signedFromJson(e), nowMs, Origin.local);
      expect(hexOf(ver.raw.body), e['body_hex']);
    });
  });

  group('core_rejects.json', () {
    final v = loadVector('core_rejects.json');
    final cases = (v['cases'] as List).cast<Map<String, dynamic>>();
    final names = <String>{};

    for (final c in cases) {
      test(c['name'] as String, () async {
        final trust = Trust(u8(v['hq_pubkey_hex'] as String));
        for (final s in (c['setup'] as List).cast<Map<String, dynamic>>()) {
          final ver = await trust.verify(signedFromJson(s), c['now_ms'] as int, Origin.local);
          trust.apply(ver);
        }
        final ev = signedFromJson((c['event'] as Map).cast<String, dynamic>());
        final origin = originOf(c['origin'] as String);
        final expected = c['expect'] as String;
        if (expected == 'ok') {
          final ver = await trust.verify(ev, c['now_ms'] as int, origin);
          expect(ver.raw, same(ev));
        } else {
          try {
            await trust.verify(ev, c['now_ms'] as int, origin);
            fail('oczekiwano odrzucenia $expected');
          } on RejectException catch (ex) {
            expect(rejectName(ex.reason), expected);
          }
        }
        names.add(expected);
      });
    }

    test('pokryte wszystkie przyczyny odrzucenia', () {
      final want = Reject.values.map(rejectName).toSet()..add('ok');
      expect(names, want);
    });
  });
}
