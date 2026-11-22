import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// An append-only operational journal. Adding a note never changes a refund.
class AdminCaseActivity extends StatefulWidget {
  const AdminCaseActivity({
    super.key,
    required this.caseType,
    required this.caseId,
  });

  final String caseType;
  final String caseId;

  @override
  State<AdminCaseActivity> createState() => _AdminCaseActivityState();
}

class _AdminCaseActivityState extends State<AdminCaseActivity> {
  final _client = Supabase.instance.client;
  final _note = TextEditingController();
  late Future<List<Map<String, dynamic>>> _activity = _load();
  bool _saving = false;

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await _client
        .from('admin_case_activity')
        .select(
          'id,event_type,actor_user_id,previous_status,new_status,note,created_at',
        )
        .eq('case_type', widget.caseType)
        .eq('case_id', widget.caseId)
        .order('created_at', ascending: false)
        .order('id', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  @override
  void didUpdateWidget(covariant AdminCaseActivity oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.caseId != widget.caseId ||
        oldWidget.caseType != widget.caseType) {
      _activity = _load();
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _addNote() async {
    final note = _note.text.trim();
    if (note.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter an activity note.')));
      return;
    }
    setState(() => _saving = true);
    try {
      await _client.rpc(
        'add_admin_case_note',
        params: {
          'p_case_type': widget.caseType,
          'p_case_id': widget.caseId,
          'p_note': note,
        },
      );
      if (!mounted) return;
      _note.clear();
      setState(() => _activity = _load());
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Activity note added.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not add note: $error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Activity', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      TextField(
        controller: _note,
        maxLength: 4000,
        minLines: 2,
        maxLines: 4,
        decoration: const InputDecoration(
          labelText: 'Work note',
          hintText: 'Record an action or follow-up',
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _saving ? null : _addNote,
          icon: const Icon(Icons.note_add_outlined),
          label: const Text('Add note'),
        ),
      ),
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _activity,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Row(
              children: [
                const Expanded(child: Text('Could not load activity.')),
                TextButton(
                  onPressed: () => setState(() => _activity = _load()),
                  child: const Text('Retry'),
                ),
              ],
            );
          }
          final rows = snapshot.data ?? [];
          if (rows.isEmpty)
            return const Text(
              'No activity recorded yet. Events are tracked from this feature’s activation.',
            );
          return Column(
            children: rows.map((row) {
              final type = row['event_type']?.toString() ?? '';
              final previous = row['previous_status']?.toString();
              final next = row['new_status']?.toString();
              final title = type == 'status_changed'
                  ? 'Status: $previous → $next'
                  : type == 'created'
                  ? 'Created${next == null ? '' : ' · $next'}'
                  : 'Work note';
              final actor = row['actor_user_id']?.toString() ?? 'System';
              final note = row['note']?.toString();
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history),
                title: Text(title),
                subtitle: Text(
                  '${row['created_at'] ?? ''} · $actor${note == null || note.isEmpty ? '' : '\n$note'}',
                ),
              );
            }).toList(),
          );
        },
      ),
    ],
  );
}
