import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_manager_access_screen.dart';

void main() {
  Map<String, dynamic> applicant({String kyc = 'submitted'}) => {
    'user_id': 'user-123',
    'legal_name': 'Example Manager',
    'status': 'submitted',
    'kyc_status': kyc,
    'version': 4,
  };

  testWidgets('does not offer manager approval before KYC is approved', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SystemAdminManagerAccessScreen(
          load: (_, __) async => [applicant()],
          review: (_) async => fail('Approval must be disabled'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Approve access'),
    );
    expect(button.onPressed, isNull);
    expect(
      find.text('Approve KYC before granting manager access.'),
      findsOneWidget,
    );
    expect(find.text('Review KYC'), findsOneWidget);
  });

  testWidgets('passes the reviewed version when approving personal access', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    await tester.pumpWidget(
      MaterialApp(
        home: SystemAdminManagerAccessScreen(
          load: (_, __) async => [applicant(kyc: 'approved')],
          review: (params) async {
            submitted = params;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Approve access'));
    await tester.tap(find.text('Approve access'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('does not approve or create a hotel'),
      findsOneWidget,
    );
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(submitted?['p_user_id'], 'user-123');
    expect(submitted?['p_status'], 'approved');
    expect(submitted?['p_expected_version'], 4);
  });

  testWidgets('rejecting access requires a reason for the applicant', (
    tester,
  ) async {
    var called = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SystemAdminManagerAccessScreen(
          load: (_, __) async => [applicant()],
          review: (_) async {
            called = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reject access'));
    await tester.tap(find.text('Reject access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(called, isFalse);
    expect(
      find.textContaining('A reason for the applicant is required'),
      findsOneWidget,
    );
  });
}
