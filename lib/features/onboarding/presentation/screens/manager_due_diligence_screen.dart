import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:soko_mtandao/features/onboarding/presentation/widgets/operator_authority_evidence.dart';

/// Collects declarations for an operator application. A declaration is not
/// evidence that the applicant is authorized or that an owner has been verified.
class ManagerDueDiligenceScreen extends StatefulWidget {
  const ManagerDueDiligenceScreen({super.key, required this.applicationId});
  final String applicationId;

  @override
  State<ManagerDueDiligenceScreen> createState() =>
      _ManagerDueDiligenceScreenState();
}

class _OwnerFields {
  _OwnerFields({
    String name = '',
    String type = 'person',
    String control = '',
    String identifier = '',
  }) : name = TextEditingController(text: name),
       type = type,
       control = TextEditingController(text: control),
       identifier = TextEditingController(text: identifier);
  final TextEditingController name;
  String type;
  final TextEditingController control;
  final TextEditingController identifier;

  Map<String, dynamic> toJson() => {
    'name': name.text.trim(),
    'entity_type': type,
    'control_description': control.text.trim(),
    'identifier': identifier.text.trim(),
  };
  void dispose() {
    name.dispose();
    control.dispose();
    identifier.dispose();
  }
}

class _ManagerDueDiligenceScreenState extends State<ManagerDueDiligenceScreen> {
  final _summary = TextEditingController();
  final _owners = <_OwnerFields>[];
  String? _relationship;
  String _status = 'not submitted';
  String? _applicantMessage;
  int _version = 0;
  bool _loading = true;
  bool _failed = false;
  bool _saving = false;
  bool _allowPop = false;
  String _savedSnapshot = '';

  String _snapshot() => jsonEncode({
    'relationship': _relationship,
    'summary': _summary.text,
    'owners': _owners.map((owner) => owner.toJson()).toList(),
  });

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _summary.dispose();
    for (final owner in _owners) {
      owner.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await Supabase.instance.client.rpc(
        'get_operator_due_diligence',
        params: {'p_application_id': widget.applicationId},
      );
      if (!mounted) return;
      final row = data is Map
          ? Map<String, dynamic>.from(data)
          : <String, dynamic>{};
      final list = row['beneficial_owners'];
      for (final owner in _owners) {
        owner.dispose();
      }
      _owners.clear();
      if (list is List) {
        for (final item in list) {
          if (item is! Map) continue;
          final owner = Map<String, dynamic>.from(item);
          _owners.add(
            _OwnerFields(
              name: owner['name']?.toString() ?? '',
              type: owner['entity_type'] == 'company' ? 'company' : 'person',
              control: owner['control_description']?.toString() ?? '',
              identifier: owner['identifier']?.toString() ?? '',
            ),
          );
        }
      }
      _relationship =
          const ['owner', 'authorized_manager'].contains(row['relationship'])
          ? row['relationship'] as String
          : null;
      _summary.text = row['authority_summary']?.toString() ?? '';
      _status = row['status']?.toString() ?? 'draft';
      _applicantMessage = row['applicant_message']?.toString();
      _version = (row['version'] as num?)?.toInt() ?? 0;
      _savedSnapshot = _snapshot();
    } catch (_) {
      if (!mounted) return;
      _failed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reload saved details?'),
        content: const Text('Any unsaved changes on this screen will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reload'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _load();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final result = await Supabase.instance.client.rpc(
        'save_operator_due_diligence',
        params: {
          'p_application_id': widget.applicationId,
          'p_relationship': _relationship,
          'p_authority_summary': _summary.text.trim(),
          'p_beneficial_owners': _owners
              .map((owner) => owner.toJson())
              .toList(),
          'p_expected_version': _version,
        },
      );
      if (!mounted) return;
      final row = result is Map
          ? Map<String, dynamic>.from(result)
          : <String, dynamic>{};
      _version = (row['version'] as num?)?.toInt() ?? _version;
      _status = row['status']?.toString() ?? _status;
      _applicantMessage = row['applicant_message']?.toString();
      _savedSnapshot = _snapshot();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Details saved. They are not yet verified.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not save. Your changes remain here. If this application changed elsewhere, review your changes before reloading.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_loading || _failed || _snapshot() == _savedSnapshot) {
      _pop();
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text(
          'Save your ownership details before leaving, or discard these changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) _pop();
  }

  void _pop() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Ownership and authority'),
        actions: [
          IconButton(
            tooltip: 'Reload saved details',
            onPressed: _loading || _saving ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Could not load ownership details. This feature may not be available yet. Your saved application has not changed.',
                    ),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              ),
            )
          : AbsorbPointer(
              absorbing: _saving,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Tell us who controls the business and how you are authorized to manage this property. Saving these declarations does not verify ownership or grant access.',
                  ),
                  const SizedBox(height: 12),
                  Text('Review status: ${_status.replaceAll('_', ' ')}'),
                  if (_applicantMessage != null &&
                      _applicantMessage!.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Review request: $_applicantMessage'),
                  ],
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: _relationship,
                    decoration: const InputDecoration(
                      labelText: 'Your relationship to the property',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'owner', child: Text('Owner')),
                      DropdownMenuItem(
                        value: 'authorized_manager',
                        child: Text('Authorized manager'),
                      ),
                    ],
                    onChanged: (value) => setState(() => _relationship = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _summary,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Describe your authority',
                      hintText:
                          'For example, ownership or authorization by the owner',
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Beneficial owners',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Text(
                    'Add each person or organization that owns or controls the business. You can save an incomplete draft.',
                  ),
                  for (var i = 0; i < _owners.length; i++) _ownerCard(i),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _owners.length >= 32
                        ? null
                        : () => setState(() => _owners.add(_OwnerFields())),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Add beneficial owner'),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save details'),
                  ),
                  OperatorAuthorityEvidence(
                    applicationId: widget.applicationId,
                    version: _version,
                    onAttached: (version) => setState(() {
                      _version = version;
                      _status = 'requires_review';
                      _applicantMessage = null;
                    }),
                  ),
                ],
              ),
            ),
    ),
  );

  Widget _ownerCard(int index) {
    final owner = _owners[index];
    return Card(
      key: ObjectKey(owner),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Owner ${index + 1}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove owner',
                  onPressed: () => setState(() {
                    _owners.removeAt(index);
                    owner.dispose();
                  }),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            TextField(
              controller: owner.name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            DropdownButtonFormField<String>(
              value: owner.type,
              decoration: const InputDecoration(labelText: 'Owner type'),
              items: const [
                DropdownMenuItem(value: 'person', child: Text('Person')),
                DropdownMenuItem(value: 'company', child: Text('Organization')),
              ],
              onChanged: (value) =>
                  setState(() => owner.type = value ?? 'person'),
            ),
            TextField(
              controller: owner.control,
              decoration: const InputDecoration(
                labelText: 'Ownership or control',
              ),
            ),
            TextField(
              controller: owner.identifier,
              decoration: const InputDecoration(
                labelText: 'Identification or registration number (optional)',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
