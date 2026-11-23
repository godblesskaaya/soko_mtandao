import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:soko_mtandao/router/route_names.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef ManagerAccessLoader =
    Future<List<Map<String, dynamic>>> Function(int offset, int limit);
typedef ManagerAccessReviewer =
    Future<void> Function(Map<String, dynamic> params);

/// Reviews personal manager access independently of any hotel application.
class SystemAdminManagerAccessScreen extends StatefulWidget {
  const SystemAdminManagerAccessScreen({super.key, this.load, this.review});

  final ManagerAccessLoader? load;
  final ManagerAccessReviewer? review;

  @override
  State<SystemAdminManagerAccessScreen> createState() =>
      _SystemAdminManagerAccessScreenState();
}

class _SystemAdminManagerAccessScreenState
    extends State<SystemAdminManagerAccessScreen> {
  static const _pageSize = 20;
  int _page = 0;
  bool _submitting = false;
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    if (widget.load != null)
      return widget.load!(_page * _pageSize, _pageSize + 1);
    final rows = await Supabase.instance.client.rpc(
      'list_manager_access_applications',
      params: {'p_offset': _page * _pageSize, 'p_limit': _pageSize + 1},
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _refresh() => setState(() => _future = _load());

  Future<void> _openKyc(String userId) async {
    await context.push(
      '${RouteNames.systemAdminKycQueue}/${Uri.encodeComponent(userId)}',
    );
    if (mounted) _refresh();
  }

  Future<void> _decide(Map<String, dynamic> row, String status) async {
    if (_submitting) return;
    final userId = row['user_id']?.toString() ?? '';
    final version = row['version'];
    if (userId.isEmpty || version is! num) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Application details are incomplete. Refresh and try again.',
          ),
        ),
      );
      return;
    }
    final notesController = TextEditingController();
    final notes = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${_statusLabel(status)} manager access?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Applicant: ${_text(row['legal_name'], fallback: userId)}'),
              const SizedBox(height: 8),
              const Text(
                'This decision concerns personal manager access. It does not approve or create a hotel.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesController,
                maxLength: 2000,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: status == 'rejected'
                      ? 'Reason for applicant (required)'
                      : 'Notes for applicant (optional)',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, notesController.text),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    notesController.dispose();
    if (!mounted || notes == null || _submitting) return;
    if (status == 'rejected' && notes.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'A reason for the applicant is required to reject access.',
          ),
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final params = <String, dynamic>{
        'p_user_id': userId,
        'p_status': status,
        'p_notes': notes.trim(),
        'p_expected_version': version.toInt(),
      };
      if (widget.review != null) {
        await widget.review!(params);
      } else {
        await Supabase.instance.client.rpc(
          'review_manager_access_application',
          params: params,
        );
      }
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Manager access marked ${_statusLabel(status)}.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Could not update access. The application or KYC may have changed; refresh and review again.',
          ),
          action: SnackBarAction(label: 'Refresh', onPressed: _refresh),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Manager access applications',
    actions: [
      IconButton(
        tooltip: 'Refresh',
        onPressed: _refresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: AdminLoadView<List<Map<String, dynamic>>>(
      future: _future,
      onRetry: _refresh,
      builder: (context, rows) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Review personal manager access here. Hotel and property checks are handled separately.',
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const AdminEmptyState(
              message: 'No manager access applications on this page.',
            )
          else
            ...rows.take(_pageSize).map(_applicationCard),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                onPressed: _page == 0 || _submitting
                    ? null
                    : () => setState(() {
                        _page--;
                        _future = _load();
                      }),
                child: const Text('Previous'),
              ),
              Text('Page ${_page + 1}'),
              OutlinedButton(
                onPressed: rows.length <= _pageSize || _submitting
                    ? null
                    : () => setState(() {
                        _page++;
                        _future = _load();
                      }),
                child: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _applicationCard(Map<String, dynamic> row) {
    final userId = _text(row['user_id'], fallback: '');
    final status = _text(row['status'], fallback: 'submitted');
    final kycStatus = _text(row['kyc_status'], fallback: 'not submitted');
    final canReview = status == 'submitted' || status == 'under_review';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _text(
                      row['legal_name'],
                      fallback: userId.isEmpty ? 'Unnamed applicant' : userId,
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                AdminStatusChip(label: status),
              ],
            ),
            AdminInfoRow(label: 'User ID', value: userId),
            AdminInfoRow(label: 'Submitted', value: _text(row['submitted_at'])),
            AdminInfoRow(label: 'KYC status', value: kycStatus),
            if (_text(row['notes'], fallback: '').isNotEmpty)
              AdminInfoRow(
                label: 'Notes to applicant',
                value: _text(row['notes']),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: userId.isEmpty || _submitting
                      ? null
                      : () => _openKyc(userId),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('Review KYC'),
                ),
                if (canReview) ...[
                  OutlinedButton(
                    onPressed: _submitting || status == 'under_review'
                        ? null
                        : () => _decide(row, 'under_review'),
                    child: const Text('Mark under review'),
                  ),
                  FilledButton(
                    onPressed: _submitting || kycStatus != 'approved'
                        ? null
                        : () => _decide(row, 'approved'),
                    child: const Text('Approve access'),
                  ),
                  OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => _decide(row, 'rejected'),
                    child: const Text('Reject access'),
                  ),
                ],
              ],
            ),
            if (canReview && kycStatus != 'approved')
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Approve KYC before granting manager access.'),
              ),
          ],
        ),
      ),
    );
  }

  static String _text(Object? value, {String fallback = 'Not provided'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  static String _statusLabel(String value) => switch (value) {
    'approved' => 'approved',
    'rejected' => 'rejected',
    'under_review' => 'under review',
    _ => value,
  };
}
