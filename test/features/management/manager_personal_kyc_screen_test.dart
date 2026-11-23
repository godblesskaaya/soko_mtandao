import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_kyc_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: 'https://example.invalid', anonKey: 'test');
  });

  testWidgets(
    'personal identity form omits property and business requirements',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: ManagerKycScreen(personalOnly: true)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Personal identity'), findsOneWidget);
      expect(find.text('Legal Name'), findsOneWidget);
      expect(find.text('National ID / NIDA'), findsOneWidget);
      expect(find.text('Phone number (optional)'), findsOneWidget);
      expect(find.text('Business & Payout Compliance'), findsNothing);
      expect(find.text('Beneficial Owner Full Name'), findsNothing);
    },
  );
}
