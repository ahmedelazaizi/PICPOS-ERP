class PartyNameMatch {
  const PartyNameMatch({
    required this.id,
    required this.name,
    required this.isCustomer,
    required this.isSupplier,
    required this.accountCode,
    required this.balance,
    required this.phone,
  });

  final int id;
  final String name;
  final bool isCustomer;
  final bool isSupplier;
  final String? accountCode;
  final double balance;
  final String? phone;
}
