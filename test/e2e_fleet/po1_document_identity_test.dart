// PO-1: a client device names its documents on the main by global id
// (../helpers/po1_document_identity.dart; also run on a PostgreSQL main by
// ../integration_pg/po1_purchase_order_pg_test.dart).
@Timeout(Duration(minutes: 8))
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/fleet_harness.dart';
import '../helpers/po1_document_identity.dart';

void main() {
  Fleet.bindEnvironment();
  po1DocumentIdentity();
}
