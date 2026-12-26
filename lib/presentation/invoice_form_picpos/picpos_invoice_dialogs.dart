// حواراتُ الفاتورة على الحوار المشترك (التصميم B): التأكيدات، ومنتقي البحث.
// المحتوى والمسمياتُ والمفاتيحُ والقيمُ المرجَعة كما كانت.
part of 'picpos_invoice_form.dart';

/// تذييلُ حوارٍ يحمل أزراراً بمفاتيحها: الثانويُّ ثمّ الأساسيُّ في النهاية.
class _DialogActions extends StatelessWidget {
  const _DialogActions({required this.actions});
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: BoxDecoration(
      color: _fField(context),
      border: Border(top: BorderSide(color: context.picposHairline)),
    ),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: actions,
    ),
  );
}

/// تأكيدٌ بزرَّين — يعيد `false` عند الإغلاق بلا اختيار.
Future<bool> _invoiceConfirm(
  BuildContext context, {
  Key? key,
  required IconData icon,
  required String title,
  required String message,
  required String cancel,
  required String confirm,
  Key? cancelKey,
  Key? confirmKey,
  bool danger = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => PicPosDialog(
      key: key,
      icon: icon,
      accent: danger ? AppColors.error : AppColors.primary,
      title: title,
      width: 420,
      body: [Text(message)],
      ask: _DialogActions(
        actions: [
          TextButton(
            key: cancelKey,
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(cancel),
          ),
          FilledButton(
            key: confirmKey,
            style: danger ? PicPosButtonStyles.danger() : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirm),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

/// منتقٍ ببحثٍ — يُستعمل للطرف والمخزن ومركز التكلفة.
///
/// ⚠️ **والبحثُ ليس زينة**: قوائمُ الأطراف قد تبلغ آلافاً، ومنتقٍ بلا بحثٍ
/// يجعل اختيارَ عميلٍ تمريراً لا ينتهي — وهو العطبُ نفسُه الذي عولج في
/// قائمة العملاء والموردين.
class _SearchPickerDialog extends StatefulWidget {
  const _SearchPickerDialog({required this.title, required this.items});

  final String title;
  final List<({int id, String title, String subtitle})> items;

  @override
  State<_SearchPickerDialog> createState() => _SearchPickerDialogState();
}

class _SearchPickerDialogState extends State<_SearchPickerDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final muted = _fMuted(context);
    final q = _q.trim().toLowerCase();
    final items = q.isEmpty
        ? widget.items
        : widget.items
              .where(
                (i) =>
                    i.title.toLowerCase().contains(q) ||
                    i.subtitle.toLowerCase().contains(q),
              )
              .toList();
    final height = MediaQuery.sizeOf(context).height;

    return PicPosDialog(
      icon: PhosphorIconsBold.magnifyingGlass,
      title: widget.title,
      width: 420,
      scrollable: false,
      body: [
        TextField(
          autofocus: true,
          onChanged: (v) => setState(() => _q = v),
          decoration: InputDecoration(
            hintText: tr('بحث...'),
            isDense: true,
            prefixIcon: Icon(
              PhosphorIconsBold.magnifyingGlass,
              size: IconScale.compact,
              color: muted,
            ),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: math.min(360, height * .45)),
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    tr('لا نتائج'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                )
              : Material(
                  type: MaterialType.transparency,
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final it = items[i];
                      return ListTile(
                        dense: true,
                        title: Text(
                          it.title,
                          style: const TextStyle(
                            fontSize: FontScale.bodySmall,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: it.subtitle.isEmpty
                            ? null
                            : Text(
                                it.subtitle,
                                style: TextStyle(
                                  fontSize: FontScale.micro,
                                  color: muted,
                                ),
                              ),
                        onTap: () => Navigator.pop(context, it.id),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// حوارُ سبب التجاوز — يملك متحكّمَه فيُتلَفه مع نهاية انتقال الإغلاق.
class _CreditOverrideDialog extends StatefulWidget {
  const _CreditOverrideDialog();

  @override
  State<_CreditOverrideDialog> createState() => _CreditOverrideDialogState();
}

class _CreditOverrideDialogState extends State<_CreditOverrideDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return PicPosDialog(
      key: const Key('picpos_credit_override_dialog'),
      icon: PhosphorIconsBold.shieldCheck,
      title: tr('تجاوز الحد الائتماني بإذن مدير'),
      body: [
        TextField(
        key: const Key('picpos_credit_override_reason'),
        controller: _reason,
        autofocus: true,
        maxLines: 3,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: tr('سبب التجاوز (إلزامي)')),
      ),
      ],
      ask: _DialogActions(
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إلغاء')),
          ),
          FilledButton(
            key: const Key('picpos_credit_override_confirm'),
            onPressed: text.isEmpty
                ? null
                : () => Navigator.pop(context, text),
            child: Text(tr('تأكيد التجاوز')),
          ),
        ],
      ),
    );
  }
}
