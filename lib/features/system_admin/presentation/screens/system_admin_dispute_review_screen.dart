import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/data/system_admin_service.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_booking_context.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_case_activity.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_case_assignment.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:soko_mtandao/router/route_names.dart';

class SystemAdminDisputeReviewScreen extends StatefulWidget {
  final String disputeId;

  const SystemAdminDisputeReviewScreen({super.key, required this.disputeId});

  @override
  State<SystemAdminDisputeReviewScreen> createState() =>
      _SystemAdminDisputeReviewScreenState();
}

class _SystemAdminDisputeReviewScreenState
    extends State<SystemAdminDisputeReviewScreen> {
  final _service = SystemAdminService();
  final _notesController = TextEditingController();
  late Future<AdminRow?> _future = _service.fetchDispute(widget.disputeId);
  bool _isSubmitting = false;
  int _activityVersion = 0;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _future = _service.fetchDispute(widget.disputeId);
    });
  }

  Future<void> _setStatus(String status, String? expectedUpdatedAt) async {
    if (_isSubmitting) return;
    if ((status == 'resolved' || status == 'rejected') &&
        _notesController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a reason for the decision.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Mark dispute $status?'),
        content: const Text(
          'This changes the dispute status. It does not issue a refund.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      setState(() => _isSubmitting = true);
      await _service.setDisputeStatus(
        disputeId: widget.disputeId,
        status: status,
        notes: _notesController.text,
        expectedUpdatedAt: expectedUpdatedAt,
      );
      if (!mounted) return;
      _notesController.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Dispute marked $status.')));
      _refresh();
      setState(() => _activityVersion++);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString()),
          action: SnackBarAction(label: 'Refresh', onPressed: _refresh),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'Dispute Review',
      actions: [
        TextButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(RouteNames.systemAdminDisputes);
            }
          },
          child: const Text('Back to disputes'),
        ),
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
          onPressed: _refresh,
        ),
      ],
      child: AdminLoadView<AdminRow?>(
        future: _future,
        onRetry: _refresh,
        builder: (context, row) {
          if (row == null) {
            return const AdminEmptyState(message: 'Dispute not found.');
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Ticket ${_text(row['ticket_number'])}',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          AdminStatusChip(
                            label: _text(row['status'], fallback: 'submitted'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      AdminInfoRow(
                        label: 'Booking',
                        value: _text(row['booking_id']),
                      ),
                      AdminInfoRow(
                        label: 'Submitted by',
                        value: _text(row['submitted_by']),
                      ),
                      AdminInfoRow(
                        label: 'Category',
                        value: _text(row['category']),
                      ),
                      AdminInfoRow(
                        label: 'SLA due',
                        value: _text(row['sla_due_at']),
                      ),
                      AdminInfoRow(
                        label: 'Created',
                        value: _text(row['created_at']),
                      ),
                    ],
                  ),
                ),
              ),
              const AdminSectionTitle(title: 'Customer description'),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(_text(row['description'])),
                ),
              ),
              const AdminSectionTitle(title: 'Booking and payment context'),
              AdminBookingContext(bookingId: row['booking_id']?.toString()),
              const AdminSectionTitle(title: 'Admin notes'),
              if (_text(row['admin_notes'], fallback: '').isNotEmpty)
                Text('Previous notes: ${_text(row['admin_notes'])}'),
              TextField(
                controller: _notesController,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Decision notes',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isSubmitting
                        ? null
                        : () => _setStatus(
                            'under_review',
                            row['updated_at']?.toString(),
                          ),
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Mark Under Review'),
                  ),
                  FilledButton.icon(
                    onPressed: _isSubmitting
                        ? null
                        : () => _setStatus(
                            'resolved',
                            row['updated_at']?.toString(),
                          ),
                    icon: const Icon(Icons.check),
                    label: const Text('Resolve'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isSubmitting
                        ? null
                        : () => _setStatus(
                            'rejected',
                            row['updated_at']?.toString(),
                          ),
                    icon: const Icon(Icons.close),
                    label: const Text('Reject'),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              AdminCaseAssignment(
                caseType: 'dispute',
                caseId: widget.disputeId,
                onChanged: () => setState(() => _activityVersion++),
              ),
              AdminCaseActivity(
                key: ValueKey(_activityVersion),
                caseType: 'dispute',
                caseId: widget.disputeId,
              ),
            ],
          );
        },
      ),
    );
  }

  String _text(dynamic value, {String fallback = '-'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }
}
