import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../data/providers/auth_providers.dart';
import '../../../data/providers/providers.dart' show databaseProvider, Branche;
import '../../../services/permission_enforcer.dart';
import '../../../services/api/lan_pairing_service.dart';
import '../../../services/network_service.dart';
import 'connection_code_panel.dart';
import 'lan_pairing_kind_dialog.dart';
import 'legacy_token_section.dart';
import 'lan_transport_section.dart';
import 'pairing_countdown.dart';
import 'pairing_terminal_picker.dart';
import 'pairing_qr_image.dart';

/// Server-side pairing code dialog: the one-time code, its QR (the v2 payload
/// of the kind the administrator chose, scanned by the phone app) and the
/// payload text for copy/paste.
class LanPairingDialog extends StatefulWidget {
  const LanPairingDialog({super.key, required this.offer, this.service, this.actorUserId, this.reissue});

  final PairingOffer offer;
  final LanPairingService? service;

  /// The signed-in user; the service re-checks devices_pair_manage for them.
  final int? actorUserId;
  final Future<PairingOffer?> Function()? reissue;

  /// [presetKind] fixes the device kind chosen by the card that opened the
  /// dialog (`pos` for the cashier card); the rest of the flow (branch,
  /// terminal, code, QR) is identical for every entry point.
  static Future<void> showServer(BuildContext context,
      {String? presetKind, String? branchPrompt}) async {
    final container = ProviderScope.containerOf(context);
    final actor = container.read(authProvider).user?.id;
    // The code carries the device kind and (for branch devices) the branch.
    final db = container.read(databaseProvider);
    final branches = await (db.select(db.branches)
          ..where((b) => b.isActive.equals(true) & b.deletedAt.isNull()))
        .get();
    if (!context.mounted) return;
    final choice = await showLanPairingKindDialog(context, branches,
        presetKind: presetKind, branchPrompt: branchPrompt);
    if (choice == null || !context.mounted) return;
    final pick = choice.kind == 'pos' && choice.branchId != null
        ? await PairingTerminalPicker.show(context, branchId: choice.branchId!)
        : const PairingTerminalPick(null);
    if (pick == null || !context.mounted) return;
    Future<PairingOffer?> issue() => NetworkService.instance.issueLanPairingCode(
      actorUserId: actor,
      deviceKind: choice.kind,
      branchId: choice.branchId,
      terminalId: pick.terminalId,
    );
    PairingOffer? issued;
    try {
      issued = await issue();
    } on PermissionDeniedException catch (e) {
      if (context.mounted) AppToast.show(context, e.message, type: ToastType.error);
      return;
    }
    final offer = issued;
    if (offer == null) {
      if (context.mounted) {
        AppToast.show(context, tr('شغّل السيرفر أولاً'), type: ToastType.error);
      }
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => LanPairingDialog(
        offer: offer,
        service: NetworkService.instance.lanPairingService,
        actorUserId: actor,
        reissue: issue,
      ),
    );
  }

  @override
  State<LanPairingDialog> createState() => _LanPairingDialogState();
}

class _LanPairingDialogState extends State<LanPairingDialog> {
  late PairingOffer offer = widget.offer;
  LanPairingService? get service => widget.service;
  int? get actorUserId => widget.actorUserId;
  String? linkedName;
  bool issuing = false;
  int generation = 0;

  Future<void> _reissue() async {
    if (issuing || widget.reissue == null) return;
    setState(() => issuing = true);
    try {
      final next = await widget.reissue!();
      if (!mounted) return;
      if (next == null) {
        AppToast.show(context, tr('شغّل السيرفر أولاً'), type: ToastType.error);
      } else {
        setState(() { offer = next; generation++; });
      }
    } on PermissionDeniedException catch (e) {
      if (mounted) AppToast.show(context, e.message, type: ToastType.error);
    } catch (error, stack) {
      if (mounted) AppErrorHandler.handle(context, error, stack);
    } finally {
      if (mounted) setState(() => issuing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (linkedName != null) {
      return AlertDialog(
        title: Text(tr('تم الربط')),
        content: Text(linkedName!),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('إغلاق')))],
      );
    }
    return AlertDialog(
      scrollable: true, // the QR made the dialog taller than a small screen
      title:  Text(tr('إقران جهاز')),
      content: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
             Text(tr('أدخل هذا الرمز في إعدادات الشبكة على الجهاز الجديد.')),
            const SizedBox(height: 8),
            Text(tr('امسح الرمز من تطبيق PicPos إدارة أو تطبيق المستودع أو الكاشير، أو أدخل الرمز يدوياً.')),
            const SizedBox(height: 8),
            Center(
              child: PairingQrImage(
                key: const Key('lan_pairing_qr'),
                data: offer.qrPayload,
                size: 200,
              ),
            ),
            const SizedBox(height: 16),
            SelectableText(
              offer.code,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: FontScale.emphasisLarge, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            PairingCountdown(expiresAt: offer.expiresAt),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: offer.qrPayload));
                if (context.mounted) {
                  AppToast.show(context, tr('تم نسخ بيانات الإقران'));
                }
              },
              icon: const Icon(Icons.copy),
              label:  Text(tr('نسخ بيانات QR')),
            ),
            ConnectionCodePanel(
              key: ValueKey(generation), offer: offer, service: service,
              onLinked: (name) => setState(() => linkedName = name),
              onReissue: widget.reissue == null || issuing ? null : _reissue,
            ),
            const LanTransportSection(),
            if (service != null) ...[
              const SizedBox(height: 12),
              TextField(
                keyboardType: TextInputType.number,
                decoration:  InputDecoration(
                  labelText: tr('مدة المفتاح القديم بالأيام (1–3650)'),
                  isDense: true,
                ),
                onSubmitted: (value) async {
                  final days = int.tryParse(value);
                  if (days != null) {
                    await service!.setLegacyTransitionDays(days);
                    if (context.mounted) {
                      AppToast.show(context, tr('تم حفظ مدة الانتقال'));
                    }
                  }
                },
              ),
              const SizedBox(height: 8),
              LegacyTokenSection(service: service!, actorUserId: actorUserId),
              const SizedBox(height: 8),
              // SEC-006: the shared key may only be closed once NO device uses it.
              FutureBuilder<LegacyUsage>(
                future: service!.legacyUsage(),
                builder: (context, snapshot) => Text(
                  tr('أجهزة تعمل بالمفتاح القديم: {p0}',
                      {'p0': snapshot.data?.deviceCount ?? 0}),
                ),
              ),
              OutlinedButton(
                onPressed: () async {
                  final usage = await service!.legacyUsage();
                  if (usage.inUse) {
                    if (context.mounted) {
                      AppToast.show(
                        context,
                        tr('لا يمكن إيقاف المفتاح القديم: {p0} جهاز ما زال يستعمله',
                            {'p0': usage.deviceCount}),
                        type: ToastType.error,
                      );
                    }
                    return;
                  }
                  await service!.endLegacyTransition();
                  if (context.mounted) {
                    AppToast.show(context, tr('تم إيقاف المفتاح القديم'));
                  }
                },
                child:  Text(tr('إنهاء فترة المفتاح القديم الآن')),
              ),
              const SizedBox(height: 18),
               Text(tr('الأجهزة المقترنة / غير المقترنة'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              FutureBuilder<List<LanPairingDevice>>(
                future: service!.listDevices(),
                builder: (context, snapshot) {
                  final devices = snapshot.data ?? const <LanPairingDevice>[];
                  if (devices.isEmpty) return  Text(tr('لا توجد أجهزة غير مقترنة'));
                  return Column(
                    children: devices
                        .map((device) => ListTile(
                              dense: true,
                              title: Text(device.name),
                              subtitle: Text(
                                '${device.deviceId}  ${device.ip ?? ''}  '
                                '${device.isPaired ? 'مقترن' : 'غير مقترن'}',
                              ),
                              trailing: device.isPaired && !device.revoked
                                  ? IconButton(
                                      icon: const Icon(Icons.block),
                                      tooltip: tr('إلغاء الإقران'),
                                      onPressed: () async {
                                        await service!.revoke(device.deviceId, actorUserId: actorUserId);
                                        if (context.mounted) {
                                          Navigator.pop(context);
                                          await LanPairingDialog.showServer(context);
                                        }
                                      },
                                    )
                                  : null,
                            ))
                        .toList(),
                  );
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child:  Text(tr('إغلاق'))),
      ],
    );
  }
}
