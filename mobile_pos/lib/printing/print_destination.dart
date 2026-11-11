import 'package:picpos_device/picpos_device.dart' show PaperWidth;

/// Where this phone prints a sale receipt.
enum PrintDestinationKind {
  /// The phone's own print / share sheet (PDF) — the behaviour before printers.
  pdf,

  /// A printer defined on the desktop system, printed by the desktop.
  desktop,

  /// A Bluetooth thermal printer paired with the phone.
  bluetooth,
}

class PrintDestination {
  const PrintDestination({
    this.kind = PrintDestinationKind.pdf,
    this.printerId,
    this.printerName,
    this.address,
    this.deviceName,
    this.paper = PaperWidth.mm80,
  });

  const PrintDestination.pdf() : this();

  /// [printerId] null = the default of this device's point of sale.
  const PrintDestination.desktop({int? printerId, String? printerName})
    : this(
        kind: PrintDestinationKind.desktop,
        printerId: printerId,
        printerName: printerName,
      );

  const PrintDestination.bluetooth({
    String? address,
    String? deviceName,
    PaperWidth paper = PaperWidth.mm80,
  }) : this(
         kind: PrintDestinationKind.bluetooth,
         address: address,
         deviceName: deviceName,
         paper: paper,
       );

  final PrintDestinationKind kind;
  final int? printerId;
  final String? printerName;

  /// Bluetooth MAC of the chosen paired printer.
  final String? address;
  final String? deviceName;
  final PaperWidth paper;

  bool get hasBluetoothPrinter => (address ?? '').isNotEmpty;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'printerId': printerId,
    'printerName': printerName,
    'address': address,
    'deviceName': deviceName,
    'paper': paper.name,
  };

  factory PrintDestination.fromJson(Map<String, Object?> json) {
    final kind = PrintDestinationKind.values.asNameMap()['${json['kind']}'];
    return PrintDestination(
      kind: kind ?? PrintDestinationKind.pdf,
      printerId: (json['printerId'] as num?)?.toInt(),
      printerName: json['printerName'] as String?,
      address: json['address'] as String?,
      deviceName: json['deviceName'] as String?,
      paper: PaperWidth.byName(json['paper'] as String?),
    );
  }
}
