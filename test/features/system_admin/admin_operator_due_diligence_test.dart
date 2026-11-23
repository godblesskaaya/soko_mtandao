import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_operator_due_diligence.dart';

void main() {
  Map<String, dynamic> record() => {
    'relationship': 'authorized_manager',
    'authority_summary': 'Delegated by the owner',
    'beneficial_owners': [
      {
        'name': 'First owner',
        'entity_type': 'person',
        'control_description': '50%',
      },
      {
        'name': 'Second owner',
        'entity_type': 'company',
        'control_description': '50%',
      },
    ],
    'status': 'requires_review',
    'version': 7,
  };

  testWidgets('shows all declared owners and distinguishes the decision', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminOperatorDueDiligence(
              applicationId: 'application',
              load: (_) async => record(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Authorized manager'), findsOneWidget);
    expect(find.text('Delegated by the owner'), findsOneWidget);
    expect(find.text('First owner'), findsOneWidget);
    expect(find.text('Second owner'), findsOneWidget);
    expect(
      find.textContaining('separate from personal manager access'),
      findsOneWidget,
    );
  });

  testWidgets('approval requires evidence then submits displayed version', (
    tester,
  ) async {
    Map<String, dynamic>? sent;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminOperatorDueDiligence(
              applicationId: 'application',
              load: (_) async => record(),
              review: (params) async {
                sent = params;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Approve declaration'));
    await tester.tap(find.text('Approve declaration'));
    await tester.pump();
    expect(sent, isNull);
    expect(find.textContaining('Approval requires'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Verification method'),
      'Manual evidence review',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Evidence reference'),
      'case-123',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Internal review notes'),
      'Compared evidence',
    );
    await tester.ensureVisible(find.text('Approve declaration'));
    await tester.tap(find.text('Approve declaration'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(sent?['p_decision'], 'approved');
    expect(sent?['p_expected_version'], 7);
    expect(sent?['p_evidence_reference'], 'case-123');
  });

  testWidgets('rejection requires a message intended for the applicant', (
    tester,
  ) async {
    var submitted = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminOperatorDueDiligence(
              applicationId: 'application',
              load: (_) async => record(),
              review: (_) async {
                submitted = true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reject declaration'));
    await tester.tap(find.text('Reject declaration'));
    await tester.pump();
    expect(submitted, isFalse);
    expect(find.textContaining('Enter a message'), findsOneWidget);
  });
}
