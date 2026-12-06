// Zgoda na powiadomienia (synchronizacja w tle) jest opcjonalna: nie może trafić do listy wymaganych
// uprawnień mesh, bo jej odmowa zablokowałaby bramkę uprawnień.
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sztafeta/features/permissions/mesh_permissions.dart';

void main() {
  test('powiadomienia nie są wymagane do mesh na żadnej wersji Androida', () {
    for (final sdk in [0, 30, 31, 33, 34, 36, 37]) {
      final required = requiredMeshPermissions(sdk).map((p) => p.permission);

      expect(required, isNot(contains(Permission.notification)), reason: 'sdk $sdk');
    }
  });

  test('o powiadomienia prosimy opcjonalnie od Androida 13 (i przy nieznanej wersji)', () {
    expect(androidOptionalPermissions(32), isEmpty);
    expect(androidOptionalPermissions(33), [Permission.notification]);
    expect(androidOptionalPermissions(36), [Permission.notification]);
    expect(androidOptionalPermissions(0), [Permission.notification]);
  });
}
