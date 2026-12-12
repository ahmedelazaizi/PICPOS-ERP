/// PicPos cloud API (Phase I). See docs/mobile/ARCHITECTURE-I.md.
library;

import 'dart:io';

import 'src/db/database.dart';
import 'src/http/app.dart';
import 'src/security.dart';
import 'src/service/admin_service.dart';
import 'src/service/auth_service.dart';
import 'src/service/rate_limiter.dart';
import 'src/service/sync_service.dart';
import 'src/whatsapp/whatsapp.dart';

// Shared rules (tax, pricing, sale math, integrity, barcode): one package
// used by the server and the mobile app (packages/picpos_rules).
export 'package:picpos_rules/picpos_rules.dart';
export 'src/db/database.dart';
export 'src/http/app.dart';
export 'src/seed.dart';
export 'src/security.dart';
export 'src/service/admin_service.dart';
export 'src/service/auth_service.dart';
export 'src/service/desktop_service.dart';
export 'src/service/errors.dart';
export 'src/service/field_expenses.dart' show kMaxExpensePhotoBytes, kOverCustodyPolicies;
export 'src/service/field_geo.dart' show kGeoStatuses;
export 'src/service/rate_limiter.dart';
export 'src/service/sync_service.dart';
export 'src/whatsapp/whatsapp.dart';

/// Wires the services from environment variables.
class CloudConfig {
  CloudConfig(this.env);
  final Map<String, String> env;

  String get dbHost => env['DB_HOST'] ?? 'localhost';
  int get dbPort => int.tryParse(env['DB_PORT'] ?? '') ?? 5432;
  String get dbName => env['DB_NAME'] ?? 'picpos_cloud';
  String get dbUser => env['DB_USER'] ?? 'picpos';
  /// Local-development escape hatch: `PICPOS_ALLOW_DEV_DEFAULTS=true` permits
  /// the placeholder DB password when `DB_PASSWORD` is absent and a generated
  /// session key when `TOKEN_SECRET` is absent. Never set it in production:
  /// [devDefaultsProblem] refuses it outside a local-only process.
  bool get allowDevDefaults => env['PICPOS_ALLOW_DEV_DEFAULTS'] == 'true';

  /// Startup error when the dev escape hatch is on but the process is not
  /// local-only, or null. Dev defaults are refused when the server binds a
  /// non-loopback address (the default is every interface, so a dev run must
  /// set `BIND_ADDRESS=127.0.0.1`) or when the DB connection is encrypted
  /// (`DB_SSL=true`, a production trait).
  String? get devDefaultsProblem {
    if (!allowDevDefaults) return null;
    if (!bindAddress.isLoopback) {
      return 'PICPOS_ALLOW_DEV_DEFAULTS=true is refused: the server binds '
          '${bindAddress.address}, which is reachable from other machines. Dev '
          'defaults are for a local-only process: set BIND_ADDRESS=127.0.0.1, or '
          'remove the flag and set DB_PASSWORD and TOKEN_SECRET.';
    }
    if (dbSsl) {
      return 'PICPOS_ALLOW_DEV_DEFAULTS=true is refused together with DB_SSL=true: '
          'an encrypted database connection is a production setup. Remove the '
          'flag and set DB_PASSWORD and TOKEN_SECRET.';
    }
    return null;
  }

  /// True only when the dev escape hatch is on AND acceptable.
  bool get devDefaultsActive => allowDevDefaults && devDefaultsProblem == null;

  /// Fail closed: a missing/empty `DB_PASSWORD` throws unless
  /// [devDefaultsActive] (the flag is on explicitly, on a local-only process).
  String get dbPassword {
    final p = env['DB_PASSWORD'];
    if (p != null && p.isNotEmpty) return p;
    if (devDefaultsActive) return 'picpos';
    throw StateError(
      'DB_PASSWORD is missing: set it, or set PICPOS_ALLOW_DEV_DEFAULTS=true '
      'for local development only (uses a placeholder value).',
    );
  }
  bool get dbSsl => env['DB_SSL'] == 'true';
  int get port => int.tryParse(env['PORT'] ?? '') ?? 8080;

  /// Minimum `TOKEN_SECRET` length (the HMAC key of every session token).
  static const minTokenSecretLength = 32;

  /// Startup error for a missing/short `TOKEN_SECRET`, or null when fine. It
  /// used to be replaced by a random key with one stderr line: the server came
  /// up looking healthy while every session died on each restart and each
  /// instance signed with its own key. Now it is a startup error; only
  /// [devDefaultsActive] (local development) still generates one.
  String? get tokenSecretProblem {
    final s = env['TOKEN_SECRET'];
    if (s != null && s.length >= minTokenSecretLength) return null;
    if (devDefaultsActive) return null;
    return (s == null || s.isEmpty)
        ? 'TOKEN_SECRET is missing: set at least $minTokenSecretLength characters '
            '(e.g. `openssl rand -hex 32`). PICPOS_ALLOW_DEV_DEFAULTS=true generates '
            'one for local development only.'
        : 'TOKEN_SECRET is too short (${s.length} chars): at least '
            '$minTokenSecretLength are required (e.g. `openssl rand -hex 32`).';
  }

  /// Fail closed: throws [StateError] for [tokenSecretProblem].
  String get tokenSecret {
    final problem = tokenSecretProblem;
    if (problem != null) throw StateError(problem);
    final s = env['TOKEN_SECRET'];
    if (s == null || s.length < minTokenSecretLength) {
      stderr.writeln('[config] TOKEN_SECRET missing/short — dev defaults: using a random one (sessions reset on restart)');
      return randomToken();
    }
    return s;
  }

  String get adminKey => env['ADMIN_KEY'] ?? '';

  /// Minimum `ADMIN_KEY` length outside the explicit test escape hatch (S-5).
  static const minAdminKeyLength = 24;

  /// Test stacks only: `ALLOW_WEAK_ADMIN_KEY=1` accepts short admin keys.
  bool get allowWeakAdminKey => env['ALLOW_WEAK_ADMIN_KEY'] == '1';

  /// Startup error for an unacceptable `ADMIN_KEY`, or null when fine. An empty
  /// key is allowed (it disables the `/admin/*` routes).
  String? get adminKeyProblem {
    final k = adminKey;
    if (k.isEmpty || allowWeakAdminKey || k.length >= minAdminKeyLength) return null;
    return 'ADMIN_KEY is too short (${k.length} chars): at least $minAdminKeyLength are required. '
        'Generate one with e.g. `openssl rand -hex 32`, leave ADMIN_KEY empty to disable /admin/*, '
        'or set ALLOW_WEAK_ADMIN_KEY=1 on a throw-away TEST stack only.';
  }

  bool get seedDemo => env['SEED_DEMO'] == 'true';

  // ── Transport security (SEC-014) ──────────────────────────────────────────
  // Production: terminate TLS at a reverse proxy (see docs/ops/CLOUD-SERVER-DEPLOY.md)
  // and bind loopback (BIND_ADDRESS=127.0.0.1), or let the server terminate TLS
  // itself with TLS_CERT_FILE + TLS_KEY_FILE (PEM, optional TLS_KEY_PASSWORD).

  String? get tlsCertFile => _nonEmpty(env['TLS_CERT_FILE']);
  String? get tlsKeyFile => _nonEmpty(env['TLS_KEY_FILE']);
  String? get tlsKeyPassword => _nonEmpty(env['TLS_KEY_PASSWORD']);
  bool get tlsEnabled => tlsCertFile != null && tlsKeyFile != null;

  /// Address to bind (default: all IPv4 interfaces, as the docker stack needs).
  InternetAddress get bindAddress =>
      InternetAddress.tryParse(env['BIND_ADDRESS'] ?? '') ?? InternetAddress.anyIPv4;

  /// True when the server speaks plain HTTP on an externally reachable address.
  bool get plainHttpExposed => !tlsEnabled && !bindAddress.isLoopback;

  /// Startup error for an inconsistent transport configuration, or null.
  String? get tlsProblem {
    if ((tlsCertFile == null) != (tlsKeyFile == null)) {
      return tlsCertFile == null
          ? 'TLS_KEY_FILE is set but TLS_CERT_FILE is missing'
          : 'TLS_CERT_FILE is set but TLS_KEY_FILE is missing';
    }
    final raw = env['BIND_ADDRESS'];
    if (raw != null && raw.isNotEmpty && InternetAddress.tryParse(raw) == null) {
      return 'BIND_ADDRESS "$raw" is not an IP address';
    }
    return null;
  }

  /// Loads the PEM certificate chain + key. Throws when a file is unreadable
  /// (the server must not fall back to HTTP silently).
  SecurityContext buildSecurityContext() => SecurityContext()
    ..useCertificateChain(tlsCertFile!)
    ..usePrivateKey(tlsKeyFile!, password: tlsKeyPassword);

  static String? _nonEmpty(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
}

class CloudServices {
  CloudServices._(this.db, this.app, this.outbox);
  final CloudDatabase db;
  final CloudApp app;
  final WhatsAppOutbox outbox;

  static Future<CloudServices> create({
    required CloudDatabase db,
    required String tokenSecret,
    required String adminKey,
    WhatsAppProvider? provider,
    int pullOverlapMs = 2000,
    RateLimiter? loginLimiter,
    RateLimiter? pushLimiter,
    RateLimiter? adminLoginLimiter,
    RateLimiter? adminKeyLimiter,
  }) async {
    await db.migrate();
    final outbox = WhatsAppOutbox(db, provider ?? MockWhatsAppProvider());
    final app = CloudApp(
      db: db,
      auth: AuthService(db, SessionTokens(tokenSecret), loginLimiter: loginLimiter),
      sync: SyncService(db, pullOverlapMs: pullOverlapMs),
      outbox: outbox,
      adminKey: adminKey,
      pushLimiter: pushLimiter,
      adminKeyLimiter: adminKeyLimiter,
      // Distinct HMAC key: rep and admin session tokens are not interchangeable.
      admin: AdminService(db, SessionTokens('$tokenSecret|manage'), loginLimiter: adminLoginLimiter),
    );
    return CloudServices._(db, app, outbox);
  }
}
