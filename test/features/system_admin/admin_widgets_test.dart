import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';

void main() {
  testWidgets('admin drawer opens payout accounts from an admin page', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/system-admin/home',
      routes: [
        GoRoute(
          path: '/system-admin/home',
          builder: (context, state) =>
              const AdminPage(title: 'Home', child: Text('Dashboard content')),
        ),
        GoRoute(
          path: '/system-admin/payout-accounts',
          builder: (context, state) =>
              const Scaffold(body: Text('Payout queue destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payout accounts'));
    await tester.pumpAndSettle();

    expect(find.text('Payout queue destination'), findsOneWidget);
  });

  testWidgets('failed load offers a working retry action', (tester) async {
    final pending = Completer<String>();
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminLoadView<String>(
            future: pending.future,
            onRetry: () => retried = true,
            builder: (context, data) => Text(data),
          ),
        ),
      ),
    );
    pending.completeError(Exception('Request failed'));
    await tester.pump();
    await tester.tap(find.text('Retry'));

    expect(retried, isTrue);
  });

  testWidgets(
    'a failed section does not hide an independently loaded section',
    (tester) async {
      final failed = Completer<String>();
      final succeeded = Completer<String>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: AdminLoadView<String>(
                    future: failed.future,
                    builder: (context, data) => Text(data),
                  ),
                ),
                Expanded(
                  child: AdminLoadView<String>(
                    future: succeeded.future,
                    builder: (context, data) => Text(data),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      failed.completeError(Exception('Unavailable'));
      succeeded.complete('Refunds available');
      await tester.pump();

      expect(find.text('Refunds available'), findsOneWidget);
      expect(find.textContaining('Unavailable'), findsOneWidget);
    },
  );
}
