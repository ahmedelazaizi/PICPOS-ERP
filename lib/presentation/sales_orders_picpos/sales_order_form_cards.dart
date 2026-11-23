// بطاقاتُ ترويسة طلب البيع (العميل وشروط البيع · بيانات الطلب · الملاحظات) —
// جزءٌ من `sales_order_form_picpos.dart` (استُخرجت لإبقاء الملف دون حدّ الحجم).
part of 'sales_order_form_picpos.dart';

extension _SalesOrderCards on _SalesOrderFormPicposState {
  Widget? _note(
    List<SalesDocumentIssue> shown,
    PicPosDocFieldId field,
    String key,
    PicPosInvoiceDensity d,
  ) {
    final t = picposDocNoteFor(shown, field);
    return t == null
        ? null
        : PicPosDocFieldNote(key: Key(key), text: t, density: d);
  }

  Widget _customerCard(
      PicPosInvoiceDensity d, double w, List<SalesDocumentIssue> shown) {
    final l = widget.lookups;
    final editable = _editable;
    final scale = picposDocTextScale(context);
    final custNote =
        _note(shown, PicPosDocFieldId.customer, 'picpos_doc_note_customer', d);
    return PicPosDocCard(
      key: const Key('so_customer_card'),
      density: d,
      title: tr('بيانات العميل وشروط البيع'),
      child: PicPosDocGrid(minColWidth: 200, children: [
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
          label: tr('مندوب المبيعات'),
          child: PicPosDocDropdown<int>(
            key: const Key('so_rep'),
            density: d,
            value: _d.repEmployeeId,
            items: [for (final r in l.reps) DropdownMenuItem(value: r.id, child: Text(r.name))],
            onChanged: editable ? (v) => _edit(_d.copyWith(repEmployeeId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          isRequired: widget.canApprove,
          label: tr('طريقة الدفع'),
          note: _note(shown, PicPosDocFieldId.payment, 'picpos_doc_note_payment', d),
          child: PicPosDocDropdown<String>(
            key: const Key('so_payment'),
            density: d,
            value: _d.paymentMethod,
            items: [
              DropdownMenuItem(value: 'cash', child: Text(tr('نقدي'))),
              DropdownMenuItem(value: 'credit', child: Text(tr('آجل'))),
              DropdownMenuItem(value: 'bank', child: Text(tr('بنكي'))),
              DropdownMenuItem(value: 'click', child: Text(tr('كليك'))),
            ],
            onChanged: editable ? (v) => _edit(_d.copyWith(paymentMethod: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('عملة الطلب'),
          child: PicPosDocDropdown<int>(
            key: const Key('so_currency'),
            density: d,
            value: _d.currencyId,
            items: [
              for (final c in l.currencies)
                DropdownMenuItem(value: c.id, child: Text('${c.name} (${c.code})')),
            ],
            onChanged: editable ? (v) => _edit(_d.copyWith(currencyId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('سعر البيع'),
          child: PicPosDocDropdown<int>(
            key: const Key('so_price_list'),
            density: d,
            value: _d.priceListId,
            items: [for (final p in l.priceLists) DropdownMenuItem(value: p.id, child: Text(p.name))],
            onChanged: editable ? (v) => _edit(_d.copyWith(priceListId: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('شروط التسليم'),
          child: PicPosDocDropdown<String>(
            key: const Key('so_delivery_terms'),
            density: d,
            value: _d.deliveryTerms,
            items: [
              DropdownMenuItem(
                  value: SalesOrderDeliveryTerms.warehousePickup,
                  child: Text(tr('تسليم من المستودع'))),
              DropdownMenuItem(
                  value: SalesOrderDeliveryTerms.deliverToCustomer,
                  child: Text(tr('توصيل إلى العميل'))),
            ],
            onChanged: editable ? (v) => _edit(_d.copyWith(deliveryTerms: v)) : null,
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('عنوان التسليم'),
          child: PicPosDocTextInput(
            key: const Key('so_address'),
            density: d,
            controller: _address,
            enabled: editable,
            hint: tr('أدخل عنوان التسليم'),
            onChanged: (v) => _edit(_d.copyWith(deliveryAddress: v)),
          ),
        ),
        PicPosDocField(
          density: d,
          label: tr('مرجع العميل (اختياري)'),
          note: _note(shown, PicPosDocFieldId.other, 'picpos_doc_note_other', d),
          child: PicPosDocTextInput(
            key: const Key('so_customer_ref'),
            density: d,
            controller: _ref,
            enabled: editable,
            maxLength: 100,
            hint: tr('أدخل مرجع الطلب'),
            onChanged: (v) => _edit(_d.copyWith(customerRef: v)),
          ),
        ),
      ]),
    );
  }

  Widget _orderCard(
      PicPosInvoiceDensity d, double w, List<SalesDocumentIssue> shown) {
    final l = widget.lookups;
    final editable = _editable;
    final wh = l.warehouseOf(_d.warehouseId);
    final locked = _d.lines.isNotEmpty;
    final whNote =
        _note(shown, PicPosDocFieldId.warehouse, 'picpos_doc_note_warehouse', d);
    return PicPosDocCard(
      key: const Key('so_order_card'),
      density: d,
      title: tr('بيانات الطلب'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PicPosDocGrid(maxCols: 2, minColWidth: 150, children: [
            PicPosDocField(
              density: d,
              readOnly: true,
              label: tr('رقم طلب البيع'),
              child: PicPosDocValue(
                  _d.orderNumber ?? tr('يُولَّد عند الحفظ'),
                  density: d),
            ),
            PicPosDocField(
              density: d,
              label: tr('تاريخ الطلب'),
              child: PicPosDocDatePick(
                density: d,
                value: _d.orderDate,
                onPicked: editable ? (v) => _edit(_d.copyWith(orderDate: v)) : null,
              ),
            ),
            // «نوع الطلب» بلا عمود: مشتقٌّ من رابط عرض السعر (قرار المالك).
            PicPosDocField(
              key: const Key('so_order_type'),
              density: d,
              readOnly: true,
              label: tr('نوع الطلب'),
              child: PicPosDocValue(_typeText(), density: d),
            ),
            PicPosDocField(
              density: d,
              readOnly: true,
              label: tr('الفرع'),
              child: PicPosDocValue(wh?.branchName ?? '—', density: d),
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
                            key: const Key('so_change_warehouse'),
                            onPressed: _changeWarehouse,
                            icon: const Icon(Icons.lock_outline, size: 14),
                            label: Text(tr('تغيير المخزن'),
                                style: TextStyle(fontSize: d.fieldLabel)),
                          ),
                      ],
                    ),
              child: PicPosDocDropdown<int>(
                key: const Key('so_warehouse'),
                density: d,
                value: _d.warehouseId,
                items: [for (final w in l.warehouses) DropdownMenuItem(value: w.id, child: Text(w.name))],
                // قفلُ المخزن بعد أول سطر (الأسعارُ والكمياتُ تتبعه).
                onChanged: editable && !locked
                    ? (v) => _edit(_d.copyWith(warehouseId: v))
                    : null,
              ),
            ),
            PicPosDocField(
              density: d,
              label: tr('موعد التسليم المتوقع'),
              note: _note(shown, PicPosDocFieldId.expected, 'picpos_doc_note_expected', d),
              child: PicPosDocDatePick(
                key: const Key('so_expected'),
                density: d,
                value: _d.expectedDate,
                firstDate: _d.orderDate,
                onPicked: editable ? (v) => _edit(_d.copyWith(expectedDate: v)) : null,
              ),
            ),
          ]),
          SizedBox(height: d.gap),
          // س-5: الحجزُ عند الاعتماد لا الحفظ، ولا حركةَ مخزون.
          Text(
            tr('يُحجز المخزون عند اعتماد الطلب لا عند الحفظ، ولا تُنشأ حركة مخزون.'),
            key: const Key('so_stock_note'),
            style: TextStyle(fontSize: d.fieldLabel, color: context.picposMuted),
          ),
        ],
      ),
    );
  }

  Widget _notesCard(PicPosInvoiceDensity d) => PicPosDocCard(
        density: d,
        title: tr('ملاحظات الطلب'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: context.picposField,
            border: Border.all(color: context.picposHairline),
            borderRadius: BorderRadius.circular(9),
          ),
          child: TextField(
            key: const Key('so_notes'),
            controller: _notes,
            enabled: _editable,
            minLines: 2,
            maxLines: 3,
            onChanged: (v) => _edit(_d.copyWith(notes: v)),
            style: TextStyle(fontSize: d.fieldText),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: tr('أضف ملاحظات الطلب…'),
              hintStyle: TextStyle(fontSize: d.fieldText, color: context.picposMuted),
            ),
          ),
        ),
      );
}