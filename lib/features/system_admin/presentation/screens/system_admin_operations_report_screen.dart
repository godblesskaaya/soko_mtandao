import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _metrics = <(String, String)>[
  ('kyc', 'KYC awaiting review'),
  ('applications', 'Pending manager applications'),
  ('payouts', 'Pending payout accounts'),
  ('disputes', 'Open disputes'),
  ('freezes', 'Active account freezes'),
  ('refund_breaches', 'Refund SLA breaches'),
  ('investigations', 'Flagged investigation events'),
];

/// Returns a CSV snapshot suitable for pasting into a spreadsheet or text file.
/// Values are restricted to server-returned numbers and a timestamp.
String adminOperationsReportCsv(Map<String, dynamic> report) {
  final stamp =
      DateTime.tryParse(
        report['generated_at']?.toString() ?? '',
      )?.toUtc().toIso8601String() ??
      '';
  final lines = <String>['Generated at UTC,$stamp', 'Metric,Count'];
  for (final metric in _metrics) {
    final count = report[metric.$1];
    if (count is! num || count < 0 || count != count.roundToDouble()) {
      throw const FormatException('Invalid report count');
    }
    lines.add('${metric.$2},${count.toInt()}');
  }
  return '${lines.join('\r\n')}\r\n';
}

class SystemAdminOperationsReportScreen extends StatefulWidget {
  const SystemAdminOperationsReportScreen({super.key});

  @override
  State<SystemAdminOperationsReportScreen> createState() =>
      _SystemAdminOperationsReportScreenState();
}

class _SystemAdminOperationsReportScreenState
    extends State<SystemAdminOperationsReportScreen> {
  late Future<Map<String, dynamic>> _future = _load();
  bool _copying = false;

  Future<Map<String, dynamic>> _load() async {
    final report = await Supabase.instance.client.rpc(
      'admin_operations_report',
    );
    return Map<String, dynamic>.from(report as Map);
  }

  void _refresh() => setState(() => _future = _load());

  Future<void> _copy(Map<String, dynamic> report) async {
    if (_copying) return;
    setState(() => _copying = true);
    try {
      await Clipboard.setData(
        ClipboardData(text: adminOperationsReportCsv(report)),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'CSV copied. Paste it into a spreadsheet or text file.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not copy CSV on this device.')),
      );
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Operations report',
    actions: [
      IconButton(
        tooltip: 'Refresh report',
        onPressed: _refresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: AdminLoadView<Map<String, dynamic>>(
      future: _future,
      onRetry: _refresh,
      builder: (context, report) {
        final generatedAt = DateTime.tryParse(
          report['generated_at']?.toString() ?? '',
        )?.toLocal();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.canPop()
                    ? context.pop()
                    : context.go('/system-admin/home'),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Dashboard'),
              ),
            ),
            Text(
              'Current workload',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text('Snapshot generated: ${generatedAt ?? 'unknown'}'),
            const SizedBox(height: 8),
            const Text(
              'Counts use the same definitions as the dashboard. Investigation events include historical flagged events.',
            ),
            const SizedBox(height: 12),
            ..._metrics.map(
              (metric) => Card(
                child: ListTile(
                  title: Text(metric.$2),
                  trailing: Text(
                    '${report[metric.$1] ?? '—'}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _copying ? null : () => _copy(report),
                icon: const Icon(Icons.copy_outlined),
                label: const Text('Copy CSV'),
              ),
            ),
            const Text(
              'Paste the copied CSV into a spreadsheet or save it as a .csv file.',
            ),
          ],
        );
      },
    ),
  );
}
