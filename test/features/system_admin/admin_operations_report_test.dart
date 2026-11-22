import 'package:flutter_test/flutter_test.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_operations_report_screen.dart';

void main() {
  Map<String, dynamic> report() => {
    'generated_at': '2026-11-22T12:00:00Z',
    'kyc': 3,
    'applications': 2,
    'payouts': 1,
    'disputes': 4,
    'freezes': 5,
    'refund_breaches': 6,
    'investigations': 7,
  };

  test('exports the snapshot time and all workload counts as CSV', () {
    final csv = adminOperationsReportCsv(report());
    expect(csv, contains('Generated at UTC,2026-11-22T12:00:00.000Z\r\n'));
    expect(csv, contains('KYC awaiting review,3\r\n'));
    expect(csv, contains('Open disputes,4\r\n'));
    expect(csv, contains('Refund SLA breaches,6\r\n'));
    expect(csv.split('\r\n').where((line) => line.isNotEmpty), hasLength(9));
  });

  test('rejects invalid or spreadsheet-formula count values', () {
    final input = report()..['kyc'] = '=1+1';
    expect(() => adminOperationsReportCsv(input), throwsFormatException);
    input['kyc'] = -1;
    expect(() => adminOperationsReportCsv(input), throwsFormatException);
  });
}
