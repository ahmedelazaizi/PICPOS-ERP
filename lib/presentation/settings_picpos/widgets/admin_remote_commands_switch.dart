import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/cloud_sync/cloud_link_controller.dart';

/// Master switch of admin_security_plan §4.4.4: while off — the RC1 default
/// until the owner turns it on here — this desktop refuses every command
/// relayed from an admin phone (`remote_commands_disabled`).
/// A local setting: the cloud can neither flip it nor see it.
class AdminRemoteCommandsToggle extends StatefulWidget {
  const AdminRemoteCommandsToggle({super.key, required this.controller, this.hasVerifiedPhone = false});

  final CloudLinkController controller;
  final bool hasVerifiedPhone;

  @override
  State<AdminRemoteCommandsToggle> createState() => _AdminRemoteCommandsToggleState();
}

class _AdminRemoteCommandsToggleState extends State<AdminRemoteCommandsToggle> {
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    widget.controller.adminRemoteCommandsEnabled().then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  Future<void> _set(bool value) async {
    setState(() => _enabled = value);
    await widget.controller.setAdminRemoteCommandsEnabled(value);
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: const Key('ld_admin_remote_commands_switch'),
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(tr('السماح بالاعتماد من هواتف الإدارة')),
    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_enabled ?? false
          ? tr('عند الإيقاف يرفض هذا الجهاز كل أمر قادم من الهاتف فوراً.')
          : tr('مطفأ افتراضياً: يرفض هذا الجهاز كل أمر قادم من الهاتف حتى تفعّل هذا الخيار بنفسك.')),
      if (_enabled == false && widget.hasVerifiedPhone)
        Text(
          tr('الاعتماد من الهاتف متوقف على المكتب: فعّل المفتاح كي ينفّذ المكتب أوامر الهاتف'),
          style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.bold),
        ),
    ]),
    value: _enabled ?? false,
    onChanged: _enabled == null ? null : _set,
  );
}
