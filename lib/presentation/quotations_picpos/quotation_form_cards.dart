// بطاقاتُ عرض السعر (العنوان والمستندات الناتجة · الترويسة · الشروط · الملاحظات)
// — جزءٌ من `quotation_form_picpos.dart` (استُخرجت لإبقاء الملف دون حدّ الحجم).
part of 'quotation_form_picpos.dart';

extension _QuotationCards on _QuotationFormPicposState {
  Widget _title(PicPosInvoiceDensity d) {
    final expired = _d.isExpiredAt(_now) && !_d.isCancelled;
    return PicPosDocTitleRow(
      title: _d.quotationNumber == null ? tr('عرض سعر جديد') : tr('عرض سعر'),
      status: _statusText(),
      statusKey: const Key('q_status_chip'),
      density: d,
      badges: [
        if (expired)
          Text(tr('منتهي الصلاحية'),
              key: const Key('q_expired'),
              style: TextStyle(
                  fontSize: d.fieldLabel,
                  fontWeight: FontWeight.w700,
                  color: AppColors.error)),
      ],
    );
  }

  /// المستنداتُ الناتجة (رقمٌ قابلٌ للنقر) ولافتةُ الإلغاء.
  List<Widget> _linked(PicPosInvoiceDensity d) {
    Widget row(String label, String key, String text, VoidCallback? open) =>
        Padding(
          padding: EdgeInsets.only(top: d.gap),
          child: Row(children: [
            Text('$label: ', style: TextStyle(fontSize: d.fieldText)),
            KeyedSubtree(
              key: Key(key),
              child: PicPosDocLink(text: text, density: d, onOpen: open),
            ),
          ]),
        );
    return [
      if (_d.convertedToSalesOrderId != null)
        row(
          tr('طلب البيع الناتج'),
          'q_linked_order',
          _d.convertedToSalesOrderNumber ?? '#${_d.convertedToSalesOrderId}',
          widget.onOpenSalesOrder == null
              ? null
              : () => widget.onOpenSalesOrder!(_d.convertedToSalesOrderId!),
        ),
      if (_d.convertedToInvoiceId != null)
        row(
          tr('الفاتورة الناتجة'),
          'q_linked_invoice',
          _d.convertedToInvoiceNumber ?? '#${_d.convertedToInvoiceId}',
          widget.onOpenInvoice == null
              ? null
              : () => widget.onOpenInvoice!(_d.convertedToInvoiceId!),
        ),
      if (_d.isCancelled)
        Padding(
          padding: EdgeInsets.only(top: d.gap),
          child: PicPosDocCancelBanner(
              key: const Key('q_cancel_banner'),
              reason: _d.cancelReason,
              density: d),
        ),
    ];
  }

  Widget? _note(List<SalesDocumentIssue> shown, PicPosDocFieldId field,
      String key, PicPosInvoiceDensity d) {
    final t = picposDocNoteFor(shown, field);
    return t == null
        ? null
        : PicPosDocFieldNote(key: Key(key), text: t, density: d);
  }

  Widget _headerCard(PicPosInvoiceDensity d, List<SalesDocumentIssue> shown) {
    final l = widget.lookups;
    final editable = _editable;
    final scale = picposDocTextScale(context);
    final locked = _d.lines.isNotEmpty;
    final custNote =
        _note(shown, PicPosDocFieldId.customer, 'picpos_doc_note_customer', d);
    final whNote =
        _note(shown, PicPosDocFieldId.warehouse, 'picpos_doc_note_warehouse', d);
    return PicPosDocCard(
      key: const Key('q_header_card'),
      density: d,
      title: tr('بيانات العرض'),
      child: PicPosDocGrid(maxCols: 3, minColWidth: 200, children: [
        PicPosDocSpan(
          cols: 2,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: d.headerCellHeightAt(scale),
                child: PicPosPartySearchField(
                  parties: l.customers,
                  selected: l.customerOf(_d.customerId),
                  label: '${tr('العميل')} *',
                  hint: tr('ابحث بالاسم أو الهاتف'),
                  pendingCredit: _d.totals.grandTotal,
                  muted: context.picposMuted,
                  fieldColor: context.picposField,
                  textColor: null,
                  onSelected: (id) =>
                      editable ? _edit(_d.copyWith(customerId: id)) : null,
                ),
              ),
              ?custNote,
            ],
          ),
        ),
        PicPosDocField(
          density: d,
          readOnly: true,
          label: tr('رقم عرض السعر'),
          child: PicPosDocValue(
              _d.quotationNumber ?? tr('يُولَّد عند الحفظ'),
              density: d),
        ),
        PicPosDocField(
          density: d,
          label: tr('تاريخ العرض'),
          child: PicPosDocDatePick(
            density: d,
            value: _d.quotationDate,
            onPicked:
                editable ? (v) => _edit(_d.copyWith(quotationDate: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('صالح حتى'),
          note: _note(shown, PicPosDocFieldId.validity, 'picpos_doc_note_validity', d),
          child: PicPosDocDatePick(
            key: const Key('q_validity'),
            density: d,
            value: _d.validityDate,
            // لا يسبق تاريخَ العرض؛ وأيُّ انتهاءٍ يسبقه ينبَّه فوراً تحت الحقل.
            firstDate: _d.quotationDate,
            onPicked:
                editable ? (v) => _edit(_d.copyWith(validityDate: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('العملة'),
          child: PicPosDocDropdown<int>(
            key: const Key('q_currency'),
            density: d,
            value: _d.currencyId,
            items: [
              for (final c in l.currencies)
                DropdownMenuItem(
                    value: c.id, child: Text('${c.name} (${c.code})')),
            ],
            onChanged:
                editable ? (v) => _edit(_d.copyWith(currencyId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          isRequired: true,
          label: tr('المخزن'),
          note: (whNote == null && !(editable && locked))
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ?whNote,
                    if (editable && locked)
                      TextButton.icon(
                        key: const Key('q_change_warehouse'),
                        onPressed: _changeWarehouse,
                        icon: const Icon(Icons.lock_outline, size: IconScale.compact),
                        label: Text(tr('تغيير المخزن'),
                            style: TextStyle(fontSize: d.fieldLabel)),
                      ),
                  ],
                ),
          child: PicPosDocDropdown<int>(
            key: const Key('q_warehouse'),
            density: d,
            value: _d.warehouseId,
            items: [
              for (final w in l.warehouses)
                DropdownMenuItem(value: w.id, child: Text(w.name)),
            ],
            // قفلُ المخزن بعد أول سطر (الأسعارُ والكمياتُ تتبعه).
            onChanged: editable && !locked
                ? (v) => _edit(_d.copyWith(warehouseId: v))
                : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('مندوب المبيعات'),
          child: PicPosDocDropdown<int>(
            key: const Key('q_rep'),
            density: d,
            value: _d.repEmployeeId,
            items: [
              for (final r in l.reps)
                DropdownMenuItem(value: r.id, child: Text(r.name)),
            ],
            onChanged:
                editable ? (v) => _edit(_d.copyWith(repEmployeeId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('مرجع العميل (اختياري)'),
          note: _note(shown, PicPosDocFieldId.other, 'picpos_doc_note_other', d),
          child: PicPosDocTextInput(
            key: const Key('q_customer_ref'),
            density: d,
            controller: _ref,
            enabled: editable,
            maxLength: 100,
            hint: tr('أدخل مرجع العميل'),
            onChanged: (v) => _edit(_d.copyWith(customerRef: v)),
          ),
        ),
      ]),
    );
  }

  /// حالةٌ نصيةٌ صريحة لإعداد النظام (ت-1): «غير شاملة/شاملة للضريبة (16%)».
  String _taxStatusText() {
    final rate = widget.systemTaxRate;
    final args = {'rate': picposDocQty(rate)};
    if (_d.pricesIncludeTax) {
      return rate > 0
          ? tr('الأسعار شاملة للضريبة ({rate}%) — من إعداد النظام', args)
          : tr('الأسعار شاملة للضريبة — من إعداد النظام');
    }
    return rate > 0
        ? tr('الأسعار غير شاملة للضريبة ({rate}%) — من إعداد النظام', args)
        : tr('الأسعار غير شاملة للضريبة — من إعداد النظام');
  }

  Widget _termsCard(PicPosInvoiceDensity d) {
    final editable = _editable;
    return PicPosDocCard(
      key: const Key('q_terms_card'),
      density: d,
      title: tr('شروط العرض'),
      child: Column(children: [
        CheckboxListTile(
          key: const Key('q_valid_until_expiry'),
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          value: _d.pricesValidUntilExpiry,
          onChanged: editable
              ? (v) => _edit(_d.copyWith(pricesValidUntilExpiry: v ?? true))
              : null,
          title: Text(tr('الأسعار سارية حتى تاريخ الانتهاء.'),
              style: TextStyle(fontSize: d.fieldText)),
        ),
        // 🔴 لقطةُ إعداد النظام: مقفلٌ دائماً (onChanged = null).
        CheckboxListTile(
          key: const Key('q_prices_include_tax'),
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          value: _d.pricesIncludeTax,
          onChanged: null,
          title: Text(tr('الأسعار تشمل ضريبة المبيعات'),
              style: TextStyle(fontSize: d.fieldText)),
          subtitle: Text(_taxStatusText(),
              key: const Key('q_tax_status'),
              style: TextStyle(
                  fontSize: d.fieldLabel,
                  fontWeight: FontWeight.w700,
                  color: context.picposMuted)),
        ),
      ]),
    );
  }

  Widget _notesCard(PicPosInvoiceDensity d) => PicPosDocCard(
        density: d,
        title: tr('ملاحظات'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: context.picposField,
            border: Border.all(color: context.picposHairline),
            borderRadius: BorderRadius.circular(9),
          ),
          child: TextField(
            key: const Key('q_notes'),
            controller: _notes,
            enabled: _editable,
            minLines: 2,
            maxLines: 3,
            onChanged: (v) => _edit(_d.copyWith(notes: v)),
            style: TextStyle(fontSize: d.fieldText),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: tr('أدخل ملاحظات عرض السعر…'),
              hintStyle:
                  TextStyle(fontSize: d.fieldText, color: context.picposMuted),
            ),
          ),
        ),
      );
}