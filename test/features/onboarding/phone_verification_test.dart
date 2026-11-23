import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soko_mtandao/core/services/phone_verification_service.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/phone_verification_screen.dart';

class FakePhoneService implements PhoneVerificationService {
  FakePhoneService({this.autofill = true});
  final bool autofill;
  @override
  bool get available => true;
  int confirmations = 0;
  final suggestions = StreamController<String>.broadcast();
  @override
  String get description => "Test channel";
  @override
  String get successMessage => "Test verification does not verify your phone";
  @override
  Stream<String> get codeSuggestions => suggestions.stream;
  @override
  void dispose() {
    suggestions.close();
  }

  @override
  Future<Map<String, dynamic>> start(String phone) async {
    if (autofill) suggestions.add('123456');
    return {'challenge_id': 'test-challenge'};
  }

  @override
  Future<Map<String, dynamic>> resend(String challengeId) async => {
    'challenge_id': challengeId,
  };
  @override
  Future<String> verify(String challengeId, String code) async {
    confirmations++;
    return 'verified';
  }
}

void main() {
  test('mock access requires an explicit debug flag and loopback endpoint', () {
    expect(
      MockPhoneVerificationChannel.isSafeMockTarget(
        'http://127.0.0.1:54321',
        enabled: true,
        debug: true,
      ),
      isTrue,
    );
    expect(
      MockPhoneVerificationChannel.isSafeMockTarget(
        'https://project.supabase.co',
        enabled: true,
        debug: true,
      ),
      isFalse,
    );
    expect(
      MockPhoneVerificationChannel.isSafeMockTarget(
        'http://localhost:54321',
        enabled: true,
        debug: false,
      ),
      isFalse,
    );
    expect(
      MockPhoneVerificationChannel.isSafeMockTarget(
        'http://localhost:54321',
        enabled: false,
        debug: true,
      ),
      isFalse,
    );
  });
  testWidgets(
    'test code is filled without confirming or claiming real verification',
    (tester) async {
      final service = FakePhoneService();
      await tester.pumpWidget(
        MaterialApp(home: PhoneVerificationScreen(service: service)),
      );
      await tester.enterText(find.byType(TextField).first, '+255700000000');
      await tester.tap(find.text('Get code'));
      await tester.pumpAndSettle();
      expect(find.text('123456'), findsOneWidget);
      expect(service.confirmations, 0);
      await tester.ensureVisible(find.text('Confirm code'));
      await tester.tap(find.text('Confirm code'));
      await tester.pumpAndSettle();
      expect(service.confirmations, 1);
      expect(find.textContaining('does not verify your phone'), findsOneWidget);
    },
  );
  testWidgets('a channel without autofill accepts a manually entered code', (
    tester,
  ) async {
    final service = FakePhoneService(autofill: false);
    await tester.pumpWidget(
      MaterialApp(home: PhoneVerificationScreen(service: service)),
    );
    await tester.enterText(find.byType(TextField).first, '+255700000000');
    await tester.tap(find.text('Get code'));
    await tester.pumpAndSettle();
    expect(find.text('123456'), findsNothing);
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.ensureVisible(find.text('Confirm code'));
    await tester.tap(find.text('Confirm code'));
    await tester.pumpAndSettle();
    expect(service.confirmations, 1);
  });
}
