part of 'database.dart';

/// v190 — الأطرافُ النظاميّة: «عميل نقدي» و«مورد نقدي» (J3، قرارُ المالك).
///
/// Raw SQL outside Drift's table model (no codegen run), following
/// `purchase_invoice_purchase_account_schema.dart`:
///
/// • `parties.system_role` — `NULL` for every ordinary party,
///   [kSystemRoleCashCustomer] / [kSystemRoleCashSupplier] for the ONE system
///   cash customer / cash supplier (a partial UNIQUE index keeps each role on
///   a single row).
/// • [ensureSystemCashParties] runs on every non-client startup: it keeps an
///   existing flagged row, otherwise ADOPTS an existing cash party (the
///   `pos_default_customer_id` setting, then a customer-only / supplier-only
///   party named «عميل نقدي» / «مورد نقدي» / «نقدي»…) so history keeps its
///   references, otherwise creates one through the normal [PartyDao.insertParty]
///   path — which links it to a sub-account under the AR (1121) / AP (2111)
///   control account like every other party. A party that is BOTH customer
///   and supplier is never adopted as a cash party.
/// • System parties cannot be deleted/deactivated and keep their role flags
///   ([lockSystemPartyFields]); their name stays editable (cosmetic) and
///   `trData` shows the English name while it is untouched.
/// • The cash customer is on EVERY route (phase F exception): it is never put
///   in `route_customers` (see `assignCustomerToRoute`), and the cloud serves
///   it to every rep.
///
/// Travels by the generic `SELECT *` delta pull (the column rides `parties`)
/// and by the cloud master push (`systemRole`).
const String kSystemRoleCashCustomer = 'cash_customer';
const String kSystemRoleCashSupplier = 'cash_supplier';
const String kCashCustomerDefaultName = 'عميل نقدي';
const String kCashSupplierDefaultName = 'مورد نقدي';

typedef _SystemPartySpec = ({
  String role,
  String name,
  String code,
  bool isCustomer,
  List<String> candidateNames,
});

const List<_SystemPartySpec> _systemPartySpecs = [
  (
    role: kSystemRoleCashCustomer,
    name: kCashCustomerDefaultName,
    code: 'CUST-CASH',
    isCustomer: true,
    candidateNames: [
      kCashCustomerDefaultName,
      'عميل نقدى',
      'العميل النقدي',
      'نقدي',
      'Cash Customer',
      'Walk-in Customer',
    ],
  ),
  (
    role: kSystemRoleCashSupplier,
    name: kCashSupplierDefaultName,
    code: 'SUP-CASH',
    isCustomer: false,
    candidateNames: [
      kCashSupplierDefaultName,
      'مورد نقدى',
      'المورد النقدي',
      'نقدي',
      'Cash Supplier',
    ],
  ),
];

/// ربطُ البيع النقديّ بـ«عميل نقدي» — مفتاحُ الإعداد. **مشغَّلٌ افتراضياً**:
/// غيابُه = مشغَّل، و`0`/`false` وحدهما = مطفأ (مفتاحُ طوارئ للرجوع).
const String kCashLinkWalkInSettingKey = 'cash_link_walk_in_sales';

/// رمزُ رفض الآجل/الجزئي على «عميل نقدي» — هو رمزُ `SaleCreditPartyGuard`
/// (`kCustomerRequiredForCreditCode`) نفسُه كي يتعرّف عليه كلُّ مستدعٍ قائم.
const String kCashCreditRejectCode = 'customer_required_for_credit';

/// نصُّ رفض البيع النقدي الناقص (CASH-1، قرار المالك 26-12).
const String kCashSaleFullPaymentText =
    'البيع النقدي يتطلب دفع كامل المبلغ؛ اختر عميلاً للبيع الآجل';

/// معرّفُ «عميل نقدي» المخزَّن لكلّ مثيلِ قاعدة. يُتحقَّق منه بقراءةٍ واحدةٍ
/// على المفتاح الأساسيّ في كلّ بيع، فلا يُصدَّق وحده أبداً.
class _CashLinkCache {
  int? id;
  final Set<String> warned = <String>{};
}

final Expando<_CashLinkCache> _cashLinkCaches = Expando('cashLinkCache');

extension CashLinkWalkIn on AppDatabase {
  _CashLinkCache get _cashLinkCache =>
      _cashLinkCaches[this] ??= _CashLinkCache();

  /// تنبيهٌ واحدٌ لكلّ نوعٍ في عمر المثيل — لا يُغرق السجلَّ في كلّ بيع.
  void _cashLinkWarn(String kind, Object? detail) {
    if (_cashLinkCache.warned.add(kind)) {
      debugPrint('[CASH-LINK] $kind — falling back to NULL customer: $detail');
    }
  }

  /// يُنسى المخزَّن (بعد `ensureSystemCashParties` أو سحبِ صفوف `parties`).
  void invalidateCashLinkCache() => _cashLinkCache.id = null;

  /// [partyId] هو معرّفُ «عميل نقدي» المخزَّن (بلا قراءة) — للمسارات الساخنة
  /// التي لا تحتاج استعلاماً لتعرف أنّ الطرف عامٌّ (لا مسار ولا مهلةَ سدادٍ ولا
  /// ولاء). `false` عند البرودة فتعمل الاستعلاماتُ كما كانت.
  bool isKnownCashCustomer(int? partyId) =>
      partyId != null && _cashLinkCache.id == partyId;

  /// المفتاح مشغَّل؟ قراءةٌ واحدة. للمستهلكين خارج مسار البيع الساخن.
  Future<bool> isCashLinkEnabled() async {
    try {
      final v = await getSettingValue(kCashLinkWalkInSettingKey);
      return _cashLinkOn(v);
    } catch (e) {
      _cashLinkWarn('setting_read_failed', e);
      return false;
    }
  }

  /// معرّفُ «عميل نقدي» حين يكون الربطُ مشغَّلاً، وإلا `null`: يستعمله
  /// المستهلكون (الوردية، التحليلات، المرتجع…) ليعاملوه «بلا عميل».
  /// مطفأً ⇒ `null` ⇒ استعلاماتُهم حرفياً كما كانت.
  Future<int?> cashLinkPartyIdIfEnabled() async {
    if (!await isCashLinkEnabled()) return null;
    try {
      return await systemPartyId(kSystemRoleCashCustomer);
    } catch (e) {
      _cashLinkWarn('party_read_failed', e);
      return null;
    }
  }

  /// جزءُ شرطٍ `AND <col> <> <cashId>` يستبعد «عميل نقدي» من مؤشّرات العملاء
  /// حين الربطُ مشغَّل، وإلا `''` فيبقى الاستعلامُ حرفياً كما كان.
  Future<String> cashLinkExcludeSql(String col) async {
    final id = await cashLinkPartyIdIfEnabled();
    return id == null ? '' : ' AND $col <> $id';
  }

  /// ن-5: مشتري الفوترة الإلكترونية لبيعٍ بلا عميلٍ مسجَّل (بلا عميلٍ أو «عميل
  /// نقدي»): الاسمُ المُدخَل لمرّةٍ واحدةٍ إن وُجد وإلا `null`؛ و«عميل نقدي» لا
  /// يُرسَل اسماً فعلياً أبداً. `null` للنتيجة ⇒ عميلٌ مسجَّل (يُقرأ من `parties`).
  Future<({Map<String, dynamic>? buyer})?> walkInBuyerFor(
      SalesInvoiceData sale) async {
    if (sale.customerId != null && !await isCashCustomer(sale.customerId)) {
      return null;
    }
    final name = sale.adhocCustomerName?.trim();
    return (buyer: name == null || name.isEmpty ? null : {'name': name});
  }

  /// ن-3 (DEFECT-317): الردُّ الفوريّ على مستند مرتجعٍ يظهر في كشف الحساب
  /// **مديناً من المستند نفسه** (سطرُ المرتجع دائنٌ يُضاف في الكشف)، بلا سندِ
  /// صرفٍ ثانٍ وبلا قيدٍ مكرَّر — فيزول الرصيدُ الدائنُ الوهميّ.
  List<PartyStatementEntry> returnRefundEntries(SalesInvoiceData sale) {
    if (sale.saleType != 'return' || sale.paid <= 0.005) return const [];
    return [
      PartyStatementEntry(
        // بعد سطر المرتجع مباشرةً عند الفرز بالتاريخ.
        date: sale.invoiceDate.add(const Duration(microseconds: 1)),
        description: 'رد نقدي - مرتجع مبيعات',
        invoiceNumber: sale.invoiceNumber,
        entryType: 'sales_return',
        debit: sale.paid,
        credit: 0.0,
        balance: 0.0,
        referenceId: sale.id,
        referenceType: 'sales_return',
      ),
    ];
  }

  /// ن-3 لمرتجعِ **شاشة «مرتجع المبيعات»** (الشكلُ أ): لا مستندَ مرتجعٍ في
  /// `sales_invoices` يحمل السطرين، فالحركةُ `sales_return` (نوعُها `payment`)
  /// هي وحدَها أثرُ الردّ الفوريّ. تُظهِر الكشفَ بسطرين من الحركة نفسها —
  /// مرتجعٌ دائنٌ وردٌّ مدين — والصافي صفر، بلا سندِ صرفٍ مكرَّر. [isBank] من
  /// نوع الخزنة. أما ما قوصص من الذمّة فمذكّرةُ `sales_return_balance` أصلاً.
  List<PartyStatementEntry> screenReturnRefundEntries(
    SafeTransactionData t, {
    required bool isBank,
  }) =>
      [
        PartyStatementEntry(
          date: t.createdAt,
          description: 'مرتجع مبيعات',
          invoiceNumber: t.voucherNumber,
          entryType: 'sales_return',
          debit: 0.0,
          credit: t.amount,
          balance: 0.0,
          referenceId: t.id,
          referenceType: 'safe_transaction',
        ),
        PartyStatementEntry(
          // بعد سطر المرتجع مباشرةً عند الفرز بالتاريخ.
          date: t.createdAt.add(const Duration(microseconds: 1)),
          description: isBank
              ? 'رد بنكي - مرتجع مبيعات'
              : 'رد نقدي - مرتجع مبيعات',
          invoiceNumber: t.voucherNumber,
          entryType: 'sales_return',
          debit: t.amount,
          credit: 0.0,
          balance: 0.0,
          referenceId: t.id,
          referenceType: 'safe_transaction',
        ),
      ];

  /// AR-1: a cancelled return gives the debt back — the mirror of its
  /// `sales_return_balance` memo, shown debit. The refund's own reversal never
  /// moved the customer's balance, so it shows nothing. `null` ⇒ [t] is not a
  /// return reversal.
  List<PartyStatementEntry>? returnReversalEntries(
    SafeTransactionData t, {
    required bool isCustomer,
  }) {
    if (t.category == 'sales_return_reverse') return const [];
    if (!isCustomer || t.category != 'sales_return_balance_reverse') {
      return null;
    }
    return [
      PartyStatementEntry(
        date: t.createdAt,
        description: t.description ?? 'إلغاء مرتجع مبيعات',
        invoiceNumber: t.voucherNumber,
        entryType: t.transactionType, // 'memo'
        debit: t.amount,
        credit: 0.0,
        balance: 0.0,
        referenceId: t.id,
        referenceType: 'safe_transaction',
      ),
    ];
  }

  /// [partyId] هو «عميل نقدي» **والربطُ مشغَّل**؟ للمستهلكين الذين يعاملونه
  /// «بلا عميل» (الفوترة الإلكترونية، واتساب…). مطفأً ⇒ `false` دائماً.
  Future<bool> isCashLinkWalkInParty(int? partyId) async {
    if (partyId == null || !await isCashLinkEnabled()) return false;
    try {
      return await isCashCustomer(partyId);
    } catch (e) {
      _cashLinkWarn('party_read_failed', e);
      return false;
    }
  }

  /// CASH-1: يرمي إن بقي على بيعٍ بلا عميل (أو على «عميل نقدي») [remaining]
  /// بمقدار وحدةٍ صغرى فأكثر. خطُّ الدفاع الأخير داخل المعاملة نفسها: يُسقط
  /// الإنشاءَ والتعديلَ كلَّه بلا أثر، من أيّ منادٍ (محلّيٍّ أو خادم).
  Future<void> requireCashSalePaidInFull(
    int? customerId,
    double remaining,
  ) async {
    if (!FinancialUtils.hasShortfall(remaining)) return;
    if (customerId != null && !await isCashCustomer(customerId)) return;
    throw Exception('$kCashCreditRejectCode — $kCashSaleFullPaymentText');
  }

  /// قرارُ المالك: بيعٌ مسدَّدٌ بالكامل بلا عميل ⇒ «عميل نقدي» النظاميّ.
  /// أيُّ تعذّرٍ في الربط ⇒ [customerId] كما هو ويُنبَّه مرّةً للجلسة. والاستثناءُ
  /// الوحيد: قرارا المحاسب ن-2/ن-3 — «عميل نقدي» المحدَّدُ صراحةً لا يُباع عليه
  /// بالآجل ولا بدفعٍ جزئيٍّ ولا يُرتجَع له آجلاً بأيّ طريق (رفضٌ برمز
  /// `customer_required_for_credit` كخطّ دفاعٍ أخير بعد حارس
  /// `SaleCreditPartyGuard`)، مفتاحُ الربط مشغَّلاً أو لا.
  Future<int?> walkInCustomerFor({
    required int? customerId,
    required String saleType,
    required bool isBooking,
    required double remaining,
  }) async {
    if (saleType != 'return' && !isBooking) {
      await requireCashSalePaidInFull(customerId, remaining);
      if (customerId != null) return customerId;
    }
    if (customerId != null) {
      // وكذلك المرتجعُ (ن-3): ما لم يُردَّ نقداً يُقيَّد لصالح العميل فيصير
      // رصيدُ «عميل نقدي» سالباً — فلا مرتجعَ آجلاً عليه.
      if (remaining > 0 &&
          !FinancialUtils.isSettlementDust(remaining) &&
          await isCashCustomer(customerId)) {
        throw Exception(
          '$kCashCreditRejectCode — يلزم اختيار عميل مسجَّل: لا بيع آجل ولا '
          'دفع جزئي ولا مرتجع آجل على «عميل نقدي».',
        );
      }
      return customerId;
    }
    // المرتجعُ النقديّ المسدَّد بالكامل (الردُّ = القيمة) بلا عميلٍ يُربط بـ«عميل
    // نقدي» كالبيع تماماً (ن-3) فيظهر في كشفه؛ أمّا الآجلُ أو ذو الباقي غيرِ
    // المصروف فيبقى بلا عميل (`remaining > 0.01`)، وعميلُه المسجَّلُ يبقى عليه.
    if (isBooking || remaining > 0.01) return null;
    try {
      if (SyncInterceptor.isClientMode) return null;
      final cache = _cashLinkCache;
      // قراءةٌ واحدةٌ: المفتاح + التحقق من المخزَّن.
      final row = await customSelect(
        'SELECT (SELECT value FROM settings WHERE key = ? LIMIT 1) AS flag, '
        '(SELECT 1 FROM parties WHERE id = ? AND system_role = ? '
        'AND deleted_at IS NULL AND is_active = ?) AS ok',
        variables: [
          const Variable<String>(kCashLinkWalkInSettingKey),
          Variable<int>(cache.id),
          const Variable<String>(kSystemRoleCashCustomer),
          const Variable<bool>(true),
        ],
        readsFrom: {parties, settings},
      ).getSingle();
      if (!_cashLinkOn(row.data['flag'] as String?)) return null;
      if (cache.id != null && row.data['ok'] != null) return cache.id;
      // تحميلٌ بارد (أوّل بيعٍ، أو فشل التحقق من المخزَّن).
      cache.id = null;
      final rows = await customSelect(
        'SELECT id FROM parties WHERE system_role = ? AND deleted_at IS NULL '
        'AND is_active = ? ORDER BY id LIMIT 2',
        variables: [
          const Variable<String>(kSystemRoleCashCustomer),
          const Variable<bool>(true),
        ],
        readsFrom: {parties},
      ).get();
      if (rows.isEmpty) {
        _cashLinkWarn('cash_party_missing', null);
        return null;
      }
      if (rows.length > 1) {
        _cashLinkWarn('cash_party_ambiguous', null);
        return null;
      }
      return cache.id = (rows.single.data['id'] as num).toInt();
    } catch (e) {
      _cashLinkWarn('cash_party_read_failed', e);
      return null;
    }
  }
}

/// يطابق `isCashLinkSettingOn` في `core/config/cash_link_gate.dart` (هذا الملفُّ
/// `part` فلا يستورد؛ يحرس التطابقَ اختبار).
bool _cashLinkOn(String? v) {
  final t = v?.trim().toLowerCase();
  return t != '0' && t != 'false';
}

extension SystemPartiesSchema on AppDatabase {
  Future<void> ensureSystemPartiesSchema() async {
    if (_isPostgres) {
      await customStatement(
        'ALTER TABLE parties ADD COLUMN IF NOT EXISTS system_role TEXT',
      );
    } else {
      final columns = await customSelect('PRAGMA table_info(parties)').get();
      if (!columns.any((c) => c.data['name'] == 'system_role')) {
        try {
          await customStatement(
            'ALTER TABLE parties ADD COLUMN system_role TEXT',
          );
        } catch (error) {
          if (!isIdempotentMigrationError(error.toString())) rethrow;
        }
      }
    }
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_parties_system_role '
      'ON parties(system_role) WHERE system_role IS NOT NULL',
    );
  }

  /// The id of the party holding [role] — `null` when none (client before
  /// its first pull, or a test database opened without startup).
  Future<int?> systemPartyId(String role) async {
    final row = await customSelect(
      'SELECT id FROM parties WHERE system_role = ? ORDER BY id LIMIT 1',
      variables: [Variable<String>(role)],
      readsFrom: {parties},
    ).getSingleOrNull();
    return (row?.data['id'] as num?)?.toInt();
  }

  /// The system role of [partyId] — `null` for an ordinary party.
  Future<String?> systemRoleOfParty(int? partyId) async {
    if (partyId == null) return null;
    final row = await customSelect(
      'SELECT system_role FROM parties WHERE id = ?',
      variables: [Variable<int>(partyId)],
      readsFrom: {parties},
    ).getSingleOrNull();
    return row?.data['system_role'] as String?;
  }

  Future<bool> isCashCustomer(int? partyId) async =>
      await systemRoleOfParty(partyId) == kSystemRoleCashCustomer;

  /// partyId → system role, for every system party (badges, pickers).
  Future<Map<int, String>> systemPartyRoles() async {
    final rows = await customSelect(
      'SELECT id, system_role FROM parties WHERE system_role IS NOT NULL',
      readsFrom: {parties},
    ).get();
    return {
      for (final r in rows)
        (r.data['id'] as num).toInt(): r.data['system_role'] as String,
    };
  }

  /// A system party's update keeps it active, undeleted and in its role —
  /// only the cosmetic fields (name, phone, address, …) follow the caller.
  Party lockSystemPartyFields(Party party, String role) => party.copyWith(
    isActive: true,
    deletedAt: const Value(null),
    isCustomer: role == kSystemRoleCashCustomer,
    isSupplier: role == kSystemRoleCashSupplier,
    isDeliveryCompany: false,
    // قرارُ المحاسب ن-2: حدُّ «عميل نقدي» الائتمانيّ صفرٌ دائماً (لا يُعدَّل).
    creditLimit: role == kSystemRoleCashCustomer ? 0 : party.creditLimit,
  );

  /// Throws when [partyId] is a system party (delete / deactivate guard).
  Future<void> assertPartyDeletable(int partyId) async {
    final role = await systemRoleOfParty(partyId);
    if (role == null) return;
    throw Exception(
      role == kSystemRoleCashCustomer
          ? 'لا يمكن حذف «عميل نقدي» — طرفٌ نظاميٌّ يعتمد عليه البيعُ النقدي.'
          : 'لا يمكن حذف «مورد نقدي» — طرفٌ نظاميٌّ يعتمد عليه الشراءُ النقدي.',
    );
  }

  /// «حفظ كعميل دائم» (J3): a real customer from a cash-customer sale — credit
  /// limit 0 (cash only until management sets one), linked to its AR
  /// sub-account by [insertParty], and appended to the END of [routeId]'s
  /// sequence (effective now) when given.
  ///
  /// Idempotent by [globalId] (the cloud field-customer document): a re-post
  /// returns the party already created. [routeCustomerGlobalId] keeps the
  /// cloud's `route_customers` identity so both sides converge on one row.
  Future<int> createPermanentCustomerFromCashSale({
    required String name,
    String? phone,
    String? address,
    int? routeId,
    String? globalId,
    String? routeCustomerGlobalId,
  }) {
    return transaction(() async {
      final trimmed = name.trim();
      if (trimmed.isEmpty) throw Exception('اسم العميل مطلوب.');
      if (globalId != null) {
        final existing = await _idOfGlobalId(globalId);
        if (existing != null) return existing;
      }
      String? clean(String? v) =>
          v == null || v.trim().isEmpty ? null : v.trim();
      final id = await insertParty(
        PartiesCompanion(
          name: Value(trimmed),
          phone: Value(clean(phone)),
          address: Value(clean(address)),
          isCustomer: const Value(true),
          isSupplier: const Value(false),
          creditLimit: const Value(0),
          balance: const Value(0),
          globalId: globalId == null ? const Value.absent() : Value(globalId),
        ),
      );
      if (routeId != null) {
        await assignCustomerToRoute(
          customerId: id,
          routeId: routeId,
          globalId: routeCustomerGlobalId,
        );
      }
      return id;
    });
  }

  /// Seeds (or adopts) the system cash customer and cash supplier. Idempotent;
  /// a failure on one role never blocks the other or the startup.
  Future<void> ensureSystemCashParties() async {
    for (final spec in _systemPartySpecs) {
      try {
        await _ensureSystemParty(spec);
      } catch (e) {
        debugPrint('[Startup] system party ${spec.role}: $e');
      }
    }
    invalidateCashLinkCache();
  }

  Future<void> _ensureSystemParty(_SystemPartySpec spec) async {
    final existing = await systemPartyId(spec.role);
    if (existing != null) {
      await _normalizeSystemParty(existing, spec);
      return;
    }
    final adopted =
        await _cashPartyCandidate(spec) ??
        await _idOfGlobalId(_systemPartyGlobalId(spec.role));
    final id =
        adopted ??
        await insertParty(
          PartiesCompanion(
            name: Value(spec.name),
            code: Value(await isPartyCodeInUse(spec.code) ? null : spec.code),
            isCustomer: Value(spec.isCustomer),
            isSupplier: Value(!spec.isCustomer),
            creditLimit: const Value(0),
            balance: const Value(0),
            isGlobal: const Value(true),
            globalId: Value(_systemPartyGlobalId(spec.role)),
          ),
        );
    final rolePlaceholder = _isPostgres ? r'$1' : '?';
    final idPlaceholder = _isPostgres ? r'$2' : '?';
    await customUpdate(
      'UPDATE parties SET system_role = $rolePlaceholder '
      'WHERE id = $idPlaceholder',
      variables: [Variable<String>(spec.role), Variable<int>(id)],
      updates: {parties},
    );
    await _normalizeSystemParty(id, spec);
  }

  /// Re-asserts the role flags of an existing system row (a sync or a manual
  /// edit may have deactivated it or flipped its type).
  Future<void> _normalizeSystemParty(int id, _SystemPartySpec spec) async {
    await (update(parties)..where(
          (p) =>
              p.id.equals(id) &
              (p.isActive.equals(false) |
                  p.deletedAt.isNotNull() |
                  p.isCustomer.equals(!spec.isCustomer) |
                  p.isSupplier.equals(spec.isCustomer)),
        ))
        .write(
          PartiesCompanion(
            isActive: const Value(true),
            deletedAt: const Value(null),
            isCustomer: Value(spec.isCustomer),
            isSupplier: Value(!spec.isCustomer),
          ),
        );
    // ن-2: الحدُّ الائتمانيّ لـ«عميل نقدي» صفرٌ دائماً (يُعاد تثبيتُه كلَّ إقلاع).
    if (spec.isCustomer) {
      await (update(parties)..where(
            (p) => p.id.equals(id) & p.creditLimit.equals(0).not(),
          ))
          .write(const PartiesCompanion(creditLimit: Value(0)));
    }
  }

  String _systemPartyGlobalId(String role) =>
      UuidV7.deriveSeedGlobalId(table: 'parties', seedKey: 'system:$role');

  Future<int?> _idOfGlobalId(String gid) async {
    final row = await (select(
      parties,
    )..where((p) => p.globalId.equals(gid))).getSingleOrNull();
    return row?.id;
  }

  /// An existing cash party to adopt — never a party that is both customer
  /// and supplier, nor a delivery company.
  Future<int?> _cashPartyCandidate(_SystemPartySpec spec) async {
    bool fits(Party p) =>
        p.deletedAt == null &&
        p.isDeliveryCompany != true &&
        (spec.isCustomer
            ? p.isCustomer && !p.isSupplier
            : p.isSupplier && !p.isCustomer);
    if (spec.isCustomer) {
      final configured = int.tryParse(
        await getSettingValue('pos_default_customer_id') ?? '',
      );
      if (configured != null) {
        final p = await (select(
          parties,
        )..where((x) => x.id.equals(configured))).getSingleOrNull();
        if (p != null && fits(p)) return p.id;
      }
    }
    final rows =
        await (select(parties)
              ..where((p) => p.name.isIn(spec.candidateNames))
              ..orderBy([(p) => OrderingTerm.asc(p.id)]))
            .get();
    for (final name in spec.candidateNames) {
      for (final p in rows) {
        if (p.name == name && fits(p)) return p.id;
      }
    }
    return null;
  }
}
