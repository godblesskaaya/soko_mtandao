import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_booking_context.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_case_activity.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_case_assignment.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SystemAdminRefundReviewScreen extends StatefulWidget {
  const SystemAdminRefundReviewScreen({super.key, required this.refundId});
  final String refundId;

  @override
  State<SystemAdminRefundReviewScreen> createState() =>
      _SystemAdminRefundReviewScreenState();
}

class _SystemAdminRefundReviewScreenState
    extends State<SystemAdminRefundReviewScreen> {
  int _activityVersion = 0;
  late Future<Map<String, dynamic>?> _future = _load();

  Future<Map<String, dynamic>?> _load() async {
    final row = await Supabase.instance.client.rpc(
      'admin_refund_detail',
      params: {'p_refund_id': widget.refundId},
    );
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  void _refresh() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Refund detail',
    actions: [
      TextButton(
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/system-admin/compliance');
          }
        },
        child: const Text('Back'),
      ),
      IconButton(
        onPressed: _refresh,
        icon: const Icon(Icons.refresh),
        tooltip: 'Refresh',
      ),
    ],
    child: AdminLoadView<Map<String, dynamic>?>(
      future: _future,
      onRetry: _refresh,
      builder: (context, row) {
        if (row == null)
          return const AdminEmptyState(message: 'Refund not found.');
        String text(String key) => row[key]?.toString() ?? '-';
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Refund ${widget.refundId}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    AdminInfoRow(label: 'Status', value: text('status')),
                    AdminInfoRow(
                      label: 'Amount',
                      value: '${text('amount')} ${text('currency')}',
                    ),
                    AdminInfoRow(label: 'Reason', value: text('reason')),
                    AdminInfoRow(label: 'Payment', value: text('payment_id')),
                    AdminInfoRow(label: 'Created', value: text('created_at')),
                    AdminInfoRow(label: 'SLA due', value: text('sla_due_at')),
                    AdminInfoRow(
                      label: 'Processed',
                      value: text('processed_at'),
                    ),
                  ],
                ),
              ),
            ),
            const AdminSectionTitle(title: 'Booking and payment context'),
            AdminBookingContext(bookingId: row['booking_id']?.toString()),
            const SizedBox(height: 20),
            const Text(
              'Work notes record follow-up only; they do not process a refund.',
            ),
            const SizedBox(height: 12),
            AdminCaseAssignment(
              caseType: 'refund',
              caseId: widget.refundId,
              onChanged: () => setState(() => _activityVersion++),
            ),
            AdminCaseActivity(
              key: ValueKey(_activityVersion),
              caseType: 'refund',
              caseId: widget.refundId,
            ),
          ],
        );
      },
    ),
  );
}
