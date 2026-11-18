// Edition gate B-1a: builds the (unsigned) licence payload. Shared by the
// issuer tool and the tests. Signing stays in `tool/` only: the app has no
// signing capability.

Map<String, Object?> buildLicensePayload({
  required String machineId,
  required String issuedAt,
  String edition = 'full',
  List<String> modules = const [],
  String? licenseId,
}) =>
    <String, Object?>{
      'v': 2,
      'machineId': machineId,
      'issuedAt': issuedAt,
      'edition': edition,
      'modules': modules,
      'licenseId': ?licenseId,
    };
