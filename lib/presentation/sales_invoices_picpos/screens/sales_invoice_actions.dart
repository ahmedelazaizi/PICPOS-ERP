// ignore_for_file: avoid_dynamic_calls
// ignore_for_file: library_private_types_in_public_api
// Split out of sales_invoice_dialogs.dart (file-size ratchet): detail-field
// helpers, WhatsApp send and print. Bodies moved verbatim.
part of 'sales_invoices_picpos_screen.dart';

extension SalesInvoiceActionsExt on _SalesInvoicesPicposScreenState {
  /// حقيقة سياقية: تسمية صغيرة فوق القيمة. مصمّمة تترص في `Wrap`.
  Widget _metaField(String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: FontScale.bodySmall, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════
  // PRINT INVOICE
  // ══════════════════════════════════════════════════════

  /// إرسالُ الفاتورة على واتساب — البندُ الثاني (2026-09-12).
  ///
  /// ⚠️ **ورقمُ العميل يُقرأ من صفِّه لا من الفاتورة**: لا عمودَ هاتفٍ على
  /// الفاتورة، و«عميلٌ نقديٌّ» بلا صفٍّ لا رقمَ له — فيُقال ذلك صراحةً بدل
  /// فتح حوارٍ برقمٍ فارغٍ يظنّه الموظّفُ عطباً.
  Future<void> _sendInvoiceWhatsApp(InvoiceEntity invoice) async {
    final db = ref.read(databaseProvider);
    final shopName = await db.getSettingValue('company_name') ?? '';

    Party? party;
    if (invoice.partyId case final id? when id > 0) {
      party = await (db.select(
        db.parties,
      )..where((p) => p.id.equals(id))).getSingleOrNull();
    }
    // ربطُ «عميل نقدي» (الدفعة 1): الطرفُ النظاميّ لا رقمَ له، فيُعامَل
    // كالفاتورة بلا عميل — إلا إن حملت الفاتورةُ هاتفَ اسمٍ لمرّةٍ واحدة.
    String? sendPhone = party?.phone;
    String? sendName = party?.name;
    if (party != null && await db.isCashLinkWalkInParty(party.id)) {
      final row = invoice.id == null
          ? null
          : await db.getSalesInvoiceById(invoice.id!);
      final adhocPhone = row?.adhocCustomerPhone?.trim() ?? '';
      if (adhocPhone.isEmpty) {
        party = null;
      } else {
        sendPhone = adhocPhone;
        sendName = row?.adhocCustomerName?.trim().isNotEmpty == true
            ? row!.adhocCustomerName!.trim()
            : party.name;
      }
    }
    if (!mounted) return;

    if (party == null) {
      AppToast.show(
        context,
        tr('الفاتورةُ بلا عميلٍ مسجَّل — لا رقمَ يُرسَل إليه'),
      );
      return;
    }

    await WhatsAppSendDialog.show(
      context,
      ref,
      title: tr('إرسال الفاتورة'),
      rawPhone: sendPhone,
      message: composeInvoiceMessage(
        shopName: shopName,
        customerName: sendName ?? party.name,
        invoiceNumber: invoice.invoiceNumber,
        total: invoice.total,
        issuedAt: invoice.invoiceDate,
      ),
      actionLogLabel: tr('فاتورة {p0}', {'p0': invoice.invoiceNumber}),
    );
  }

  void _printInvoice(InvoiceEntity invoice) async {
    try {
      // Bound `sales_invoice` template first, else the receipt as before.
      final printingService = ref.read(printingServiceProvider);
      // النتيجةُ تلتقط الإلغاءَ والإخفاقَ الهادئ؛ واستثناءُ القالب يمرّ
      // إلى التنبيه أدناه كي يقرأ المستخدمُ سببَه.
      final printed = await printingService.printSalesInvoiceDocument(
        invoice.id!,
      );
      if (mounted) showPrintDecisionIfAny(context);
      if (!printed && mounted) {
        AppToast.show(
          context,
          tr('تعذّرت الطباعة — تأكد من الطابعة'),
          type: ToastType.error,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          tr('خطأ في الطباعة: {e}', {'e': e}),
          type: ToastType.error,
        );
      }
    }
  }
}
