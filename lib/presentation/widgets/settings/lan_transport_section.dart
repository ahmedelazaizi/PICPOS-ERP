import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../services/lan_tls/lan_tls_manager.dart';
import '../../../services/network_service.dart';

/// SEC-007: shows the LAN transport security state next to the pairing code and
/// holds the two operator controls - the explicit legacy-HTTP opt-out and the
/// certificate rotation. Changes apply the next time the server starts.
class LanTransportSection extends StatefulWidget {
  const LanTransportSection({super.key, this.loadFingerprint});

  /// Replaces the lookup of the certificate fingerprint (tests only).
  final Future<String?> Function()? loadFingerprint;

  @override
  State<LanTransportSection> createState() => _LanTransportSectionState();
}

class _LanTransportSectionState extends State<LanTransportSection> {
  final _ns = NetworkService.instance;
  String? _fingerprint;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final fp = widget.loadFingerprint != null
        ? await widget.loadFingerprint!()
        : _ns.serverCertFingerprint ?? await _ns.lanTransport.manager.storedFingerprint();
    if (mounted) setState(() => _fingerprint = fp);
  }

  @override
  Widget build(BuildContext context) {
    final legacy = _ns.lanTransport.mode == LanTransportMode.legacyHttp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Text(
          legacy
              ? tr('⚠️ النقل على الشبكة المحلية: HTTP غير مشفَّر (خيار قديم)')
              : tr('🔒 النقل على الشبكة المحلية: HTTPS مع تثبيت بصمة الشهادة'),
          style: TextStyle(fontWeight: FontWeight.bold, color: legacy ? Colors.orange : Colors.green),
        ),
        if (!legacy && _fingerprint != null) ...[
          const SizedBox(height: 4),
          Text(tr('بصمة شهادة الخادم (SHA-256)'), style: const TextStyle(fontSize: FontScale.micro)),
          SelectableText(_fingerprint!, style: const TextStyle(fontSize: FontScale.micro, fontFamily: 'monospace')),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('lan_transport.copy_fingerprint'),
              icon: const Icon(Icons.copy, size: IconScale.compact),
              label: Text(tr('نسخ البصمة'), style: const TextStyle(fontSize: FontScale.micro)),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _fingerprint!));
                if (context.mounted) AppToast.show(context, tr('تم نسخ البصمة'));
              },
            ),
          ),
        ],
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(tr('السماح بـ HTTP غير مشفَّر (خيار قديم — غير موصى به)')),
          subtitle: Text(tr('يسري عند إعادة تشغيل الخادم')),
          value: legacy,
          onChanged: (v) async {
            _ns.lanTransport.setLegacyHttp(v);
            await _ns.saveSettings();
            await _refresh();
          },
        ),
        if (!legacy)
          TextButton.icon(
            icon: const Icon(Icons.autorenew, size: IconScale.small),
            label: Text(tr('تدوير الشهادة (يتطلب إعادة إقران كل الأجهزة)')),
            onPressed: () async {
              await _ns.lanTransport.manager.rotate();
              await _refresh();
              if (context.mounted) {
                AppToast.show(context, tr('تم تدوير الشهادة. أعد تشغيل الخادم ثم أعد إقران الأجهزة.'));
              }
            },
          ),
      ],
    );
  }
}
