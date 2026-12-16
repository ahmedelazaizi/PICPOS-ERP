import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../services/cloud_sync/cloud_link_controller.dart';
import '../../widgets/settings/pairing_countdown.dart';
import '../../widgets/settings/pairing_qr_image.dart';
import '../../picpos_shell/picpos_dialog.dart';
import 'admin_pair_live_status.dart' show adminDevicesRefreshInterval;

class AdminActivationDialog extends StatefulWidget {
  const AdminActivationDialog({super.key, required this.controller, required this.userId});

  final CloudLinkController controller;
  final String userId;

  @override
  State<AdminActivationDialog> createState() => _AdminActivationDialogState();
}

class _AdminActivationDialogState extends State<AdminActivationDialog> {
  static final Set<String> _activeUsers = {};
  String? _secret;
  String? _qr;
  String? _previousHash;
  Map<String, dynamic>? _offer;
  Map<String, dynamic>? _phone;
  bool _proofMatched = false;
  Set<String> _knownIds = {};
  Timer? _timer;
  bool _busy = true;
  bool _changed = false;
  bool _confirmed = false;
  bool _reading = false;
  bool _ownsLock = false;
  bool _copied = false;
  String? _error;
  late final Future<void> _starting;

  @override
  void initState() {
    super.initState();
    _starting = _start();
  }

  Future<void> _start() async {
    if (!_activeUsers.add(widget.userId)) {
      setState(() { _busy = false; _error = tr('يوجد تفعيل جارٍ لهذا المستخدم'); });
      return;
    }
    _ownsLock = true;
    try {
      _previousHash = await widget.controller.adminMobilePasswordHash(widget.userId);
      final devices = await widget.controller.listAdminDevices();
      _knownIds = {for (final d in devices) '${d['deviceId']}'};
      final other = devices.any((d) => d['userGlobalId'] == widget.userId && d['revoked'] != true);
      if ((_previousHash?.isNotEmpty ?? false) || other) {
        if (!mounted) return;
        final hasPassword = _previousHash?.isNotEmpty ?? false;
        final accepted = await showPicPosConfirm(context,
          icon: Icons.warning_amber,
          title: tr('تأكيد التفعيل'),
          message: hasPassword
              ? tr('كلمة المرور أو التفعيل القديم سيبطل')
              : tr('لهذا المستخدم جهاز آخر؛ سيحتاج تفعيلاً جديداً'),
          details: [if (hasPassword && other)
            Text(tr('لهذا المستخدم جهاز آخر؛ سيحتاج تفعيلاً جديداً'))],
          confirmLabel: tr('متابعة'),
        );
        if (!mounted) return;
        if (accepted != true) {
          setState(() => _busy = false);
          await _close();
          return;
        }
      }
      final secret = canonicalActivationCode(generateActivationCode());
      _changed = true;
      await widget.controller.setAdminMobilePassword(widget.userId, secret);
      if (!mounted) return;
      final offer = await widget.controller.issueAdminPairingCode(widget.userId);
      if (!mounted) return;
      final expires = offer['expiresAt'];
      _secret = secret;
      _offer = offer;
      _qr = CloudPairingQr.encode(
        kind: CloudPairingKind.admin, cloudUrl: '${offer['cloudUrl']}',
        code: '${offer['code']}', desktopSigningKey: '${offer['desktopSigningKey']}',
        bind: offer['bind'] as String?, act: secret,
        expiresAt: expires is int ? DateTime.fromMillisecondsSinceEpoch(expires) : null,
      );
      setState(() => _busy = false);
      _timer = Timer.periodic(adminDevicesRefreshInterval, (_) => _poll());
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = tr('تعذّر التفعيل؛ أغلق الحوار للمحاولة مجدداً'); });
    }
  }

  Future<void> _poll() async {
    if (_reading || _phone != null) return;
    final offer = _offer;
    if (offer == null) return;
    final expires = offer['expiresAt'];
    if (expires is int && DateTime.now().millisecondsSinceEpoch >= expires) {
      await _close();
      return;
    }
    _reading = true;
    try {
      final devices = await widget.controller.listAdminDevices();
      for (final d in devices) {
        final id = d['deviceId'];
        final pub = d['devicePublicKey'];
        final proof = d['deviceKeyProof'];
        if (id is! String || d['revoked'] == true ||
            d['userGlobalId'] != widget.userId || _knownIds.contains(id)) continue;
        final matched = pub is String && proof is String && verifyBindProof(
          proof: proof, bind: '${offer['bind']}', deviceId: id,
          devicePublicKey: pub, cloudCode: '${offer['code']}');
        if (!mounted || _busy) break;
        final secret = _secret;
        setState(() {
          _phone = d;
          _proofMatched = matched;
          if (matched) { _qr = null; _secret = null; }
        });
        if (matched && secret != null) await _clearClipboard(secret);
        _timer?.cancel();
        break;
      }
    } catch (_) {
      // The next scheduled read retries a transient failure.
    } finally {
      _reading = false;
    }
  }

  Future<void> _clearClipboard(String secret) async {
    if (!_copied) return;
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboard?.text == secret) await Clipboard.setData(ClipboardData(text: ''));
  }

  Future<void> _close() async {
    if (_busy) return;
    final secret = _secret;
    setState(() { _busy = true; _qr = null; _secret = null; });
    _timer?.cancel();
    try {
      if (secret != null) await _clearClipboard(secret);
      if (_changed && !_confirmed) {
        await widget.controller.restoreAdminMobilePasswordHash(widget.userId, _previousHash ?? '');
        _changed = false;
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = tr('تعذّرت استعادة التفعيل؛ أعد المحاولة'); });
    }
  }

  Future<void> _accept() async {
    setState(() => _busy = true);
    try {
      await widget.controller.markAdminActivation(widget.userId);
      _confirmed = true;
      if (mounted) setState(() => _busy = false);
      await _close();
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = tr('تعذّر حفظ التفعيل؛ أعد المحاولة'); });
    }
  }

  Future<void> _revoke() async {
    final phone = _phone;
    if (phone == null) return;
    setState(() => _busy = true);
    try {
      await widget.controller.revokeAdminDevice('${phone['deviceId']}');
      if (mounted) setState(() => _busy = false);
      await _close();
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = tr('تعذّر إلغاء الربط؛ أعد المحاولة'); });
    }
  }

  Future<void> _recoverAfterDispose() async {
    try {
      await _starting;
      if (_changed && !_confirmed) {
        await widget.controller.restoreAdminMobilePasswordHash(widget.userId, _previousHash ?? '');
      }
    } catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack,
        library: 'admin activation restoration'));
    } finally {
      _activeUsers.remove(widget.userId);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_ownsLock) unawaited(_recoverAfterDispose());
    _secret = null;
    _qr = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phone = _phone;
    final offer = _offer;
    final secret = _secret;
    final qr = _qr;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) { if (!didPop && !_busy) _close(); },
      child: PicPosDialog(
        icon: Icons.qr_code,
        title: tr('تفعيل وربط جوال'),
        cancelLabel: phone != null ? tr('إلغاء') : tr('إغلاق'),
        onCancel: () { if (!_busy) { if (phone != null) { _revoke(); } else { _close(); } } },
        primaryAction: phone == null ? null : PicPosDialogAction(
          label: tr('هذا جهازي'), onPressed: _busy ? null : _accept),
        body: [
          if (_busy) const CircularProgressIndicator(),
          if (_error != null) Text(_error!),
          if (phone != null) ...[
            Text(_proofMatched
              ? tr('اقترن جهاز الآن: {name} · {time}', {
                  'name': '${phone['deviceName'] ?? phone['deviceId']}',
                  'time': '${phone['pairedAt'] ?? DateTime.now()}',
                })
              : tr('ظهر جهاز جديد: {name} · {time}', {
                  'name': '${phone['deviceName'] ?? phone['deviceId']}',
                  'time': '${phone['pairedAt'] ?? DateTime.now()}',
                })),
            if (!_proofMatched) Text(tr('لم يثبت أن الجهاز استخدم هذا الرمز؛ قارن البصمة قبل توثيقه')),
          ],
          if (qr != null && secret != null && offer != null) ...[
            Text(tr('لا تعرض هذا الرمز ولا تصوّره لأحد')),
            PairingQrImage(key: const Key('admin_activation_qr'), data: qr, size: 240),
            if (offer['expiresAt'] is int)
              PairingCountdown(expiresAt: DateTime.fromMillisecondsSinceEpoch(offer['expiresAt'] as int)),
            SelectableText('${offer['code']}', textDirection: TextDirection.ltr),
            SelectableText('${offer['cloudUrl']}', textDirection: TextDirection.ltr),
            Text(tr('رمز التفعيل')),
            SelectableText(formatActivationCode(secret), key: const Key('admin_activation_code'), textDirection: TextDirection.ltr),
            TextButton.icon(onPressed: () async {
              await Clipboard.setData(ClipboardData(text: secret));
              _copied = true;
            }, icon: const Icon(Icons.copy), label: Text(tr('نسخ رمز التفعيل'))),
          ],
        ],
      ),
    );
  }
}
