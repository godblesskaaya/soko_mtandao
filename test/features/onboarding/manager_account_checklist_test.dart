import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_profile_edit_screen.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/manager_account_onboarding_screen.dart';

void main() {
  test(
    'phone is optional during manager setup but validated when supplied',
    () {
      expect(validateOptionalManagerPhone(''), isNull);
      expect(validateOptionalManagerPhone('  +255700000000  '), isNull);
      expect(validateOptionalManagerPhone('invalid'), isNotNull);
    },
  );
  Widget checklist({
    bool loading = false,
    bool loadFailed = false,
    bool profileComplete = true,
    String identityStatus = 'submitted',
    String applicationStatus = 'not submitted',
    String? rejectionNotes,
    VoidCallback? onSubmit,
    VoidCallback? onCustomer,
    VoidCallback? onRefresh,
    VoidCallback? onWorkspace,
  }) => MaterialApp(
    home: Scaffold(
      body: ManagerAccountChecklist(
        loading: loading,
        loadFailed: loadFailed,
        submitting: false,
        profileComplete: profileComplete,
        identityStatus: identityStatus,
        applicationStatus: applicationStatus,
        rejectionNotes: rejectionNotes,
        onRefresh: onRefresh ?? () {},
        onProfile: () {},
        onIdentity: () {},
        onPhone: () {},
        onSubmit: onSubmit ?? () {},
        onWorkspace: onWorkspace ?? () {},
        onCustomer: onCustomer ?? () {},
      ),
    ),
  );

  testWidgets(
    'personal identity submission enables a request without a hotel',
    (tester) async {
      var requested = false;
      await tester.pumpWidget(checklist(onSubmit: () => requested = true));
      await tester.ensureVisible(find.text('Request manager access'));
      await tester.tap(find.text('Request manager access'));
      expect(requested, isTrue);
      expect(
        find.textContaining('add a hotel after access is approved'),
        findsOneWidget,
      );
    },
  );

  testWidgets('pending request retains customer access and cannot resubmit', (
    tester,
  ) async {
    var customer = false;
    await tester.pumpWidget(
      checklist(
        applicationStatus: 'under_review',
        onCustomer: () => customer = true,
      ),
    );
    await tester.ensureVisible(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Customer'));
    expect(customer, isTrue);
    expect(
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('Request manager access'),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('failed status load permits retry and customer access', (
    tester,
  ) async {
    var retried = false;
    var customer = false;
    await tester.pumpWidget(
      checklist(
        loadFailed: true,
        onRefresh: () => retried = true,
        onCustomer: () => customer = true,
      ),
    );
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
    await tester.ensureVisible(find.text('Continue as Customer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Customer'));
    expect(customer, isTrue);
  });

  testWidgets('rejection feedback is visible only for rejected requests', (
    tester,
  ) async {
    await tester.pumpWidget(
      checklist(
        applicationStatus: 'rejected',
        rejectionNotes: 'Please clarify your identity',
      ),
    );
    expect(
      find.text('Review feedback: Please clarify your identity'),
      findsOneWidget,
    );
    await tester.pumpWidget(
      checklist(
        applicationStatus: 'under_review',
        rejectionNotes: 'Internal note',
      ),
    );
    expect(find.textContaining('Internal note'), findsNothing);
  });
}
