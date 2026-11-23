import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soko_mtandao/features/management/data/kyc_submission_recovery.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recovers only opaque identifiers for the same account', () async {
    SharedPreferences.setMockInitialValues({});
    final store = KycSubmissionRecovery(await SharedPreferences.getInstance());
    const pending = PendingKycSubmission(
      requestId: '00000000-0000-4000-8000-000000000001',
      objectPath: 'user-a/00000000-0000-4000-8000-000000000002.jpg',
    );
    await store.save('user-a', pending);
    expect(store.read('user-a')?.requestId, pending.requestId);
    expect(store.read('user-a')?.objectPath, pending.objectPath);
    expect(store.read('user-b'), isNull);
    await store.clear('user-a');
    expect(store.read('user-a'), isNull);
  });

  test('refuses corrupted and other-account recovery paths', () {
    expect(PendingKycSubmission.decode('not-json', 'user-a'), isNull);
    expect(
      PendingKycSubmission.decode(
        '{"request_id":"00000000-0000-4000-8000-000000000001",'
            '"object_path":"user-b/private.jpg"}',
        'user-a',
      ),
      isNull,
    );
  });

  test('separates personal and business submission recovery', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final personal = KycSubmissionRecovery(prefs, scope: 'personal');
    final business = KycSubmissionRecovery(prefs, scope: 'business');
    await personal.save(
      'user-a',
      const PendingKycSubmission(
        requestId: '00000000-0000-4000-8000-000000000001',
        objectPath: null,
      ),
    );
    expect(personal.read('user-a'), isNotNull);
    expect(business.read('user-a'), isNull);
  });

  test(
    'allows recovery of an existing-document submission without an upload',
    () {
      const pending = PendingKycSubmission(
        requestId: '00000000-0000-4000-8000-000000000001',
        objectPath: null,
      );
      final restored = PendingKycSubmission.decode(pending.encode(), 'user-a');
      expect(restored?.requestId, pending.requestId);
      expect(restored?.objectPath, isNull);
    },
  );
}
