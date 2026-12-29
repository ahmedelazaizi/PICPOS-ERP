import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../domain/models/whatsapp_message.dart';
import '../../../domain/reporting/report_share.dart';
import '../../../domain/reporting/reporting.dart';
import '../../../services/reporting/delivery/report_share_text.dart';
import '../../../services/reporting/export/report_file_builder.dart';
import '../../../services/reporting/export/report_sheet_builder.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_dialog.dart';
import '../export/report_file_output.dart';
import '../shell/reports_center_controller.dart';

/// إرسال التقرير المعروض بالبريد من الرئيسي، أو بواتساب يدوياً: ملخصه نص جاهز
/// والملف يُحفظ ليرفقه المستخدم.
Future<void> showReportShareDialog(
  BuildContext context, {
  required ReportsCenterController controller,
  required ReportShareStore shares,
  required ReportExportSource source,
  String countryCode = '',
  ReportFileOutput output = const DesktopReportFileOutput(),
  Future<bool> Function(Uri url)? openUrl,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ReportShareDialog(
        controller: controller,
        shares: shares,
        source: source,
        countryCode: countryCode,
        output: output,
        openUrl: openUrl ??
            (url) => launchUrl(url, mode: LaunchMode.externalApplication),
      ),
    );

enum _Channel { email, whatsapp }

class _ReportShareDialog extends StatefulWidget {
  const _ReportShareDialog({
    required this.controller,
    required this.shares,
    required this.source,
    required this.countryCode,
    required this.output,
    required this.openUrl,
  });

  final ReportsCenterController controller;
  final ReportShareStore shares;
  final ReportExportSource source;
  final String countryCode;
  final ReportFileOutput output;
  final Future<bool> Function(Uri url) openUrl;

  @override
  State<_ReportShareDialog> createState() => _ReportShareDialogState();
}

class _ReportShareDialogState extends State<_ReportShareDialog> {
  final _recipients = TextEditingController();
  final _note = TextEditingController();
  final _phone = TextEditingController();
  _Channel _channel = _Channel.email;
  ReportFileFormat _format = ReportFileFormat.pdf;

  /// `null` = لم يُعرف بعد.
  bool? _emailReady;
  String? _emailBlocked;
  bool _busy = false;
  String? _failure;
  String? _done;
  ReportShareOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    unawaited(_checkEmail());
  }

  @override
  void dispose() {
    _recipients.dispose();
    _note.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _checkEmail() async {
    try {
      final ready = await widget.shares.emailReady();
      if (!mounted) return;
      setState(() {
        _emailReady = ready;
        if (!ready) {
          _emailBlocked =
              const ReportShareRejected(ReportShareIssue.mailNotConfigured)
                  .message;
        }
      });
    } catch (error, stack) {
      AppLogger.instance.error('تعذرت معرفة حال البريد', error, stack);
      if (mounted) {
        setState(() {
          _emailReady = false;
          _emailBlocked = _text(error);
        });
      }
    }
  }

  static String _text(Object error) => switch (error) {
        ReportShareRejected() => error.message,
        ReportRejected() => ReportsCenterController.failureText(error),
        _ => tr('تعذرت المشاركة. تحقق من الاتصال ثم أعد المحاولة.'),
      };

  ReportRequest get _request {
    final session = widget.controller.current!;
    return session.request(session.applied!);
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _failure = null;
      _done = null;
    });
    try {
      await action();
    } catch (error, stack) {
      if (error is! ReportShareRejected && error is! ReportRejected) {
        AppLogger.instance.error('فشلت مشاركة التقرير', error, stack);
      }
      _failure = _text(error);
    }
    if (mounted) setState(() => _busy = false);
  }

  /// [only] المتعذرون وحدهم عند الإعادة: لا يتكرر على من وصله.
  Future<void> _send({List<String>? only}) => _guard(() async {
        final recipients = only ??
            [
              for (final r in _recipients.text.split(RegExp(r'[,;،\s]+')))
                if (r.isNotEmpty) r,
            ];
        if (recipients.isEmpty) {
          _failure = tr('اكتب عنوان مستلم واحد على الأقل');
          return;
        }
        final outcome = await widget.shares.email(ReportShare(
          request: _request,
          recipients: recipients,
          format: _format,
          note: _note.text,
        ));
        final before = only == null ? null : _outcome;
        final merged = {
          for (final d in before?.deliveries ?? const <ReportDelivery>[])
            d.address: d,
          for (final d in outcome.deliveries) d.address: d,
        };
        _outcome =
            ReportShareOutcome([...merged.values], issue: outcome.issue);
        if (outcome.issue case final issue?) {
          _failure = ReportShareRejected(issue).message;
        }
      });

  Future<void> _whatsapp() => _guard(() async {
        final phone = normalizeWhatsAppPhone(_phone.text,
            defaultCountryCode: widget.countryCode);
        if (phone == null) {
          _failure = tr('لا يمكن تسويةُ الرقم — راجِعه');
          return;
        }
        final session = widget.controller.current!;
        final definition = session.definition;
        final request = _request;
        final path = await widget.output.choosePath(
            reportFileName(definition, request, _format, title: session.title),
            _format);
        // إغلاق نافذة الحفظ ليس خطأً، ولا يُسجَّل به شيء.
        if (path == null) return;
        await widget.shares.recordWhatsapp(request, phone);
        final data =
            await widget.source.load(request, use: ReportUse.export);
        final sheet = buildReportSheet(
          data: data,
          request: request,
          order: [...session.layout.visible],
          registry: widget.controller.registry,
          title: session.title,
        );
        await widget.output.save(path, await buildReportFile(sheet, _format));
        final opened = await widget.openUrl(Uri.parse(buildWhatsAppUrl(
          phone: phone,
          message: reportShareSummary(
            registry: widget.controller.registry,
            definition: definition,
            request: request,
            data: data,
            note: _note.text,
          ),
        )));
        if (!opened) {
          _failure = tr('تعذّر فتح واتساب على هذا الجهاز');
          return;
        }
        await widget.output.reveal(path);
        _done = tr('حُفظ الملف وفُتح واتساب. أرفق الملف واضغط «إرسال».');
      });

  @override
  Widget build(BuildContext context) {
    final email = _channel == _Channel.email;
    final ran = widget.controller.current?.applied != null;
    final can = ran && !_busy && (!email || _emailReady == true);
    final retry = [
      for (final d in _outcome?.deliveries ?? const <ReportDelivery>[])
        if (d.status == ReportDeliveryStatus.deferred) d.address,
    ];
    return PicPosDialog(
      icon: PhosphorIconsBold.shareNetwork,
      title: tr('مشاركة التقرير'),
      subtitle: widget.controller.current!.title,
      width: 560,
      onCancel: _busy ? null : () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: email ? tr('إرسال') : tr('حفظ الملف وفتح واتساب'),
        icon: email
            ? PhosphorIconsBold.paperPlaneTilt
            : PhosphorIconsBold.whatsappLogo,
        busy: _busy,
        onPressed: !can ? null : (email ? _send : _whatsapp),
      ),
      body: [
        Wrap(
          spacing: 8,
          children: [
            for (final (channel, label) in [
              (_Channel.email, tr('البريد')),
              (_Channel.whatsapp, tr('واتساب')),
            ])
              ChoiceChip(
                key: ValueKey('report_share_${channel.name}'),
                label: Text(label),
                selected: _channel == channel,
                onSelected: _busy
                    ? null
                    : (_) => setState(() {
                          _channel = channel;
                          _failure = null;
                          _done = null;
                        }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (!ran) _banner(tr('اعرض التقرير أولاً')),
        if (email && _emailBlocked != null) _banner(_emailBlocked!),
        if (_failure != null) _banner(_failure!),
        if (_done != null) Text(_done!, key: const Key('report_share_done')),
        if (email)
          PicPosDialogField(
            label: tr('المستلمون (يفصل بينهم فاصلة)'),
            required: true,
            boxed: false,
            child: TextField(
              key: const Key('report_share_recipients'),
              controller: _recipients,
              textDirection: TextDirection.ltr,
              enabled: _emailReady == true,
            ),
          )
        else
          PicPosDialogField(
            label: tr('رقم المستلم'),
            required: true,
            boxed: false,
            child: TextField(
              key: const Key('report_share_phone'),
              controller: _phone,
              textDirection: TextDirection.ltr,
            ),
          ),
        const SizedBox(height: 12),
        PicPosDialogField(
          label: tr('الصيغة'),
          boxed: false,
          child: Wrap(
            spacing: 8,
            children: [
              for (final (format, label) in const [
                (ReportFileFormat.pdf, 'PDF'),
                (ReportFileFormat.xlsx, 'Excel'),
                (ReportFileFormat.csv, 'CSV'),
              ])
                ChoiceChip(
                  key: ValueKey('report_share_format_${format.name}'),
                  label: Text(label),
                  selected: _format == format,
                  onSelected: (_) => setState(() => _format = format),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        PicPosDialogField(
          label: tr('ملاحظة (اختياري)'),
          boxed: false,
          child: TextField(
            key: const Key('report_share_note'),
            controller: _note,
            maxLength: ReportShare.maxNoteLength,
            maxLines: 2,
            decoration: const InputDecoration(counterText: ''),
          ),
        ),
        if (email)
          for (final d in _outcome?.deliveries ?? const <ReportDelivery>[])
            Padding(
              key: ValueKey('report_share_result_${d.address}'),
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Icon(
                  d.status == ReportDeliveryStatus.sent
                      ? PhosphorIconsBold.checkCircle
                      : PhosphorIconsBold.warningCircle,
                  size: IconScale.action,
                  color: context.picposInk(d.status == ReportDeliveryStatus.sent
                      ? PicPosTone.ok
                      : PicPosTone.bad),
                ),
                const SizedBox(width: 6),
                Expanded(child: Text('${d.address} — ${d.status.label}')),
              ]),
            ),
        if (email && retry.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('report_share_retry'),
              onPressed: _busy ? null : () => _send(only: retry),
              icon: const Icon(PhosphorIconsBold.arrowClockwise),
              label: Text(tr('إعادة المحاولة للمتعذرين')),
            ),
          ),
      ],
    );
  }

  Widget _banner(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PicPosDialogBanner(
          icon: PhosphorIconsBold.warningCircle,
          text: text,
          color: context.picposInk(PicPosTone.bad),
        ),
      );
}
