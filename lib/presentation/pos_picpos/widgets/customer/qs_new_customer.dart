import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../data/providers/providers.dart';
import '../../../../services/client_write_interceptor.dart';
import '../../../parties_picpos/dialogs/party_dialog_fields_picpos.dart';
import '../../../parties_picpos/dialogs/party_name_warning.dart';
import '../../../parties_picpos/dialogs/party_phone_dedupe.dart';
import '../../../picpos_shell/picpos_dialog.dart';
import '../../../pos/providers/cart_controller.dart';
import '../../../screens/parties/party_helpers.dart';
import '../../../screens/parties/providers/party_groups_controller.dart';
import '../../../widgets/permission_guard.dart';
import '../picpos_cart_permissions.dart';

/// «عميل جديد» من البيع السريع: ينشئ عميلاً ويختاره في السلة.
/// إعادةُ التركيز للماسح على المنادي بعد `await`.
Future<void> showQsNewCustomer(BuildContext context, WidgetRef ref) async {
  if (!await ensureSelectCustomerPermission(ref, context)) return;
  if (!context.mounted) return;
  if (!await ensurePermission(ref, context, PermissionCodes.posCustomerAdd,
      actionName: tr('إضافة عميل سريع'))) {
    return;
  }
  if (!context.mounted) return;
  await addPosCustomer(context, ref);
}

/// يفتح نموذج العميل الجديد ويختار الناتج في السلة — المُنشأ، أو القائمَ الذي
/// اختاره المستخدم عند تكرار الهاتف — ويعيد اسمه، أو `null` عند الإلغاء.
/// الصلاحيةُ على المنادي.
Future<String?> addPosCustomer(BuildContext context, WidgetRef ref) async {
  final cart = ref.read(cartControllerProvider.notifier);
  final parties = ref.read(partiesRepositoryProvider);
  final added = await showDialog<({int id, String name})>(
    context: context,
    builder: (_) => const _NewCustomerDialog(),
  );
  if (added == null) return null;
  final party = await parties.getPartyById(added.id);
  if (party == null) {
    // جهازُ عميل: الصفُّ لم يصل بالسحب بعد.
    cart.setCustomer(added.id, added.name);
    return added.name;
  }
  selectPosCustomer(cart, party);
  return party.name;
}

/// يختار [c] في السلة بقائمة أسعاره، وبالآجل والتوصيل لمنصّات التوصيل.
void selectPosCustomer(CartController cart, Party c) {
  cart.setCustomer(c.id, c.name);
  cart.setPriceLevel(c.priceLevel);
  if (const ['talabat', 'careem', 'ashyae'].contains(c.priceLevel)) {
    cart.setPaymentMethod('credit');
    cart.setOrderType('delivery');
  }
}

class _NewCustomerDialog extends ConsumerStatefulWidget {
  const _NewCustomerDialog();

  @override
  ConsumerState<_NewCustomerDialog> createState() => _NewCustomerDialogState();
}

class _NewCustomerDialogState extends ConsumerState<_NewCustomerDialog> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _taxId = TextEditingController();
  int? _groupId;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _taxId.dispose();
    super.dispose();
  }

  void _error(String message) =>
      AppToast.show(context, message, type: ToastType.error);

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty) {
      _error(tr('يرجى إدخال اسم العميل'));
      return;
    }
    setState(() => _saving = true);
    try {
      final result = await _create();
      if (result != null && mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) _error(tr('خطأ في إضافة العميل: {e}', {'e': e}));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// `null` حين تراجع المستخدم عند تنبيه التشابه.
  Future<({int id, String name})?> _create() async {
    String? filled(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    final name = _name.text.trim();
    final phone = filled(_phone);
    final address = filled(_address);
    final taxId = normalizePartyTaxId(_taxId.text);
    final repo = ref.read(partiesRepositoryProvider);

    if (phone != null) {
      final same = await checkPhoneDuplicate(context, ref, phone);
      if (same.cancelled) return null;
      if (same.existingId != null) return (id: same.existingId!, name: name);
    }
    if (!mounted ||
        !await confirmPartyName(context, ref, name,
            isCustomer: true, isSupplier: false)) {
      return null;
    }
    // جهازُ العميل يكتب على المضيف، وغيرُه محلّياً.
    var id = await ClientWriteInterceptor.createParty(
      name: name,
      phone: phone,
      address: address,
      taxId: taxId,
      groupId: _groupId,
    );
    id ??= await repo.insertParty(PartiesCompanion.insert(
      name: name,
      phone: Value(phone),
      address: Value(address),
      taxId: Value(taxId),
      groupId: Value(_groupId),
      isCustomer: const Value(true),
      isSupplier: const Value(false),
    ));
    await _log(name);
    return (id: id, name: name);
  }

  Future<void> _log(String name) async {
    final user = ref.read(authProvider).user;
    try {
      await ref.read(activityLogRepositoryProvider).logActivity(
            userId: user?.id,
            userName: user?.displayName ?? tr('مستخدم'),
            action: 'add_customer',
            entityType: 'party',
            description: tr('إضافة {p0}: {p1}',
                {'p0': getTypeArabicName('customer'), 'p1': name}),
          );
    } catch (e) {
      debugPrint('[NewCustomer] activity log failed: $e'); // العميلُ محفوظ
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = (ref.watch(activePartyGroupsProvider).value ?? const [])
        .where((g) => g.type == 'customer' || g.type == 'both')
        .toList();
    Widget field(String key, TextEditingController c, String label,
            IconData icon, {bool autofocus = false, TextInputType? keyboard}) =>
        TextField(
          key: Key(key),
          controller: c,
          autofocus: autofocus,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
        );
    return PicPosDialog(
      icon: PhosphorIconsBold.userPlus,
      title: tr('عميل جديد'),
      subtitle: tr('يُنشأ حسابه ويُختار في الفاتورة الحالية'),
      width: 520,
      onCancel: _saving ? null : () => Navigator.pop(context),
      primaryAction: PicPosDialogAction(
        label: tr('إضافة واختيار'),
        icon: PhosphorIconsBold.check,
        busy: _saving,
        onPressed: _saving ? null : _save,
      ),
      body: [
        field('qs_new_customer_name', _name, tr('الاسم *'),
            PhosphorIconsBold.user, autofocus: true),
        field('qs_new_customer_phone', _phone, tr('رقم الهاتف'),
            PhosphorIconsBold.phone, keyboard: TextInputType.phone),
        field('qs_new_customer_address', _address, tr('العنوان'),
            PhosphorIconsBold.mapPin),
        PartyTaxIdField(controller: _taxId),
        if (groups.isNotEmpty)
          DropdownButtonFormField<int?>(
            key: const Key('qs_new_customer_group'),
            initialValue: _groupId,
            decoration: InputDecoration(
              labelText: tr('المجموعة'),
              prefixIcon: const Icon(PhosphorIconsBold.usersThree),
            ),
            items: [
              DropdownMenuItem(value: null, child: Text(tr('— بدون مجموعة —'))),
              for (final g in groups)
                DropdownMenuItem(value: g.id, child: Text(g.name)),
            ],
            onChanged: (v) => setState(() => _groupId = v),
          ),
      ],
    );
  }
}
