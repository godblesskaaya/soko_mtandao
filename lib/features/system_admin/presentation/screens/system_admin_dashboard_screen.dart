import 'package:flutter/material.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:soko_mtandao/router/route_names.dart';
import 'package:soko_mtandao/widgets/persona_switcher_button.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SystemAdminDashboardScreen extends StatefulWidget {
  const SystemAdminDashboardScreen({super.key});

  @override
  State<SystemAdminDashboardScreen> createState() =>
      _SystemAdminDashboardScreenState();
}

class _SystemAdminDashboardScreenState
    extends State<SystemAdminDashboardScreen> {
  static const _metrics = <(String, String, IconData, String)>[
    (
      'kyc',
      'KYC awaiting review',
      Icons.verified_user_outlined,
      RouteNames.systemAdminKycQueue,
    ),
    (
      'applications',
      'Pending legacy applications',
      Icons.business_center_outlined,
      RouteNames.systemAdminManagerApplications,
    ),
    (
      'payouts',
      'Pending payout accounts',
      Icons.account_balance_outlined,
      '/system-admin/payout-accounts',
    ),
    (
      'disputes',
      'Open disputes',
      Icons.report_problem_outlined,
      RouteNames.systemAdminDisputes,
    ),
    (
      'freezes',
      'Active account freezes',
      Icons.lock_person_outlined,
      RouteNames.systemAdminAccounts,
    ),
    (
      'refund_breaches',
      'Refund SLA breaches',
      Icons.timer_off_outlined,
      RouteNames.systemAdminCompliance,
    ),
    (
      'investigations',
      'Flagged investigation events',
      Icons.manage_search_outlined,
      RouteNames.systemAdminCompliance,
    ),
  ];
  late Map<String, Future<dynamic>> _counts = _loadCounts();

  Map<String, Future<dynamic>> _loadCounts() => {
    for (final metric in _metrics)
      metric.$1: Supabase.instance.client.rpc(
        'admin_dashboard_count',
        params: {'p_metric': metric.$1},
      ),
  };

  void _refresh() => setState(() => _counts = _loadCounts());

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'System Admin',
      actions: [
        const PersonaSwitcherButton(),
        IconButton(
          tooltip: 'Refresh counts',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Operations dashboard',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          const Text(
            'Review operational queues, compliance risk, and account controls.',
          ),
          const SizedBox(height: 16),
          for (final metric in _metrics)
            FutureBuilder<dynamic>(
              future: _counts[metric.$1],
              builder: (context, snapshot) => AdminMetricCard(
                label: snapshot.hasError
                    ? '${metric.$2} (count unavailable; refresh to retry)'
                    : metric.$2,
                value: snapshot.connectionState != ConnectionState.done
                    ? '…'
                    : snapshot.hasError
                    ? '–'
                    : '${snapshot.data}',
                icon: metric.$3,
                route: metric.$4,
              ),
            ),
          const AdminMetricCard(
            label: 'Manager access requests',
            value: 'Review',
            icon: Icons.person_search_outlined,
            route: RouteNames.systemAdminManagerAccess,
          ),
          const AdminMetricCard(
            label: 'Property reviews',
            value: 'Review',
            icon: Icons.domain_verification_outlined,
            route: RouteNames.systemAdminProperties,
          ),
          const AdminMetricCard(
            label: 'Operations report',
            value: 'View',
            icon: Icons.assessment_outlined,
            route: '/system-admin/reports',
          ),
          const AdminMetricCard(
            label: 'Case notifications',
            value: 'View',
            icon: Icons.notifications_outlined,
            route: '/system-admin/notifications',
          ),
        ],
      ),
    );
  }
}
