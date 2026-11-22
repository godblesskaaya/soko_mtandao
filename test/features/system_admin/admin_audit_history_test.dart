import 'package:flutter_test/flutter_test.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_audit_history_screen.dart';

void main() {
  test('does not present client events as trusted', () {
    expect(
      adminAuditOriginLabel('client_reported_login_success'),
      contains('unverified'),
    );
  });

  test('does not assert provenance of other historical events', () {
    expect(adminAuditOriginLabel('kyc_status_changed'), 'Origin not verified');
  });
}
