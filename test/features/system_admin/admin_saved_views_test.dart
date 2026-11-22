import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_saved_views.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saved views round trip and stay scoped to user and queue', () async {
    const first = AdminSavedViews(userId: 'admin-a', queue: 'disputes');
    const otherUser = AdminSavedViews(userId: 'admin-b', queue: 'disputes');
    const otherQueue = AdminSavedViews(userId: 'admin-a', queue: 'kyc');
    await first.write([
      AdminSavedView(
        name: 'Urgent',
        search: 'ticket-1',
        status: 'submitted',
        sort: 'due',
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 31),
      ),
    ]);
    final loaded = await first.load();
    expect(loaded, hasLength(1));
    expect(loaded.single.name, 'Urgent');
    expect(loaded.single.search, 'ticket-1');
    expect(loaded.single.status, 'submitted');
    expect(loaded.single.sort, 'due');
    expect(loaded.single.startDate, DateTime(2026, 1, 1));
    expect(loaded.single.endDate, DateTime(2026, 1, 31));
    expect(await otherUser.load(), isEmpty);
    expect(await otherQueue.load(), isEmpty);
    await first.write([]);
    expect(await first.load(), isEmpty);
  });

  test('ignores corrupted and incomplete saved view data', () async {
    SharedPreferences.setMockInitialValues({
      'admin.saved_views.v1.admin-a.disputes':
          '[{"name":"Broken","search":"x","status":"open","sort":"recent","startDate":"invalid","endDate":"2026-01-01"}]',
    });
    const store = AdminSavedViews(userId: 'admin-a', queue: 'disputes');
    expect(await store.load(), isEmpty);
  });
}
