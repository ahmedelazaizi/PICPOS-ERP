// قسمُ «الفوترة الإلكترونية: التفعيل» في إعدادات PicPos — لمدير النظام وحدَه.
//
// يعرض حكمَ الفوترة (`EInvoiceGate.reason`) بنصٍّ عربيّ، ويختار الدولةَ ونوعَ
// المكلَّف، ويفتح حوارَ التفعيل/الإيقاف (سببٌ + مرجعُ موافقة إدارة العميل
// إلزاميّان) ثمّ يستدعي `EInvoiceMasterSwitch` ويعرض نتيجتَه بنصّها.
//
// ⚠️ **لا حراسةَ هنا بل في الخدمة**: الواجهةُ تُخفي القسمَ عن غير المدير
// (المنشئ في الإعدادات)، لكنّ `EInvoiceMasterSwitch` يعيد فحصَ الدور عند كلّ
// كتابة ويرفض بنصٍّ يُعرَض كما هو. ولا تكتب الواجهةُ مفتاحاً بنفسها.
//
// ⚠️ **جهازُ العميل**: التفعيلُ يتمّ من المضيف/الخادم؛ مسارُ الإعدادات في
// الخادم يحجب هذه المفاتيحَ عمداً، فالأزرارُ معطّلةٌ ويُشرح السبب.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/country_profile.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/auth_providers.dart' show authProvider;
import '../../../data/providers/e_invoicing_providers.dart'
    show
        activeEInvoicePlatformProvider,
        eInvoiceGateProvider,
        eInvoiceMasterSwitchProvider;
import '../../../services/e_invoicing/einvoice_master_switch.dart';
import '../../../services/network_service.dart';
import '../../e_invoicing_picpos/widgets/einvoice_gate_scope.dart'
    show eInvoiceGateReasonText;
import '../../picpos_shell/picpos_dialog.dart';

const String _kOther = 'OTHER';

typedef _Input = ({String reason, String approval});

class EInvoiceActivationBlock extends ConsumerStatefulWidget {
  const EInvoiceActivationBlock({super.key});

  @override
  ConsumerState<EInvoiceActivationBlock> createState() =>
      _EInvoiceActivationBlockState();
}

class _EInvoiceActivationBlockState
    extends ConsumerState<EInvoiceActivationBlock> {
  EInvoiceAdminSnapshot? _snap;
  String _country = _kOther;
  TaxpayerKind? _kind;
  bool _dirty = false;
  bool _busy = false;
  String? _result;
  bool _resultOk = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final s = await ref.read(eInvoiceMasterSwitchProvider).snapshot();
      if (!mounted) return;
      final code = s.gate.profile.code;
      setState(() {
        _snap = s;
        _country = (code == 'JO' || code == 'EG') ? code : _kOther;
        _kind = s.gate.taxpayerKind;
        _dirty = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _result = tr('تعذّرت قراءة حالة الفوترة: {p0}', {'p0': '$e'});
        _resultOk = false;
      });
    }
  }

  /// وضعُ العميل/المرآة: الإعداداتُ تُدار على المضيف.
  bool get _isClientDevice => NetworkService.instance.isBranchScopedDevice;

  Future<_Input?> _ask({required bool enable}) {
    return showDialog<_Input>(
      context: context,
      builder: (_) => _ReasonDialog(enable: enable),
    );
  }

  Future<void> _act({required bool enable}) async {
    final input = await _ask(enable: enable);
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    final sw = ref.read(eInvoiceMasterSwitchProvider);
    final actor = ref.read(authProvider).effectiveUser?.id;
    var ok = false;
    String msg;
    try {
      if (actor == null) {
        throw const EInvoiceSwitchDenied('not_system_admin',
            'تفعيل/إيقاف الفوترة الإلكترونية لمدير النظام وحده');
      }
      if (enable) {
        if (_dirty) {
          await sw.setProfile(
              actorUserId: actor, countryCode: _country, taxpayerKind: _kind);
        }
        final g = await sw.enable(
            actorUserId: actor,
            reason: input.reason,
            approvalRef: input.approval);
        msg = tr('تم تفعيل الفوترة الإلكترونية. {p0}',
            {'p0': eInvoiceGateReasonText(g.reason)});
      } else {
        final g = await sw.disable(
            actorUserId: actor,
            reason: input.reason,
            approvalRef: input.approval);
        msg = tr('تم إيقاف الفوترة الإلكترونية. {p0}',
            {'p0': eInvoiceGateReasonText(g.reason)});
      }
      ok = true;
    } on EInvoiceSwitchDenied catch (e) {
      msg = e.message;
    } catch (e) {
      msg = tr('تعذّر التنفيذ: {p0}', {'p0': '$e'});
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = msg;
      _resultOk = ok;
    });
    if (ok) _refreshGate();
    await _load();
  }

  Future<void> _saveProfile() async {
    final actor = ref.read(authProvider).effectiveUser?.id;
    setState(() => _busy = true);
    var ok = false;
    String msg;
    try {
      if (actor == null) {
        throw const EInvoiceSwitchDenied('not_system_admin',
            'تفعيل/إيقاف الفوترة الإلكترونية لمدير النظام وحده');
      }
      await ref.read(eInvoiceMasterSwitchProvider).setProfile(
          actorUserId: actor, countryCode: _country, taxpayerKind: _kind);
      msg = tr('تم حفظ الدولة ونوع المكلَّف.');
      ok = true;
    } on EInvoiceSwitchDenied catch (e) {
      msg = e.message;
    } catch (e) {
      msg = tr('تعذّر الحفظ: {p0}', {'p0': '$e'});
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = msg;
      _resultOk = ok;
    });
    if (ok) _refreshGate();
    await _load();
  }

  /// القائمةُ والتقارير تقرأ المزوّدَين: تُعاد قراءتُهما فور التغيير.
  void _refreshGate() {
    ref.invalidate(eInvoiceGateProvider);
    ref.invalidate(activeEInvoicePlatformProvider);
  }

  String _fmt(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snap;
    final scheme = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;
    if (snap == null) {
      return Column(
        key: const Key('einvoice_activation_block'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const LinearProgressIndicator(),
          if (_result != null) _resultText(scheme),
        ],
      );
    }
    final gate = snap.gate;
    final client = _isClientDevice;
    final canEdit = !client && !gate.masterOn && !_busy;
    final last = snap.lastChange;

    return Column(
      key: const Key('einvoice_activation_block'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // (أ) حالةُ الحكم الحاليّة.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              gate.effective
                  ? PhosphorIconsBold.checkCircle
                  : PhosphorIconsBold.prohibit,
              size: IconScale.medium,
              color: gate.effective ? scheme.primary : hint,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                eInvoiceGateReasonText(gate.reason),
                key: const Key('einvoice_gate_status'),
                style: const TextStyle(
                    fontWeight: FontWeight.w700, height: 1.5),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // (د) تاريخُ البدء وآخرُ تغيير.
        Text(
          gate.startAt == null
              ? tr('لم يُسجَّل تاريخ بدء الإرسال (يُسجَّل لحظة التفعيل).')
              : tr('بدء الإرسال: {p0}', {'p0': _fmt(gate.startAt!)}),
          key: const Key('einvoice_start_at_text'),
          style: TextStyle(fontSize: FontScale.caption, color: hint),
        ),
        if (snap.approvalRef != null)
          Text(tr('مرجع موافقة إدارة العميل: {p0}', {'p0': snap.approvalRef}),
              style: TextStyle(fontSize: FontScale.caption, color: hint)),
        Text(
          last == null
              ? tr('لا تفعيل ولا إيقاف مسجَّلَين بعد.')
              : tr('آخر تغيير: {p0} — {p1} — {p2}', {
                  'p0': last.action == 'einvoice_master_on'
                      ? tr('تفعيل')
                      : tr('إيقاف'),
                  'p1': last.userName,
                  'p2': _fmt(last.at),
                }),
          key: const Key('einvoice_last_change'),
          style: TextStyle(fontSize: FontScale.caption, color: hint),
        ),
        const Divider(height: 24),
        // (ب) الدولةُ ونوعُ المكلَّف.
        Text(tr('دولة الشركة'),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          key: const Key('einvoice_country_select'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'JO', label: Text(tr('الأردن'))),
            ButtonSegment(value: 'EG', label: Text(tr('مصر'))),
            ButtonSegment(value: _kOther, label: Text(tr('غير ذلك'))),
          ],
          selected: {_country},
          onSelectionChanged: canEdit
              ? (s) => setState(() {
                    _country = s.first;
                    _dirty = true;
                  })
              : null,
        ),
        const SizedBox(height: 12),
        Text(tr('نوع المكلَّف (يلزم للأردن)'),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        SegmentedButton<TaxpayerKind>(
          key: const Key('einvoice_kind_select'),
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [
            ButtonSegment(
                value: TaxpayerKind.income, label: Text(tr('دخل'))),
            ButtonSegment(
                value: TaxpayerKind.generalSales,
                label: Text(tr('مبيعات عامة'))),
            ButtonSegment(
                value: TaxpayerKind.specialSales,
                label: Text(tr('مبيعات خاصة'))),
          ],
          selected: {?_kind},
          onSelectionChanged: canEdit
              ? (s) => setState(() {
                    _kind = s.isEmpty ? null : s.first;
                    _dirty = true;
                  })
              : null,
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const Key('einvoice_save_profile_btn'),
            onPressed: canEdit && _dirty ? _saveProfile : null,
            icon: const Icon(PhosphorIconsBold.floppyDisk, size: IconScale.small),
            label: Text(tr('حفظ الدولة ونوع المكلَّف')),
          ),
        ),
        const Divider(height: 24),
        // (ج) التفعيلُ والإيقاف.
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('einvoice_enable_btn'),
              onPressed: !client && !gate.masterOn && !_busy
                  ? () => _act(enable: true)
                  : null,
              icon: const Icon(PhosphorIconsBold.power, size: IconScale.small),
              label: Text(tr('تفعيل الفوترة الإلكترونية')),
            ),
            FilledButton.icon(
              key: const Key('einvoice_disable_btn'),
              style: FilledButton.styleFrom(backgroundColor: scheme.error),
              onPressed: !client && gate.masterOn && !_busy
                  ? () => _act(enable: false)
                  : null,
              icon: const Icon(PhosphorIconsBold.prohibit, size: IconScale.small),
              label: Text(tr('إيقاف الفوترة الإلكترونية')),
            ),
          ],
        ),
        if (client)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              tr('هذا الجهاز في وضع العميل: التفعيل والإيقاف يتمّان من المضيف/الخادم، ومسار الإعدادات في الخادم يحجب هذه المفاتيح عمداً.'),
              key: const Key('einvoice_client_note'),
              style: TextStyle(fontSize: FontScale.caption, color: scheme.error),
            ),
          )
        else if (gate.masterOn)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              tr('الدولة ونوع المكلَّف مقفلان والفوترة مفعّلة: أوقفها أولاً لتغييرهما.'),
              style: TextStyle(fontSize: FontScale.caption, color: hint),
            ),
          ),
        if (_result != null) _resultText(scheme),
      ],
    );
  }

  Widget _resultText(ColorScheme scheme) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          _result!,
          key: const Key('einvoice_result'),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            height: 1.5,
            color: _resultOk ? scheme.primary : scheme.error,
          ),
        ),
      );
}

/// حوارُ السبب ومرجعِ الموافقة — كلاهما إلزاميّ ويُرفَض فارغاً داخلَ الحوار
/// (لا يُغلَق ولا تُستدعى الخدمة).
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.enable});
  final bool enable;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();
  final _approval = TextEditingController();
  String? _reasonError;
  String? _approvalError;

  @override
  void dispose() {
    _reason.dispose();
    _approval.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = _reason.text.trim();
    final approval = _approval.text.trim();
    setState(() {
      _reasonError =
          reason.isEmpty ? tr('سبب التغيير إلزامي ويُسجَّل في التدقيق') : null;
      _approvalError = approval.isEmpty
          ? tr('يلزم توثيق موافقة إدارة العميل (مرجع الموافقة)')
          : null;
    });
    if (reason.isEmpty || approval.isEmpty) return;
    Navigator.pop<_Input>(context, (reason: reason, approval: approval));
  }

  @override
  Widget build(BuildContext context) {
    final enable = widget.enable;
    return PicPosDialog(
      icon: enable ? PhosphorIconsBold.power : PhosphorIconsBold.prohibit,
      title: enable
          ? tr('تفعيل الفوترة الإلكترونية')
          : tr('إيقاف الفوترة الإلكترونية'),
      subtitle: tr('يُسجَّل السبب والموافقة في سجل التدقيق'),
      width: 520,
      onCancel: () => Navigator.pop(context),
      body: [
        PicPosDialogField(
          label: tr('السبب'),
          required: true,
          boxed: false,
          child: TextField(
            key: const Key('einvoice_reason_field'),
            controller: _reason,
            autofocus: true,
            decoration: InputDecoration(
                border: const OutlineInputBorder(), errorText: _reasonError),
          ),
        ),
        PicPosDialogField(
          label: tr('مرجع موافقة إدارة العميل'),
          required: true,
          boxed: false,
          child: TextField(
            key: const Key('einvoice_approval_field'),
            controller: _approval,
            decoration: InputDecoration(
                border: const OutlineInputBorder(),
                errorText: _approvalError),
          ),
        ),
      ],
      primaryAction: PicPosDialogAction(
        label: tr('تأكيد'),
        icon: PhosphorIconsBold.check,
        onPressed: _submit,
      ),
    );
  }
}
