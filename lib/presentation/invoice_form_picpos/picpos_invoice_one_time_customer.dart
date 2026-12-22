// J3 — «عميل نقدي»: اسمُ العميل لمرّةٍ واحدة (+ الهاتف) و«حفظ كعميل دائم».
//
// قرارُ المالك: حين يكون طرفُ الفاتورة هو العميلَ النقديَّ النظاميّ، تحمل
// الفاتورةُ اسماً حرّاً اختياريّاً (وهاتفاً) يُخزَّن عليها
// (`sales_invoices.adhoc_customer_name/phone`) ويُطبَع **بدل** «عميل نقدي».
// و«حفظ كعميل دائم» ينشئ عميلاً حقيقيّاً بهذه البيانات (على نهاية مسارٍ،
// حدُّ ائتمانه صفر) وينقل الفاتورةَ إليه **قبل** الحفظ.
//
// ⚠️ عرضٌ خالص: الإنشاءُ عند المنادي ([PicPosSavePermanentCustomer])، والاسمُ
// يُسلَّم بردّ نداءٍ منفصلٍ قبل `onSave` — نفسُ نمط «حساب المبيعات» — فلا
// يتغيّر عقدُ الحفظ المشترك بين المنادين.
part of 'picpos_invoice_form.dart';

/// يُنادى قبل الحفظ مباشرةً — `name`/`phone` فارغان ⇒ `null`.
typedef PicPosOneTimeCustomerCallback = void Function(
    ({String? name, String? phone}) customer);

/// ينشئ العميلَ الدائمَ (حواره وبياناته عند المنادي) ويُرجعه، أو `null`
/// حين يُلغى.
typedef PicPosSavePermanentCustomer = Future<PicPosPartyOption?> Function(
  BuildContext context, {
  required String name,
  String? phone,
});

extension _OneTimeCustomerState on _PicPosInvoiceFormState {
  bool get _showOneTimeCustomer =>
      widget.kind.isSales &&
      widget.onOneTimeCustomerChanged != null &&
      (_party?.isCashParty ?? false);

  void _publishOneTimeCustomer() {
    final cb = widget.onOneTimeCustomerChanged;
    if (cb == null) return;
    String? clean(String v) => v.trim().isEmpty ? null : v.trim();
    cb(_showOneTimeCustomer
        ? (name: clean(_oneTimeName), phone: clean(_oneTimePhone))
        : (name: null, phone: null));
  }

  Future<void> _saveAsPermanentCustomer(BuildContext context) async {
    final create = widget.onSaveAsPermanentCustomer;
    final name = _oneTimeName.trim();
    if (create == null || name.isEmpty) return;
    final phone = _oneTimePhone.trim();
    final created =
        await create(context, name: name, phone: phone.isEmpty ? null : phone);
    if (created == null || !mounted) return;
    setState(() {
      _createdParties.add(created);
      _partyId = created.id;
      _oneTimeName = '';
      _oneTimePhone = '';
    });
  }
}

/// خانةُ العميل حين يكون الطرفُ «عميل نقدي» (S4.4): حقلٌ نصّيٌّ لاسمه الحرّ
/// بدل اختيار عميلٍ مسجَّل. الاسمُ يُخزَّن على الفاتورة ولا يفتح حساباً؛
/// وزرُّ البحث يعيد الخانةَ إلى اختيار عميلٍ مسجَّل.
class _PicPosCashCustomerField extends StatefulWidget {
  const _PicPosCashCustomerField({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  State<_PicPosCashCustomerField> createState() =>
      _PicPosCashCustomerFieldState();
}

class _PicPosCashCustomerFieldState extends State<_PicPosCashCustomerField> {
  late final _name = TextEditingController(text: widget.state._oneTimeName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final muted = _fMuted(context);
    return Material(
      key: const Key('picpos_cash_customer_block'),
      color: _fField(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: const Icon(PhosphorIconsBold.user,
                  size: IconScale.action, color: Colors.white),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    tr('اسم العميل النقدي'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: FontScale.micro, fontWeight: FontWeight.w800, color: muted),
                  ),
                  TextField(
                    key: const Key('picpos_one_time_name'),
                    controller: _name,
                    maxLines: 1,
                    onChanged: (v) => s.setState(() => s._oneTimeName = v),
                    style: const TextStyle(
                        fontSize: FontScale.compat135, fontWeight: FontWeight.w800),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      hintText: tr('اكتب اسم العميل (اختياري)'),
                      hintStyle: TextStyle(
                          fontSize: FontScale.compat135,
                          fontWeight: FontWeight.w700,
                          color: muted),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('picpos_use_registered_customer'),
              tooltip: tr('ابحث عن عميل بالاسم أو الهاتف'),
              visualDensity: VisualDensity.compact,
              onPressed: s._useRegisteredCustomer,
              icon: Icon(PhosphorIconsBold.magnifyingGlass,
                  size: IconScale.small, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// صفُّ الهاتف وزرُّ «حفظ كعميل دائم» تحت شريط المستند. الاسمُ في خانة
/// العميل نفسها ([_PicPosCashCustomerField]).
class _PicPosOneTimeCustomerBar extends StatefulWidget {
  const _PicPosOneTimeCustomerBar({required this.state});
  final _PicPosInvoiceFormState state;

  @override
  State<_PicPosOneTimeCustomerBar> createState() =>
      _PicPosOneTimeCustomerBarState();
}

class _PicPosOneTimeCustomerBarState extends State<_PicPosOneTimeCustomerBar> {
  late final _phone = TextEditingController(text: widget.state._oneTimePhone);

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.state;
    final canSave = s.widget.onSaveAsPermanentCustomer != null &&
        s._oneTimeName.trim().isNotEmpty;
    return Container(
      key: const Key('picpos_one_time_customer'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: AppColors.info.withValues(alpha: .35)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 200,
            child: TextField(
              key: const Key('picpos_one_time_phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('الهاتف (اختياري)'),
                prefixIcon: const Icon(PhosphorIconsBold.phone, size: IconScale.small),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => s._oneTimePhone = v),
            ),
          ),
          if (s.widget.onSaveAsPermanentCustomer != null)
            OutlinedButton.icon(
              key: const Key('picpos_save_permanent_customer'),
              onPressed:
                  canSave ? () => s._saveAsPermanentCustomer(context) : null,
              icon: const Icon(PhosphorIconsBold.userPlus, size: IconScale.small),
              label: Text(tr('حفظ كعميل دائم')),
            ),
          Text(
            tr('يُطبع الاسم على الفاتورة بدل «عميل نقدي»'),
            style: TextStyle(fontSize: FontScale.micro, color: _fMuted(context)),
          ),
        ],
      ),
    );
  }
}