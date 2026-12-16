@Tags(['postgres'])
library;

// E2E (A5): «رمز التفعيل» بين الطرفين على خادم سحابة حقيقي عبر HTTP.
// تجزئة الحزمة (`hashMobilePassword(canonicalActivationCode(code))`) تُدفع إلى
// `POST /desktop/users` كما يفعل المكتب، ثم يقترن جهاز ويدخل الخادم الحقيقي
// (`verifyPin` في server/lib/src/security.dart) بالرمز القانوني.
//
// دوال الحزمة تعمل في عملية مساعدة بإعدادات حزمة العميل
// (packages/picpos_api_client/test/e2e/support/activation_codec_helper.dart) لأن الخادم
// لا يعتمد على تلك الحزمة؛ لا يُنسخ أي منطق تجزئة إلى هنا.
//
// ما لا يغطيه هذا الملف: انتهاء مدة القفل (15 دقيقة) لأن الخادم يعمل في عملية فرعية
// بساعة النظام ولا يتيح الاختبار تقديمها دون تعديل الإنتاج؛ يغطيه
// server/test/m1_admin_test.dart بساعة محقونة.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/e2e_cloud.dart';

const _uuid = Uuid();

/// ما يفعله المكتب قبل الدفع: توحيد الرمز قانونياً ثم تجزئته. تعطيله هنا هو «الطفرة»
/// التي يجب أن تُسقط الاختبار (1): يُجزَّأ عندها الشكل المعروض بأحرف صغيرة.
const _desktopCanonicalizes = true;

/// عملية مساعدة تشغّل دوال حزمة picpos_api_client الحقيقية.
class _Codec {
  _Codec._(this._proc, this._lines);

  final Process _proc;
  final StreamIterator<String> _lines;
  Future<void> _tail = Future<void>.value();

  static Future<_Codec> start() async {
    final pkg = _findClientDir();
    final proc = await Process.start(
      Platform.environment['E2E_DART'] ?? 'dart',
      [
        '--packages=${pkg.path}${Platform.pathSeparator}.dart_tool${Platform.pathSeparator}package_config.json',
        'test${Platform.pathSeparator}e2e${Platform.pathSeparator}support${Platform.pathSeparator}'
            'activation_codec_helper.dart',
      ],
      workingDirectory: pkg.path,
      runInShell: Platform.isWindows,
    );
    unawaited(proc.stderr.drain<void>());
    return _Codec._(proc, StreamIterator(proc.stdout.transform(utf8.decoder).transform(const LineSplitter())));
  }

  static Directory _findClientDir() {
    var d = Directory.current.absolute;
    for (var i = 0; i < 6; i++) {
      final sep = Platform.pathSeparator;
      final dir = Directory('${d.path}${sep}packages${sep}picpos_api_client');
      if (File('${dir.path}${sep}test${sep}e2e${sep}support${sep}activation_codec_helper.dart').existsSync()) return dir;
      d = d.parent;
    }
    throw StateError('packages/picpos_api_client not found above ${Directory.current.path}');
  }

  Future<Map<String, dynamic>> _ask(Map<String, Object?> req) {
    final done = _tail.then((_) async {
      _proc.stdin.writeln(jsonEncode(req));
      if (!await _lines.moveNext().timeout(const Duration(minutes: 2))) throw StateError('codec helper exited');
      return (jsonDecode(_lines.current) as Map).cast<String, dynamic>();
    });
    _tail = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  Future<String> _value(Map<String, Object?> req) async {
    final r = await _ask(req);
    if (r['value'] is! String) throw StateError('codec helper: ${r['error']}');
    return r['value'] as String;
  }

  Future<String> generate() => _value({'op': 'generate'});
  Future<String> canonical(String input) => _value({'op': 'canonical', 'input': input});
  Future<String> format(String input) => _value({'op': 'format', 'input': input});
  Future<String> hash(String input) => _value({'op': 'hash', 'input': input});

  /// سبب رفض `canonicalActivationCode` (bad_length/bad_char) أو null إن قُبل.
  Future<String?> canonicalError(String input) async => (await _ask({'op': 'canonical', 'input': input}))['error'] as String?;

  Future<void> close() async {
    try {
      await _proc.stdin.close();
    } on Object {
      // already gone
    }
    await _proc.exitCode.timeout(const Duration(seconds: 20), onTimeout: () {
      _proc.kill();
      return -1;
    });
  }
}

/// «لا تغيير» لحقل mobilePasswordHash: المفتاح لا يُرسل أصلاً.
const Object _omit = Object();

void main() {
  late E2eCloud cloud;
  late _Codec codec;
  late Map<String, String> desk;
  final pub = base64.encode(List<int>.generate(32, (i) => i + 1));

  // كل ما رُدّ من الخادم (للبند 7) وكل كلمات المرور المرسلة وكل رمز حقيقي مُدفوع.
  final transcript = <String>[];
  final sentPasswords = <String>{};
  final realCodes = <String>{};
  final versions = <String, int>{};

  // ignore: avoid_print
  void observe(String what, Object? value) => print('A5_OBSERVE $what => $value');

  Future<E2eResponse> api(String method, String path, {Object? body, Map<String, String> headers = const {}}) async {
    final r = await cloud.call(method, path, body: body, headers: headers);
    transcript.add('$method $path -> ${r.status} ${jsonEncode(r.json)} ${jsonEncode(r.headers)}');
    return r;
  }

  Future<String> desktopHash(String code) async {
    final text = _desktopCanonicalizes ? await codec.canonical(code) : (await codec.format(code)).toLowerCase();
    return codec.hash(text);
  }

  /// دفع المستخدم كما يفعل المكتب عبر `POST /desktop/users` (يزيد الإصدار تلقائياً).
  Future<E2eResponse> push(String gid, String username,
      {Object? hash = _omit, bool enabled = true, List<String>? perms}) {
    final v = versions[gid] = (versions[gid] ?? 0) + 1;
    return api('POST', '/desktop/users', headers: desk, body: {
      'users': [
        {
          'globalId': gid,
          'username': username,
          'displayName': 'User $username',
          'locale': 'ar',
          'mobileEnabled': enabled,
          if (hash != _omit) 'mobilePasswordHash': hash,
          'permissions': perms ?? ['mobile_admin_access', 'dashboard_sales_today'],
          'branchScope': <int>[],
          'require2fa': false,
          'version': v,
        },
      ],
    });
  }

  /// تفعيل كامل على المكتب: رمز عشوائي ← تجزئة الحزمة ← دفع. يعيد الرمز القانوني.
  Future<String> activate(String gid, String username, {bool enabled = true}) async {
    final code = await codec.generate();
    realCodes.add(code);
    final r = await push(gid, username, hash: await desktopHash(code), enabled: enabled);
    expect(r.status, 200, reason: '$r');
    expect(r.json['applied'], 1, reason: '$r');
    return code;
  }

  Future<Map<String, String>> pair(String gid) async {
    final c = await api('POST', '/desktop/admin-pairing-codes', headers: desk, body: {'userGlobalId': gid});
    expect(c.status, 201, reason: '$c');
    final deviceId = _uuid.v4();
    final p = await api('POST', '/manage/pair',
        body: {'code': c.json['code'], 'deviceId': deviceId, 'deviceName': 'Pixel', 'appVersion': '0.2.0'});
    expect(p.status, 200, reason: '$p');
    return {'authorization': 'Bearer ${p.json['deviceToken']}', 'x-device-id': deviceId};
  }

  Future<E2eResponse> login(Map<String, String> dh, String username, String password) {
    sentPasswords.add(password);
    return api('POST', '/manage/login', headers: dh, body: {'username': username, 'password': password});
  }

  setUpAll(() async {
    codec = await _Codec.start();
    // حدّ الاقتران يُرفع كي لا تستهلك الحالات ميزانية 5/10 دقائق (انظر e2e_server.dart).
    cloud = await E2eCloud.start(pairLimit: 200);
    desk = await cloud.desktopLink(cloud.companyA);
    final key = await api('POST', '/desktop/link/signing-key', headers: desk, body: {'publicKey': pub, 'decimals': 3});
    expect(key.status, 204, reason: '$key');
  });
  tearDownAll(() async {
    await cloud.stop();
    await codec.close();
  });

  test('1) رمز مولَّد بتجزئة الحزمة يدخل الخادم الحقيقي بالصيغة القانونية', () async {
    final code = await codec.generate();
    expect(code, matches(RegExp(r'^[A-HJ-NP-Z2-9]{16}$')));
    final hash = await desktopHash(code);
    expect(hash, startsWith(r'pbkdf2$120000$'));
    realCodes.add(code);

    final push1 = await push('a5-compat', 'compat', hash: hash);
    expect(push1.status, 200, reason: '$push1');
    observe('push users', '${push1.status} ${jsonEncode(push1.json)}');

    final dh = await pair('a5-compat');
    final r = await login(dh, 'compat', code);
    expect(r.status, 200, reason: '$r');
    observe('login ok keys', (r.json.keys.toList()..sort()));
    expect(r.json['sessionToken'], isA<String>());
    final user = (r.json['user'] as Map).cast<String, dynamic>();
    observe('login ok user keys', (user.keys.toList()..sort()));
    // افتراض mobile_admin الوهمي: user في ردّ الدخول يحمل permissions.
    expect(user['permissions'], containsAll(['mobile_admin_access', 'dashboard_sales_today']));
    expect(user['username'], 'compat');
    expect(user.containsKey('password_hash') || user.containsKey('passwordHash'), isFalse);

    // الجلسة الناتجة صالحة فعلاً.
    final snaps = await api('GET', '/manage/snapshots', headers: {...dh, 'x-session-token': r.json['sessionToken'] as String});
    expect(snaps.status, 200, reason: '$snaps');
  });

  test('2) الصيغة المعروضة تنجح بعد التوحيد على الهاتف وتفشل مباشرة بلا توحيد', () async {
    final code = await activate('a5-format', 'fmt');
    final dh = await pair('a5-format');

    final shown = await codec.format(code);
    expect(shown, matches(RegExp(r'^[A-Z2-9]{4}(-[A-Z2-9]{4}){3}$')));
    final typed = shown.toLowerCase(); // ما قد يكتبه المستخدم يدوياً
    final compactLower = code.toLowerCase();

    // بلا توحيد: كلها تفشل عند الخادم (التوحيد ضروري على الهاتف).
    for (final raw in [shown, typed, compactLower, ' $code ']) {
      final r = await login(dh, 'fmt', raw);
      expect(r.status, 401, reason: 'غير القانوني يجب أن يفشل: $r');
      expect(r.error, 'invalid_credentials');
      observe('raw non-canonical', '${r.status} ${r.error}');
    }

    // بعد توحيد الهاتف (canonicalActivationCode) تنجح.
    for (final input in [typed, shown, '  $compactLower  ']) {
      final canonical = await codec.canonical(input);
      expect(canonical, code);
    }
    final ok = await login(dh, 'fmt', await codec.canonical(typed));
    expect(ok.status, 200, reason: '$ok');
  });

  test('3) رمز خاطئ ⇒ invalid_credentials دون تسريب', () async {
    final code = await activate('a5-wrong', 'wrong');
    final dh = await pair('a5-wrong');
    final other = await codec.generate();
    expect(other, isNot(code));

    final bad = await login(dh, 'wrong', other);
    expect(bad.status, 401, reason: '$bad');
    expect(bad.json, {'error': 'invalid_credentials'}, reason: 'لا حقول إضافية (لا تلميح ولا retryAfter)');
    expect(bad.headers.containsKey('retry-after'), isFalse);
    observe('wrong code', '${bad.status} ${jsonEncode(bad.json)}');

    // اسم مستخدم خاطئ بالرمز الصحيح: الرد نفسه تماماً (لا يكشف أي الحقلين أخطأ).
    final badUser = await login(dh, 'someone-else', code);
    expect(badUser.status, 401);
    expect(badUser.json, bad.json);
    observe('wrong username, right code', '${badUser.status} ${jsonEncode(badUser.json)}');

    // الصحيح ينجح بعدها ويصفّر العدّاد.
    expect((await login(dh, 'wrong', code)).status, 200);
  });

  test('4) إعادة التفعيل: القديم يفشل والجديد ينجح', () async {
    final oldCode = await activate('a5-reissue', 'reissue');
    final dh = await pair('a5-reissue');
    final first = await login(dh, 'reissue', oldCode);
    expect(first.status, 200, reason: '$first');
    final oldSession = {...dh, 'x-session-token': first.json['sessionToken'] as String};

    final newCode = await activate('a5-reissue', 'reissue');
    expect(newCode, isNot(oldCode));

    final stale = await login(dh, 'reissue', oldCode);
    expect(stale.status, 401, reason: '$stale');
    expect(stale.error, 'invalid_credentials');
    observe('old code after reissue', '${stale.status} ${stale.error}');

    final fresh = await login(dh, 'reissue', newCode);
    expect(fresh.status, 200, reason: '$fresh');

    // جلسة قبل إعادة التفعيل: ما يعيده الخادم فعلاً (تُسجَّل ولا تُفترض).
    final before = await api('GET', '/manage/snapshots', headers: oldSession);
    observe('session issued before reissue, GET /manage/snapshots', '${before.status} ${before.error}');
    expect(before.status, 200, reason: 'الخادم لا يبطل الجلسات القائمة عند تغيير التجزئة: $before');
  });

  test('5) خمس محاولات خاطئة ⇒ قفل المستخدم والصحيح يُرفض', () async {
    final code = await activate('a5-lock', 'lock');
    final dh = await pair('a5-lock');
    final other = await codec.generate();

    for (var i = 1; i <= 5; i++) {
      final r = await login(dh, 'lock', other);
      expect(r.status, 401, reason: 'المحاولة $i: $r'); // الخامسة نفسها تُرجع 401 وتفعّل القفل
      expect(r.error, 'invalid_credentials');
    }
    final locked = await login(dh, 'lock', code);
    expect(locked.status, 429, reason: '$locked');
    expect(locked.error, 'user_locked');
    final retryHeader = int.parse(locked.headers['retry-after']!);
    expect(retryHeader, inInclusiveRange(800, 15 * 60), reason: 'lockoutFor = 15 دقيقة');
    // لا حقل retryAfterSeconds في الجسم؛ المدة في ترويسة Retry-After فقط.
    expect(locked.json.containsKey('retryAfterSeconds'), isFalse, reason: '${locked.json}');
    expect(locked.json, {'error': 'user_locked'});
    observe('locked login', '${locked.status} body=${jsonEncode(locked.json)} retry-after=$retryHeader');

    final still = await login(dh, 'lock', code);
    expect(still.status, 429, reason: 'الصحيح يرفض طوال القفل: $still');

    // إعادة تفعيل من المكتب (تجزئة جديدة) تصفّر القفل (admin_service.dart:222-225).
    final fresh = await activate('a5-lock', 'lock');
    final back = await login(dh, 'lock', fresh);
    expect(back.status, 200, reason: 'دفع تجزئة جديدة يفك القفل: $back');
    // انتهاء مدة القفل بالوقت غير مختبر هنا (ساعة الخادم في عملية فرعية) — انظر رأس الملف.
  });

  group('6) إبطال المكتب', () {
    test('6أ) تجزئة null: يبقى الجهاز، والرمز القديم يفشل، ولا رمز اقتران جديد', () async {
      final code = await activate('a5-null', 'nullhash');
      final dh = await pair('a5-null');
      expect((await login(dh, 'nullhash', code)).status, 200);

      final r = await push('a5-null', 'nullhash', hash: null);
      expect(r.status, 200, reason: '$r');
      final denied = await login(dh, 'nullhash', code);
      observe('login after null hash', '${denied.status} ${denied.error}');
      expect(denied.status, 401, reason: '$denied');
      expect(denied.error, 'invalid_credentials');

      final pc = await api('POST', '/desktop/admin-pairing-codes', headers: desk, body: {'userGlobalId': 'a5-null'});
      observe('pairing code after null hash', '${pc.status} ${pc.error}');
      expect(pc.status, 409, reason: '$pc');
      expect(pc.error, 'mobile_password_missing');
    });

    test('6ب) تجزئة نص فارغ: يرفضها الخادم ولا تُطبَّق', () async {
      final code = await activate('a5-empty', 'emptyhash');
      final dh = await pair('a5-empty');
      final r = await push('a5-empty', 'emptyhash', hash: '');
      observe('push empty-string hash', '${r.status} ${jsonEncode(r.json)}');
      expect(r.status, 400, reason: '$r');
      expect(r.error, 'invalid_password_hash');
      // لم تُطبَّق: الرمز القديم ما زال يعمل.
      expect((await login(dh, 'emptyhash', code)).status, 200);
    });

    test('6ج) تعطيل المستخدم: الأجهزة تُبطَل (device_revoked) والاقتران بعده mobile_access_denied', () async {
      final code = await activate('a5-off', 'off');
      final dh = await pair('a5-off');
      expect((await login(dh, 'off', code)).status, 200);

      // رمز اقتران صادر قبل التعطيل لاستعماله بعده.
      final pc = await api('POST', '/desktop/admin-pairing-codes', headers: desk, body: {'userGlobalId': 'a5-off'});
      expect(pc.status, 201, reason: '$pc');

      final r = await push('a5-off', 'off', hash: await desktopHash(code), enabled: false);
      expect(r.status, 200, reason: '$r');
      expect(r.json['devicesRevoked'], 1, reason: '$r');

      final denied = await login(dh, 'off', code);
      observe('login after disable (paired device)', '${denied.status} ${denied.error}');
      expect(denied.status, 401, reason: '$denied');
      expect(denied.error, 'device_revoked');

      final pair2 = await api('POST', '/manage/pair', body: {
        'code': pc.json['code'],
        'deviceId': _uuid.v4(),
        'deviceName': 'Pixel',
        'appVersion': '0.2.0',
      });
      observe('pair after disable', '${pair2.status} ${pair2.error}');
      expect(pair2.status, 403, reason: '$pair2');
      expect(pair2.error, 'mobile_access_denied');
    });

    test('6د) دفع المستخدم دون حقل التجزئة لا يغيّر الرمز', () async {
      final code = await activate('a5-keep', 'keep');
      final dh = await pair('a5-keep');
      final r = await push('a5-keep', 'keep'); // hash omitted
      expect(r.status, 200, reason: '$r');
      expect((await login(dh, 'keep', code)).status, 200);
    });
  });

  test('7) الخادم لا يخزّن ولا يعيد نص الرمز في أي ردّ أو سجل', () async {
    expect(realCodes.length, greaterThanOrEqualTo(8));
    final needles = <String>{};
    for (final c in realCodes) {
      needles
        ..add(c)
        ..add(c.toLowerCase())
        ..add(await codec.format(c))
        ..add((await codec.format(c)).toLowerCase());
    }
    needles.addAll(sentPasswords.where((p) => p.length >= 12)); // كل ما أُرسل كحقل password (صحيحاً أو خاطئاً)

    // (أ) كل ردود الخادم (الجسم والترويسات) خلال الاختبارات.
    final all = transcript.join('\n');
    for (final n in needles) {
      expect(all.contains(n), isFalse, reason: 'نص رمز ظهر في ردّ للخادم');
    }
    // (ب) stderr الخادم.
    for (final n in needles) {
      expect(cloud.serverStderr.contains(n), isFalse, reason: 'نص رمز ظهر في stderr الخادم');
    }
    // (ج) محتوى كل جداول المخطط في قاعدة الاختبار (يشمل audit_log وadmin_users وpairing_codes…).
    final env = Platform.environment;
    final conn = await Connection.open(
      Endpoint(
        host: env['TEST_DB_HOST'] ?? 'localhost',
        port: int.parse(env['TEST_DB_PORT'] ?? '55432'),
        database: env['TEST_DB_NAME'] ?? 'picpos_cloud',
        username: env['TEST_DB_USER'] ?? 'picpos',
        password: env['TEST_DB_PASSWORD'] ?? 'picpos_test_only',
      ),
      settings: ConnectionSettings(sslMode: SslMode.disable),
    );
    try {
      final tables = await conn.execute(
          "SELECT table_schema, table_name FROM information_schema.tables "
          "WHERE table_schema LIKE 'e2e\\_%' AND table_type='BASE TABLE'");
      expect(tables, isNotEmpty, reason: 'لم يُعثر على مخطط الخادم الاختباري');
      var rowsScanned = 0;
      var sawHash = false;
      for (final t in tables) {
        final q = '"${t[0]}"."${t[1]}"';
        final rows = await conn.execute('SELECT x::text FROM $q x');
        for (final row in rows) {
          final text = row[0] as String;
          rowsScanned++;
          if (text.contains(r'pbkdf2$')) sawHash = true;
          for (final n in needles) {
            expect(text.contains(n), isFalse, reason: 'نص رمز مخزَّن في جدول ${t[1]}');
          }
        }
      }
      expect(sawHash, isTrue, reason: 'الفحص غير فارغ: التجزئة موجودة فعلاً في admin_users');
      observe('db scan', '${tables.length} tables, $rowsScanned rows, ${needles.length} needles, none found');
    } finally {
      await conn.close();
    }
  });
}
