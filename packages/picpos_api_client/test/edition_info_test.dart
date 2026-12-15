import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

const _liteBody = {
  'edition_effective': 'lite',
  'edition_blocked_modules': ['accounting', 'fixed_assets', 'hr', 'einvoice'],
};

Map<String, Object?> _whSession([Map<String, Object?> extra = const {}]) => {
      'user': {'id': 1, 'username': 'u', 'displayName': 'U'},
      'device': {'branchId': 2},
      'permissions': <String>[],
      'warehouses': <Object>[],
      ...extra,
    };

void main() {
  group('EditionInfo.fromJson: an absent field means full', () {
    test('null, non-map and empty map read as full with nothing hidden', () {
      for (final j in <Object?>[null, 5, 'lite', <Object?>[], <String, Object?>{}]) {
        final e = EditionInfo.fromJson(j);
        expect(e.edition, 'full', reason: '$j');
        expect(e.isLite, isFalse);
        expect(e.blockedModules, isEmpty);
        expect(e.isBlocked('hr'), isFalse);
      }
    });

    test('full with a list still hides nothing', () {
      final e = EditionInfo.fromJson({
        'edition_effective': 'full',
        'edition_blocked_modules': ['hr'],
      });
      expect(e.isBlocked('hr'), isFalse);
    });

    test('lite with the list hides exactly those modules', () {
      final e = EditionInfo.fromJson(_liteBody);
      expect(e.isLite, isTrue);
      expect(e.blockedModules, ['accounting', 'fixed_assets', 'hr', 'einvoice']);
      expect(e.isBlocked('hr'), isTrue);
      expect(e.isBlocked('accounting'), isTrue);
      expect(e.isBlocked('sales'), isFalse);
    });

    test('strange values never throw and never turn lite on by themselves', () {
      for (final v in <Object?>[1, true, null, <Object?>[], {'a': 1}, 'LITE', 'pro', '']) {
        expect(EditionInfo.fromJson({'edition_effective': v}).isLite, isFalse, reason: '$v');
      }
      final noList = EditionInfo.fromJson({'edition_effective': 'lite'});
      expect(noList.isLite, isTrue);
      expect(noList.blockedModules, isEmpty);
      for (final l in <Object?>['hr', 7, {'hr': 1}, null]) {
        final e = EditionInfo.fromJson({'edition_effective': 'lite', 'edition_blocked_modules': l});
        expect(e.blockedModules, isEmpty, reason: '$l');
      }
      final mixed = EditionInfo.fromJson({
        'edition_effective': 'lite',
        'edition_blocked_modules': ['hr', 3, null, 'hr', ['x'], 'accounting'],
      });
      expect(mixed.blockedModules, ['hr', 'accounting']);
    });

    test('toJson round-trips and equality is by value', () {
      final e = EditionInfo.fromJson(_liteBody);
      expect(EditionInfo.fromJson(e.toJson()), e);
      expect(EditionInfo.fromJson(e.toJson()).hashCode, e.hashCode);
      expect(EditionInfo.full, isNot(e));
    });
  });

  group('ApiError: 403 edition_not_enabled', () {
    const body = '{"error":"edition_not_enabled","code":"edition_not_enabled",'
        '"module":"hr","edition":"lite"}';

    test('the host body gives the code, the module and the flag', () {
      final e = ApiError.fromResponse(403, body);
      expect(e.kind, ApiErrorKind.forbidden);
      expect(e.code, 'edition_not_enabled');
      expect(e.module, 'hr');
      expect(e.isEditionNotEnabled, isTrue);
      expect(e.desktopUnavailable, isFalse);
    });

    test('an ordinary 403 and the same code on another status are not flagged', () {
      final plain = ApiError.fromResponse(403, '{"error":"permission_denied"}');
      expect(plain.isEditionNotEnabled, isFalse);
      expect(plain.module, isNull);
      expect(ApiError.fromResponse(403, 'not json').isEditionNotEnabled, isFalse);
      expect(ApiError.fromResponse(409, body).isEditionNotEnabled, isFalse);
    });

    test('a non-string module is ignored; the nested error shape works too', () {
      final odd = ApiError.fromResponse(403, '{"error":"edition_not_enabled","module":5}');
      expect(odd.isEditionNotEnabled, isTrue);
      expect(odd.module, isNull);
      final nested = ApiError.fromResponse(
          403, '{"error":{"code":"edition_not_enabled","module":"accounting"}}');
      expect(nested.isEditionNotEnabled, isTrue);
      expect(nested.module, 'accounting');
    });
  });

  group('DeviceLanClient.login keeps the edition', () {
    DeviceLanClient clientFor(String sessionBody) => DeviceLanClient(
          transport: FakeTransport(TransportKind.lan, handler: (r) {
            if (r.path == '/api/auth/session') return ApiResponse(200, sessionBody);
            return const ApiResponse(404, '{"error":"nf"}');
          }),
          headers: const ApiHeaderBuilder(appVersion: 't'),
          kind: 'pos',
          credentials: const ApiCredentials(deviceId: 'd1', deviceToken: 'TKN'),
        );

    test('an old host without the fields leaves the client on full', () async {
      final c = clientFor('{"token":"S","userId":7,"expiresInMs":1000}');
      expect(c.edition.isLite, isFalse);
      expect(await c.login(username: 'u', password: 'p'), 7);
      expect(c.edition, EditionInfo.full);
    });

    test('a lite host is remembered with its blocked modules', () async {
      final c = clientFor(
          '{"token":"S","userId":7,"edition_effective":"lite","edition_blocked_modules":["hr","accounting"]}');
      await c.login(username: 'u', password: 'p');
      expect(c.edition.isLite, isTrue);
      expect(c.edition.isBlocked('hr'), isTrue);
    });

    test('garbage edition fields do not fail the sign-in', () async {
      final c = clientFor(
          '{"token":"S","userId":7,"edition_effective":5,"edition_blocked_modules":{"x":1}}');
      expect(await c.login(username: 'u', password: 'p'), 7);
      expect(c.edition, EditionInfo.full);
    });
  });

  group('WhSessionInfo and AdminDevicesSnapshot', () {
    test('WhSessionInfo: absent = full, lite = list, garbage = full', () {
      expect(WhSessionInfo.fromJson(_whSession()).edition, EditionInfo.full);
      final lite = WhSessionInfo.fromJson(_whSession(_liteBody));
      expect(lite.edition.isLite, isTrue);
      expect(lite.edition.isBlocked('einvoice'), isTrue);
      final bad = WhSessionInfo.fromJson(_whSession({'edition_effective': 9, 'edition_blocked_modules': 1}));
      expect(bad.edition, EditionInfo.full);
    });

    test('AdminDevicesSnapshot: the optional edition field', () {
      Object payload([Object? edition = _absent]) => {
            'devices': <Object>[],
            'capabilities': ['commands.v2'],
            if (!identical(edition, _absent)) 'edition': edition,
          };
      expect(AdminDevicesSnapshot.fromPayload(payload()).edition, EditionInfo.full);
      final lite = AdminDevicesSnapshot.fromPayload(payload(_liteBody));
      expect(lite.edition.isBlocked('hr'), isTrue);
      expect(lite.edition.isBlocked('accounting'), isTrue);
      for (final bad in <Object?>['lite', 4, null, [1], {'edition_effective': 'lite', 'edition_blocked_modules': 'x'}]) {
        final s = AdminDevicesSnapshot.fromPayload(payload(bad));
        expect(s.edition.blockedModules, isEmpty, reason: '$bad');
      }
      // The strict parts stay strict.
      expect(() => AdminDevicesSnapshot.fromPayload({'devices': 1, 'capabilities': []}), throwsFormatException);
    });
  });

  test('CommandRejectCodes.editionNotEnabled is a known reject code', () {
    expect(CommandRejectCodes.editionNotEnabled, 'edition_not_enabled');
    expect(CommandRejectCodes.all, contains('edition_not_enabled'));
  });
}

const Object _absent = Object();
