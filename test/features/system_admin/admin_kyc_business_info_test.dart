import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_kyc_business_info.dart';

void main() {
  testWidgets(
    'shows applicant-provided business and beneficial owner details',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminKycBusinessInfo(
                row: {
                  'business_type': 'Company',
                  'business_registration_number': 'REG-123',
                  'tax_identification_number': 'TIN-456',
                  'beneficial_owner_name': 'Example Owner',
                  'beneficial_owner_national_id': 'ID-789',
                  'compliance_contact_phone': '+255700000000',
                  'compliance_contact_email': 'contact@example.test',
                  'payout_terms_accepted_at': '2026-01-01',
                  'payout_terms_version': 'version-1',
                },
              ),
            ),
          ),
        ),
      );

      for (final value in [
        'Company',
        'REG-123',
        'TIN-456',
        'Example Owner',
        'ID-789',
        '+255700000000',
        'contact@example.test',
        '2026-01-01',
        'version-1',
      ]) {
        expect(find.text(value), findsOneWidget, reason: value);
      }
      expect(
        find.textContaining('Information supplied by the applicant'),
        findsOneWidget,
      );
    },
  );

  testWidgets('distinguishes missing information from verified information', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminKycBusinessInfo(row: {'business_type': '  '}),
          ),
        ),
      ),
    );

    expect(find.text('Not provided'), findsNWidgets(9));
    expect(find.text('Verified'), findsNothing);
  });
}
