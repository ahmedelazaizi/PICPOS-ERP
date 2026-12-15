import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/utils/technical_input.dart';

/// Length of a desktop link secret: the cloud mints it from 32 random bytes
/// encoded as unpadded base64url (`randomToken()` in the cloud server).
const int cloudLinkSecretLength = 43;

/// Why a cloud-link form is refused; each message is simple Arabic that is
/// shown under its field. A null field means that field is fine.
class CloudLinkFormErrors {
  const CloudLinkFormErrors({this.url, this.linkId, this.secret});

  final String? url;
  final String? linkId;
  final String? secret;

  bool get isEmpty => url == null && linkId == null && secret == null;
}

final RegExp _uuidShape = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
final RegExp _secretChars = RegExp(r'^[A-Za-z0-9_-]+$');
final RegExp _hostName = RegExp(
  r'^(?=.{1,253}$)([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$',
);

/// Checks the three link fields before anything is stored.
///
/// An all-empty form that is not switched on passes (it just clears the
/// link); a non-empty field is always checked. [hasStoredSecret] lets an
/// empty [secret] keep the one already stored.
CloudLinkFormErrors validateCloudLinkForm({
  required bool enabled,
  required String url,
  required String linkId,
  required String secret,
  required bool hasStoredSecret,
}) {
  return CloudLinkFormErrors(
    url: _urlError(sanitizeTechnicalInput(url), required: enabled),
    linkId: _linkIdError(sanitizeTechnicalInput(linkId), required: enabled),
    secret: _secretError(
      sanitizeTechnicalInput(secret),
      required: enabled && !hasStoredSecret,
    ),
  );
}

String? _urlError(String url, {required bool required}) {
  if (url.isEmpty) return required ? tr('أدخل عنوان السيرفر السحابي') : null;
  if (!url.toLowerCase().startsWith('https://')) {
    return tr('يجب أن يبدأ العنوان بـ https://');
  }
  final bad = tr('عنوان السيرفر غير صحيح. مثال: https://cloud.example.com:8443');
  final uri = Uri.tryParse(url);
  if (uri == null || uri.userInfo.isNotEmpty) return bad;
  final host = uri.host;
  if (host.isEmpty) return bad;
  final numericOnly = RegExp(r'^[0-9.]+$').hasMatch(host);
  final hostOk = host.contains(':') // IPv6 literal (Uri already parsed it)
      ? true
      : numericOnly
          ? InternetAddressLike.isIpv4(host)
          : _hostName.hasMatch(host);
  if (!hostOk) return bad;
  if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) return bad;
  return null;
}

String? _linkIdError(String linkId, {required bool required}) {
  if (linkId.isEmpty) return required ? tr('أدخل معرّف الربط') : null;
  if (_uuidShape.hasMatch(linkId)) return null;
  return tr('هذا ليس معرّف ربط. المعرّف يشبه: 3f2a…-…');
}

String? _secretError(String secret, {required bool required}) {
  if (secret.isEmpty) return required ? tr('أدخل مفتاح الربط') : null;
  if (secret.length < cloudLinkSecretLength) {
    return tr('المفتاح ناقص: {n} حرفاً من {total}. الصقه بدل كتابته', {
      'n': secret.length,
      'total': cloudLinkSecretLength,
    });
  }
  if (secret.length > cloudLinkSecretLength || !_secretChars.hasMatch(secret)) {
    return tr('المفتاح غير صحيح. الصقه كما استلمته');
  }
  return null;
}

/// Dotted-quad IPv4 literal check (kept apart so the validator needs no
/// `dart:io`).
class InternetAddressLike {
  static bool isIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    return parts.every((p) {
      final n = int.tryParse(p);
      return n != null && n >= 0 && n <= 255 && p == '$n';
    });
  }
}
