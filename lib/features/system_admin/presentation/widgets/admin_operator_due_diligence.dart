import 'package:flutter/material.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:soko_mtandao/features/onboarding/presentation/widgets/operator_authority_evidence.dart';

typedef DueDiligenceLoad = Future<Map<String, dynamic>?> Function(String id);
typedef DueDiligenceReview = Future<void> Function(Map<String, dynamic> params);

/// The declaration has its own review, separate from personal manager access.
class AdminOperatorDueDiligence extends StatefulWidget {
  const AdminOperatorDueDiligence({
    super.key,
    required this.applicationId,
    this.load,
    this.review,
  });

  final String applicationId;
  final DueDiligenceLoad? load;
  final DueDiligenceReview? review;

  @override
  State<AdminOperatorDueDiligence> createState() =>
      _AdminOperatorDueDiligenceState();
}

class _AdminOperatorDueDiligenceState extends State<AdminOperatorDueDiligence> {
  final _method = TextEditingController();
  final _evidence = TextEditingController();
  final _internal = TextEditingController();
  final _message = TextEditingController();
  late Future<Map<String, dynamic>?> _future = _load();
  bool _submitting = false;

  Future<Map<String, dynamic>?> _load() async {
    if (widget.load != null) return widget.load!(widget.applicationId);
    final value = await Supabase.instance.client.rpc(
      'get_operator_due_diligence',
      params: {'p_application_id': widget.applicationId},
    );
    return value == null ? null : Map<String, dynamic>.from(value as Map);
  }

  void _refresh() => setState(() => _future = _load());

  @override
  void didUpdateWidget(covariant AdminOperatorDueDiligence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.applicationId != widget.applicationId) {
      _method.clear();
      _evidence.clear();
      _internal.clear();
      _message.clear();
      _future = _load();
    }
  }

  @override
  void dispose() {
    _method.dispose();
    _evidence.dispose();
    _internal.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _decide(String decision, Object? version) async {
    if (_submitting) return;
    final approvalIncomplete =
        decision == 'approved' &&
        (_method.text.trim().isEmpty ||
            _evidence.text.trim().isEmpty ||
            _internal.text.trim().isEmpty);
    if (approvalIncomplete ||
        (decision != 'approved' && _message.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approvalIncomplete
                ? 'Approval requires a verification method, evidence reference, and internal notes.'
                : 'Enter a message explaining what the applicant needs to know.',
          ),
        ),
      );
      return;
    }
    if (version is! num) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Review version unavailable. Refresh and try again.'),
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm due diligence decision'),
        content: Text(
          'Record this declaration as ${_statusLabel(decision)}? This is a separate decision from personal manager access.',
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
    if (confirmed != true || !mounted || _submitting) return;
    setState(() => _submitting = true);
    try {
      final params = <String, dynamic>{
        'p_application_id': widget.applicationId,
        'p_decision': decision,
        'p_method': _method.text.trim(),
        'p_evidence_reference': _evidence.text.trim(),
        'p_internal_notes': _internal.text.trim(),
        'p_applicant_message': _message.text.trim(),
        'p_expected_version': version.toInt(),
      };
      if (widget.review != null) {
        await widget.review!(params);
      } else {
        await Supabase.instance.client.rpc(
          'review_operator_due_diligence',
          params: params,
        );
      }
      if (!mounted) return;
      _method.clear();
      _evidence.clear();
      _internal.clear();
      _message.clear();
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Due diligence decision recorded.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Could not save the review. The declaration may have changed; refresh and review it again.',
          ),
          action: SnackBarAction(label: 'Refresh', onPressed: _refresh),
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const AdminSectionTitle(
        title: 'Property authority and beneficial owners',
      ),
      const Text(
        'Applicant declarations require independent review. This review is separate from personal manager access; check property and payout readiness before use.',
      ),
      const SizedBox(height: 8),
      AdminLoadView<Map<String, dynamic>?>(
        future: _future,
        onRetry: _refresh,
        builder: (context, row) {
          if (row == null) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'No property authority or beneficial-owner declaration has been submitted.',
                ),
              ),
            );
          }
          final owners = row['beneficial_owners'] is List
              ? (row['beneficial_owners'] as List).whereType<Map>().toList()
              : const <Map>[];
          final relationship = row['relationship']?.toString();
          final relationshipLabel = switch (relationship) {
            'owner' => 'Owner',
            'authorized_manager' => 'Authorized manager',
            _ => 'Not provided',
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AdminInfoRow(
                        label: 'Status',
                        value: _statusLabel(_text(row['status'])),
                      ),
                      AdminInfoRow(
                        label: 'Relationship',
                        value: relationshipLabel,
                      ),
                      AdminInfoRow(
                        label: 'Authority',
                        value: _text(row['authority_summary']),
                      ),
                      AdminInfoRow(
                        label: 'Updated',
                        value: _text(row['updated_at']),
                      ),
                      AdminInfoRow(
                        label: 'Reviewed',
                        value: _text(row['reviewed_at']),
                      ),
                      AdminInfoRow(
                        label: 'Reviewed by',
                        value: _text(row['reviewed_by']),
                      ),
                      AdminInfoRow(
                        label: 'Method',
                        value: _text(row['review_method']),
                      ),
                      AdminInfoRow(
                        label: 'Evidence ref',
                        value: _text(row['review_evidence_reference']),
                      ),
                      AdminInfoRow(
                        label: 'Internal notes',
                        value: _text(row['internal_notes']),
                      ),
                      AdminInfoRow(
                        label: 'Applicant message',
                        value: _text(row['applicant_message']),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (widget.load == null)
                OperatorAuthorityEvidence(
                  applicationId: widget.applicationId,
                  version: (row['version'] as num?)?.toInt() ?? 0,
                  readOnly: true,
                ),
              Text(
                'Declared beneficial owners',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (owners.isEmpty)
                const Text('No owners declared.')
              else
                ...owners.asMap().entries.map((entry) {
                  final owner = entry.value;
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        children: [
                          AdminInfoRow(
                            label: 'Name',
                            value: _text(owner['name']),
                          ),
                          AdminInfoRow(
                            label: 'Entity type',
                            value: _text(owner['entity_type']),
                          ),
                          AdminInfoRow(
                            label: 'Control',
                            value: _text(owner['control_description']),
                          ),
                          AdminInfoRow(
                            label: 'Identifier',
                            value: _text(owner['identifier']),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 12),
              TextField(
                controller: _method,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Verification method',
                  helperText: 'Required to approve',
                ),
              ),
              TextField(
                controller: _evidence,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Evidence reference',
                  helperText: 'Required to approve',
                ),
              ),
              TextField(
                controller: _internal,
                maxLength: 4000,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Internal review notes',
                  helperText: 'Not shown to applicant; required to approve',
                ),
              ),
              TextField(
                controller: _message,
                maxLength: 2000,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Message to applicant',
                  helperText:
                      'Shown to applicant; required for rejection or information request',
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _submitting
                        ? null
                        : () => _decide('approved', row['version']),
                    child: const Text('Approve declaration'),
                  ),
                  OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => _decide('needs_information', row['version']),
                    child: const Text('Request information'),
                  ),
                  OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => _decide('rejected', row['version']),
                    child: const Text('Reject declaration'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ],
  );

  static String _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? 'Not provided' : text;
  }

  static String _statusLabel(String value) => switch (value) {
    'requires_review' => 'Requires review',
    'needs_information' => 'Needs information',
    'approved' => 'Approved',
    'rejected' => 'Rejected',
    _ => value,
  };
}
