import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../services/power/keep_awake_service.dart';

/// Settings switch for `keep_awake_while_serving` (default ON): keeps the PC
/// from sleeping while the LAN/API server is running so paired phones stay
/// connected.
class KeepAwakeToggleTile extends StatefulWidget {
  const KeepAwakeToggleTile({super.key, this.service});

  /// Overrides [KeepAwakeService.instance] (tests).
  final KeepAwakeService? service;

  @override
  State<KeepAwakeToggleTile> createState() => _KeepAwakeToggleTileState();
}

class _KeepAwakeToggleTileState extends State<KeepAwakeToggleTile> {
  KeepAwakeService get _svc => widget.service ?? KeepAwakeService.instance;
  bool _value = true;

  @override
  void initState() {
    super.initState();
    _value = _svc.enabled;
    _svc.reloadSetting().then((_) {
      if (mounted) setState(() => _value = _svc.enabled);
    });
  }

  Future<void> _onChanged(bool v) async {
    setState(() => _value = v);
    await _svc.setEnabledPersisted(v);
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      key: const Key('keep_awake_toggle'),
      contentPadding: EdgeInsets.zero,
      value: _value,
      onChanged: _onChanged,
      title: Text(tr('منع سكون الجهاز أثناء تشغيل السيرفر')),
      subtitle: Text(tr(
          'يمنع نومَ الحاسوب وانقطاعَ الأجهزة المقترنة عند ترك الجهاز دون استخدام؛ قد يستهلك البطارية. '
          'للأمان الكامل على اللابتوب: اضبط «السكون» على «أبدًا» وعطّل توفير الطاقة لمحوّل Wi‑Fi من إعدادات ويندوز.')),
    );
  }
}