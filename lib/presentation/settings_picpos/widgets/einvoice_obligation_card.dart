// بطاقةُ «ملزم بالفوترة الإلكترونية؟» في إعدادات PicPos (قرب «معلومات الشركة»).
//
// LITE-2b البند ٤. **توثيقٌ فقط**: لا تفعّل إرسالاً ولا تُثبت امتثالاً. تظهر في
// «لايت» والنسخة الكاملة. الحفظُ عبر `einvoiceObligationSaverProvider` الذي يمرّ
// بحارس SEC-1 (`settings_company` غيرَ مشروط + تدقيق قبل/بعد) ويرفض الجهازَ
// العميل. لا تستورد الواجهةُ `data/database`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/einvoice_obligation_gate.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/einvoice_obligation_provider.dart';
import '../../../data/providers/inventory_providers.dart'
    show isClientModeProvider;
import '../../../services/einvoice_obligation_service.dart'
    show EInvoiceObligationSaveOutcome;

class EInvoiceObligationCard extends ConsumerStatefulWidget {
  const EInvoiceObligationCard({super.key});

  @override
  ConsumerState<EInvoiceObligationCard> createState() =>
      _EInvoiceObligationCardState();
}

class _EInvoiceObligationCardState
    extends ConsumerState<EInvoiceObligationCard> {
  final _date = TextEditingController();
  final _regNo = TextEditingController();
  EInvoiceObligationStatus? _status;
  String? _message;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _date.dispose();
    _regNo.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final v = await ref.read(einvoiceObligationProvider.future);
    if (!mounted) return;
    setState(() {
      _status = v.status;
      _date.text = v.letterDate ?? '';
      _regNo.text = v.registrationNo ?? '';
    });
  }

  String _label(EInvoiceObligationStatus s) => switch (s) {
        EInvoiceObligationStatus.notObliged => tr('غير ملزم (الافتراضي)'),
        EInvoiceObligationStatus.letterReceived =>
          tr('وصل خطاب تسجيل من الجهة الضريبية'),
        EInvoiceObligationStatus.registered =>
          tr('مسجَّل في الفوترة الإلكترونية'),
      };

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date.text) ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    final m = picked.month.toString().padLeft(2, '0');
    final d = picked.day.toString().padLeft(2, '0');
    setState(() => _date.text = '${picked.year}-$m-$d');
  }

  Future<void> _save() async {
    final status = _status ?? EInvoiceObligationStatus.notObliged;
    final outcome = await ref.read(einvoiceObligationSaverProvider)(
      EInvoiceObligation.fromRaw(
        status: status.storageValue,
        letterDate: _date.text,
        registrationNo: _regNo.text,
      ),
    );
    if (!mounted) return;
    setState(() {
      _error = outcome != EInvoiceObligationSaveOutcome.saved;
      _message = switch (outcome) {
        EInvoiceObligationSaveOutcome.saved => tr('تم الحفظ'),
        EInvoiceObligationSaveOutcome.clientDevice =>
          tr('يُضبط هذا الحقل من الجهاز الرئيسي فقط'),
        EInvoiceObligationSaveOutcome.permissionDenied =>
          tr('لا تملك صلاحية تعديل بيانات الشركة'),
        EInvoiceObligationSaveOutcome.invalidDate =>
          tr('تاريخ الخطاب غير صالح — الصيغة yyyy-MM-dd'),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final isClient = ref.watch(isClientModeProvider);
    final hint = Theme.of(context).hintColor;
    return Column(
      key: const Key('einvoice_obligation_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (status == null)
          const LinearProgressIndicator()
        else ...[
          Text(tr('حالة الالتزام'),
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          DropdownButton<EInvoiceObligationStatus>(
            key: const Key('einvoice_obligation_status'),
            isExpanded: true,
            value: status,
            items: [
              for (final s in EInvoiceObligationStatus.values)
                DropdownMenuItem(value: s, child: Text(_label(s))),
            ],
            onChanged: isClient
                ? null
                : (s) => setState(() {
                      _status = s;
                      _message = null;
                    }),
          ),
          if (status != EInvoiceObligationStatus.notObliged) ...[
            const SizedBox(height: 8),
            TextField(
              key: const Key('einvoice_obligation_letter_date'),
              controller: _date,
              enabled: !isClient,
              decoration: InputDecoration(
                labelText: tr('تاريخ الخطاب'),
                hintText: 'yyyy-MM-dd',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.calendar_today, size: IconScale.action),
                  onPressed: isClient ? null : _pickDate,
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('einvoice_obligation_registration_no'),
              controller: _regNo,
              enabled: !isClient,
              decoration: InputDecoration(labelText: tr('رقم التسجيل')),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            tr('هذه الحالة تُسجَّل للتوثيق فقط، ولا تفعّل الإرسال ولا تُثبت الامتثال الضريبي. تفعيل الربط الإلكتروني خطوة منفصلة (وحدة الفوترة) وتُنفَّذ بقرار مدير النظام المخوَّل.'),
            key: const Key('einvoice_obligation_disclaimer'),
            style: TextStyle(fontSize: FontScale.caption, color: hint),
          ),
          if (isClient)
            Text(
              tr('يُضبط هذا الحقل من الجهاز الرئيسي فقط'),
              key: const Key('einvoice_obligation_client_reason'),
              style: TextStyle(fontSize: FontScale.caption, color: hint),
            )
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                key: const Key('einvoice_obligation_save'),
                onPressed: _save,
                child: Text(tr('حفظ')),
              ),
            ),
          if (_message != null)
            Text(
              _message!,
              key: const Key('einvoice_obligation_message'),
              style: TextStyle(
                fontSize: FontScale.caption,
                color: _error ? Theme.of(context).colorScheme.error : hint,
              ),
            ),
        ],
      ],
    );
  }
}
