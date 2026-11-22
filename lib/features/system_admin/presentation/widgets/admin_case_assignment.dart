import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Ownership coordinates admin work; it does not affect the case outcome.
class AdminCaseAssignment extends StatefulWidget {
  const AdminCaseAssignment({
    super.key,
    required this.caseType,
    required this.caseId,
    this.onChanged,
  });

  final String caseType;
  final String caseId;
  final VoidCallback? onChanged;

  @override
  State<AdminCaseAssignment> createState() => _AdminCaseAssignmentState();
}

class _AdminCaseAssignmentState extends State<AdminCaseAssignment> {
  final _client = Supabase.instance.client;
  late Future<Map<String, dynamic>?> _assignment = _load();
  bool _saving = false;

  Future<Map<String, dynamic>?> _load() async {
    final row = await _client
        .from('admin_case_assignments')
        .select('assigned_to,updated_by,version,updated_at')
        .eq('case_type', widget.caseType)
        .eq('case_id', widget.caseId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  void _refresh() => setState(() => _assignment = _load());

  @override
  void didUpdateWidget(covariant AdminCaseAssignment oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.caseType != widget.caseType ||
        oldWidget.caseId != widget.caseId) {
      _assignment = _load();
    }
  }

  Future<void> _update(Map<String, dynamic>? row, bool assign) async {
    if (_saving) return;
    final currentOwner = row?['assigned_to']?.toString();
    final prompt = assign
        ? (currentOwner == null
              ? 'Assign this case to yourself?'
              : 'Reassign this case from $currentOwner to yourself?')
        : 'Remove the current owner from this case?';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm assignment'),
        content: Text(prompt),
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
    if (confirmed != true || !mounted || _saving) return;
    setState(() => _saving = true);
    try {
      await _client.rpc(
        'set_admin_case_assignment',
        params: {
          'p_case_type': widget.caseType,
          'p_case_id': widget.caseId,
          'p_assign_to_self': assign,
          'p_expected_version': row?['version'] ?? 0,
        },
      );
      if (!mounted) return;
      _refresh();
      widget.onChanged?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(assign ? 'Case assigned to you.' : 'Case unassigned.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update assignment: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
    future: _assignment,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError) {
        return Row(
          children: [
            const Expanded(child: Text('Could not load assignment.')),
            TextButton(onPressed: _refresh, child: const Text('Retry')),
          ],
        );
      }
      final row = snapshot.data;
      final owner = row?['assigned_to']?.toString();
      final me = _client.auth.currentUser?.id;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Case owner',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                owner == null
                    ? 'Unassigned'
                    : owner == me
                    ? 'Assigned to you ($owner)'
                    : 'Assigned to $owner',
              ),
              if (row?['updated_at'] != null)
                Text('Updated: ${row!['updated_at']}'),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _saving || owner == me || me == null
                        ? null
                        : () => _update(row, true),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Assign to me'),
                  ),
                  TextButton.icon(
                    onPressed: _saving || owner == null
                        ? null
                        : () => _update(row, false),
                    icon: const Icon(Icons.person_remove_outlined),
                    label: const Text('Unassign'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
