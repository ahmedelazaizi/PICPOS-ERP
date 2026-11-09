import 'ready_template_deployment.dart' show ReadyTemplateUpgrade;

// بصمات أصول HEAD 5258cc89 قبل إصلاح مكتبة القوالب.
const kReadyLibraryFoundationUpgrades = <ReadyTemplateUpgrade>[
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_commercial@2026-11-09b',
    seedName: "فاتورة A4 تجارية",
    type: "a4",
    category: "receipt",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_commercial.json",
    currentFingerprint:
        'daf8e780900bb2e40f6869d177705a24979e80df9c05dc3c815d021925658a9a',
    legacyFingerprints: {
      'fb318328a84516ab2f6bbad139c848ad4bdbc469900487f4b18a7752ac9e550b',
    },
    copyName: "فاتورة A4 تجارية — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_customer_statement@2026-11-09',
    seedName: "كشف حساب عميل — A4",
    type: "statement",
    category: "party_statement",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_customer_statement.json",
    currentFingerprint:
        'c3cc2fcfa51c6e00735d92e1eb575b4280f422170f817175de05755d9c15f481',
    legacyFingerprints: {
      '2bcf4bb821d46929c5430d7cf1259e5cfc6b580d478da21d1b0fde9c3b23f09c',
    },
    copyName: "كشف حساب عميل — A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_professional@2026-11-09b',
    seedName: "فاتورة A4 احترافية",
    type: "a4",
    category: "receipt",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_professional.json",
    currentFingerprint:
        '1bf1a87aa3eb7e092355f5397c0e75a42ecb411485c8a08f35d0764524d5a4be',
    legacyFingerprints: {
      'a2f10e29ceefd8df13abd5af48dd407a3e69b2241c7bb681fe1349e3236ce0c7',
    },
    copyName: "فاتورة A4 احترافية — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_purchase@2026-11-09',
    seedName: "فاتورة مشتريات A4",
    type: "a4",
    category: "purchase",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_purchase.json",
    currentFingerprint:
        '9f1c6a9a700d6fa1352605e69f4837bc64de2e9895675001e8be88cd0c3b1441',
    legacyFingerprints: {
      '2063c9a50ee6463bd004d1378019e73adec5fd7f401c2f4b5e54a975ef556d5e',
    },
    copyName: "فاتورة مشتريات A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_purchase_invoice@2026-11-09',
    seedName: "فاتورة مشتريات — A4",
    type: "a4",
    category: "purchase",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_purchase_invoice.json",
    currentFingerprint:
        '67461b7bffe83397cc38fcff6cb1253d9be3c740f79b1042f1ac833a64becac3',
    legacyFingerprints: {
      '4ae448d6750ab2ace75b3be1f1b7c0fae08a82134012cda9bb18cb624e081214',
    },
    copyName: "فاتورة مشتريات — A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_purchase_return@2026-11-09',
    seedName: "مرتجع مشتريات — A4",
    type: "a4",
    category: "purchase",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_purchase_return.json",
    currentFingerprint:
        '62c8884203cd87905588e3d86b6e21077a568382ca0554678b1a2d49e5a5845b',
    legacyFingerprints: {
      '829157224184fa50aafeb5819216ed5e7bfb355b9874bd373c3e45f773566820',
    },
    copyName: "مرتجع مشتريات — A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_report_generic@2026-11-09',
    seedName: "نموذج تقرير عام — A4",
    type: "report",
    category: "report",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_report_generic.json",
    currentFingerprint:
        '871aae508842d75ab2dd9ea03890a33501b3c02dd686cdc7f3c65ebd931844e3',
    legacyFingerprints: {
      '464803ee00e422f7e563a89ff9db2ae4597bb58e5bae895e6ffabd863cf4dcd9',
    },
    copyName: "نموذج تقرير عام — A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_sales_return@2026-11-09',
    seedName: "مرتجع مبيعات — A4",
    type: "a4",
    category: "sales_return",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_sales_return.json",
    currentFingerprint:
        'e6e71daa6568bca1436b5c47ef98815b6472f7c1d5befa83d115e520becd88f8',
    legacyFingerprints: {
      '69f176cd59844903732119581bb216241ec97182eeb88084720217a2bcc73c81',
    },
    copyName: "مرتجع مبيعات — A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_sales_tax_invoice@2026-11-09',
    seedName: "فاتورة مبيعات ضريبية — A4",
    type: "a4",
    category: "invoice",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_sales_tax_invoice.json",
    currentFingerprint:
        'a90ab94b5092fb034dde3bcb5c380ba4eeb7e2ada63bf8e2ae0bbeb314a75baa',
    legacyFingerprints: {
      '2a26ed628559c3515935ebd441cdc0a9d26c372470e964d0c3cd6c949c7bc7f8',
    },
    copyName: "فاتورة مبيعات ضريبية — A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a4_supplier_statement@2026-11-09',
    seedName: "كشف حساب مورد — A4",
    type: "statement",
    category: "party_statement",
    paperWidth: 210.0,
    legacyPaperHeight: 297,
    assetFile: "a4_supplier_statement.json",
    currentFingerprint:
        '1b2a68e0eb10fb318880023d2fb923ad7311b2226c2d2a675bd3cf832e7f59fe',
    legacyFingerprints: {
      'b7dd6681c708befc2ff22186d645baa18260d956a1ca7a258ec67b0d9eeabab7',
    },
    copyName: "كشف حساب مورد — A4 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a5_purchase_invoice@2026-11-09',
    seedName: "فاتورة مشتريات — A5",
    type: "a4",
    category: "purchase",
    paperWidth: 148.0,
    legacyPaperHeight: 210,
    assetFile: "a5_purchase_invoice.json",
    currentFingerprint:
        'd58ccfb7a4600e43556d5f032c139b014ec33f1fa1e073faa1117b23dbd5ebdb',
    legacyFingerprints: {
      '476beecfb03982ef90e3d0c561226ef0bc94f201de39b8920af1ac360bbf15f2',
    },
    copyName: "فاتورة مشتريات — A5 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a5_sales_return@2026-11-09',
    seedName: "مرتجع مبيعات — A5",
    type: "a4",
    category: "sales_return",
    paperWidth: 148.0,
    legacyPaperHeight: 210,
    assetFile: "a5_sales_return.json",
    currentFingerprint:
        '644de8592b789498511072376c8fc5f7c2affb5a6c24cddf6b547f821ee9c0c3',
    legacyFingerprints: {
      'a9a85e365585902757a7671c12a6fab11d1a6d1cf0e24132e32790d507295c82',
    },
    copyName: "مرتجع مبيعات — A5 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_a5_sales_tax_invoice@2026-11-09',
    seedName: "فاتورة مبيعات ضريبية — A5",
    type: "a4",
    category: "invoice",
    paperWidth: 148.0,
    legacyPaperHeight: 210,
    assetFile: "a5_sales_tax_invoice.json",
    currentFingerprint:
        'b9b95d757fb4c65bc5dd291450611467c9eba8ed209c2b69d927cbe49b87b0e8',
    legacyFingerprints: {
      '70c3dd13fe4663fd7ca1e7cfb2f9ebe6f5d0f8e45f943c052f457bd97c39788d',
    },
    copyName: "فاتورة مبيعات ضريبية — A5 — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_kitchen_professional@2026-11-09',
    seedName: "طلب مطبخ احترافي",
    type: "kitchen",
    category: "receipt",
    paperWidth: 80.0,
    assetFile: "kitchen_professional.json",
    currentFingerprint:
        '5c7d6620444c51347873b9f96bc8f0eaea73a7d224c6480f691ae64165db453a',
    legacyFingerprints: {
      '4f2edd8be272879e7498ab0c48d0363e04b42364159d9d644bc01e43fd5171b0',
    },
    copyName: "طلب مطبخ احترافي — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal58_kitchen@2026-11-09',
    seedName: "طلب مطبخ حراري — 58mm",
    type: "kitchen",
    category: "kitchen",
    paperWidth: 58.0,
    assetFile: "thermal58_kitchen.json",
    currentFingerprint:
        '4b07f335ad18c0918223d7acb7b86f7b79663da158d66564d627493e3f45661a',
    legacyFingerprints: {
      '1817758d62c1f1097a8d4d504369537a403ea35741397a15b7d21146d53cba96',
    },
    copyName: "طلب مطبخ حراري — 58mm — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal58_purchase_invoice@2026-11-09',
    seedName: "فاتورة مشتريات حرارية — 58mm",
    type: "thermal",
    category: "purchase",
    paperWidth: 58.0,
    assetFile: "thermal58_purchase_invoice.json",
    currentFingerprint:
        'cfd27ea067ed45aece0be0811445f7ecfd07c53f120f29517cba2635b7c15a17',
    legacyFingerprints: {
      '199d2db43ac8a570e1c5914e96375bcdb505fb86614a702bbdd6457c9a9ba1f9',
    },
    copyName: "فاتورة مشتريات حرارية — 58mm — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal58_quick_sale@2026-11-09',
    seedName: "بيع سريع حراري — 58mm",
    type: "thermal",
    category: "receipt",
    paperWidth: 58.0,
    assetFile: "thermal58_quick_sale.json",
    currentFingerprint:
        'bf2b20c20177a56bbc597269087fbff61d8efaa07a26529c9cdb23327c685471',
    legacyFingerprints: {
      '9643240916406675e96c10c2df997040491319654fb0198021de4e5782d88c61',
    },
    copyName: "بيع سريع حراري — 58mm — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal58_sales_return@2026-11-09',
    seedName: "مرتجع مبيعات حراري — 58mm",
    type: "thermal",
    category: "sales_return",
    paperWidth: 58.0,
    assetFile: "thermal58_sales_return.json",
    currentFingerprint:
        'c825b792e7f1a11a8cc87b1c8700e94d843dfed4e123e56085e239e8a0d989c7',
    legacyFingerprints: {
      '36e5b78533b57236e51aa2fd7856322f9404405d12fd9a50c254d3c196929b59',
    },
    copyName: "مرتجع مبيعات حراري — 58mm — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal58_shift_closing@2026-11-09',
    seedName: "إغلاق الوردية حراري — 58mm",
    type: "shift_closing",
    category: "shift_closing",
    paperWidth: 58.0,
    assetFile: "thermal58_shift_closing.json",
    currentFingerprint:
        'de6bdf1520d51b2e3d60efafb1edfb496b75a4b483430155aeeb5be675d89971',
    legacyFingerprints: {
      '6a05d6a6650b5ba2fbbafd4a9d9bff02649d582df87c01d55d328e1c8d875f72',
    },
    copyName: "إغلاق الوردية حراري — 58mm — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal80_quick_sale@2026-11-09',
    seedName: "بيع سريع حراري — 80mm",
    type: "thermal",
    category: "receipt",
    paperWidth: 80.0,
    assetFile: "thermal80_quick_sale.json",
    currentFingerprint:
        '86d45ba86a31532c4baf417c6b636131a608b4012c0258a073149b5687ea81e3',
    legacyFingerprints: {
      '4229a88c04d20924012e6597ceb38ff0acd935786f990fa321bf6c77883dd9db',
    },
    copyName: "بيع سريع حراري — 80mm — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal80_sales_return@2026-11-09',
    seedName: "مرتجع مبيعات حراري — 80mm",
    type: "thermal",
    category: "sales_return",
    paperWidth: 80.0,
    assetFile: "thermal80_sales_return.json",
    currentFingerprint:
        'f8c4d0c13d68d11f5e700ec8b8c66a67c44f24bd2293328572e32984fd7b9f56',
    legacyFingerprints: {
      '86bdb0e897553b84c318527d11cf86a2d8ef41ea43a1e4f26447a47bbd7e88f6',
    },
    copyName: "مرتجع مبيعات حراري — 80mm — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal_classic@2026-11-09',
    seedName: "فاتورة حرارية كلاسيكية",
    type: "thermal",
    category: "receipt",
    paperWidth: 80.0,
    assetFile: "thermal_classic.json",
    currentFingerprint:
        'd42cc024bacaaad199d07d82546e29d8fd2385622122b9926dbc80e2a1b46030',
    legacyFingerprints: {
      'df8ae89463e53b47be2cab02d6ee48103f41cd321632e197dd089bf9c2e8bab7',
    },
    copyName: "فاتورة حرارية كلاسيكية — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal_comprehensive@2026-11-09',
    seedName: "فاتورة حرارية شاملة",
    type: "thermal",
    category: "receipt",
    paperWidth: 80.0,
    assetFile: "thermal_comprehensive.json",
    currentFingerprint:
        '61fc8a07cae4636a97fa379b96e35327a0338b07be660ca9a934b24a765c937a',
    legacyFingerprints: {
      'fade935d1a2b1d80a89b7b839e22713f6d3dfec9b8c4f1d7825538fc9c48442a',
    },
    copyName: "فاتورة حرارية شاملة — المكتبة المحدثة",
    replaceMetadata: true,
  ),
  ReadyTemplateUpgrade(
    key: 'upgrade:library_foundations_thermal_modern@2026-11-09',
    seedName: "فاتورة حرارية عصرية",
    type: "thermal",
    category: "receipt",
    paperWidth: 80.0,
    assetFile: "thermal_modern.json",
    currentFingerprint:
        '00db3573b10fe305a8198f66e28c9fb58e5657ca3abd04d1f5a868b77597580e',
    legacyFingerprints: {
      'c680fed84dec26b0c3e039401da6d961bae14fdb5e1b4617c489993d9a5bf4f3',
    },
    copyName: "فاتورة حرارية عصرية — المكتبة المحدثة",
    replaceMetadata: true,
  ),
];
