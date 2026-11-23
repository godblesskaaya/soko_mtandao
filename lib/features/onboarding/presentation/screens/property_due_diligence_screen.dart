import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Property-specific authority is separate from a person's operator identity.
class PropertyDueDiligenceScreen extends StatefulWidget {
  const PropertyDueDiligenceScreen({super.key, required this.hotelId});
  final String hotelId;
  @override
  State<PropertyDueDiligenceScreen> createState() =>
      _PropertyDueDiligenceScreenState();
}

class _OwnerFields {
  _OwnerFields({
    String name = '',
    String type = 'person',
    String control = '',
    String identifier = '',
  }) : name = TextEditingController(text: name),
       control = TextEditingController(text: control),
       identifier = TextEditingController(text: identifier),
       type = type;
  final TextEditingController name;
  final TextEditingController control;
  final TextEditingController identifier;
  String type;
  void dispose() {
    name.dispose();
    control.dispose();
    identifier.dispose();
  }

  Map<String, dynamic> toJson() => {
    'name': name.text.trim(),
    'entity_type': type,
    'control_description': control.text.trim(),
    'identifier': identifier.text.trim(),
  };
}

class _PropertyDueDiligenceScreenState
    extends State<PropertyDueDiligenceScreen> {
  final _client = Supabase.instance.client;
  final _authority = TextEditingController();
  final _owners = <_OwnerFields>[];
  bool _loading = true;
  bool _busy = false;
  String? _relationship;
  String _evidenceType = 'authority';
  Map<String, dynamic>? _record;
  List<Map<String, dynamic>> _evidence = [];
  String? _pendingId;
  String? _error;
  String get _pendingKey =>
      'property_evidence_pending:${_client.auth.currentUser?.id}:${widget.hotelId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await Future.wait<dynamic>([
        _client.rpc(
          'get_property_due_diligence',
          params: {'p_hotel_id': widget.hotelId},
        ),
        _client.rpc(
          'get_property_authority_evidence',
          params: {'p_hotel_id': widget.hotelId},
        ),
        SharedPreferences.getInstance(),
      ]);
      final record = Map<String, dynamic>.from(result[0] as Map);
      final evidence = List<Map<String, dynamic>>.from(
        (result[1] as List).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      final prefs = result[2] as SharedPreferences;
      var pending = prefs.getString(_pendingKey);
      if (pending != null &&
          evidence.any((e) => e['id']?.toString() == pending)) {
        await prefs.remove(_pendingKey);
        pending = null;
      }
      if (!mounted) return;
      for (final owner in _owners) {
        owner.dispose();
      }
      _owners.clear();
      final owners = record['beneficial_owners'];
      if (owners is List) {
        for (final item in owners.whereType<Map>()) {
          _owners.add(
            _OwnerFields(
              name: '${item['name'] ?? ''}',
              type: item['entity_type'] == 'company' ? 'company' : 'person',
              control: '${item['control_description'] ?? ''}',
              identifier: '${item['identifier'] ?? ''}',
            ),
          );
        }
      }
      _authority.text = '${record['authority_summary'] ?? ''}';
      setState(() {
        _record = record;
        _evidence = evidence;
        _relationship = record['relationship'] == 'authorized_manager'
            ? 'authorized_manager'
            : record['relationship'] == 'owner'
            ? 'owner'
            : null;
        _pendingId = pending;
      });
    } catch (error) {
      if (mounted)
        setState(
          () => _error =
              'Could not load the property review. Check your connection and retry.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not complete this action. Refresh to check for changes, then retry. Your entered text is still here.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final record = _record;
    if (record == null) return;
    final result = await _client.rpc(
      'save_property_due_diligence',
      params: {
        'p_hotel_id': widget.hotelId,
        'p_relationship': _relationship,
        'p_authority_summary': _authority.text.trim(),
        'p_beneficial_owners': _owners.map((e) => e.toJson()).toList(),
        'p_expected_version': record['version'],
      },
    );
    if (!mounted) return;
    setState(() => _record = Map<String, dynamic>.from(result as Map));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Property declaration saved.')),
    );
  }

  Future<void> _submit() async {
    if (_record == null) return;
    final missing = <String>[];
    if (_relationship == null) missing.add('choose your relationship');
    if (_authority.text.trim().isEmpty) missing.add('describe your authority');
    if (_owners.isEmpty ||
        _owners.any(
          (owner) =>
              owner.name.text.trim().isEmpty ||
              owner.control.text.trim().isEmpty,
        )) {
      missing.add('complete at least one beneficial owner');
    }
    if (!_evidence.any((item) => item['evidence_type'] == 'authority')) {
      missing.add('attach property-authority evidence');
    }
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Before submitting: ${missing.join(', ')}.')),
      );
      return;
    }
    // Submit the values shown on screen, never a previously saved version.
    await _save();
    if (!mounted) return;
    final record = _record;
    if (record == null) return;
    await _client.rpc(
      'submit_property_due_diligence',
      params: {
        'p_hotel_id': widget.hotelId,
        'p_expected_version': record['version'],
      },
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Property evidence submitted for review.')),
    );
    await _load();
  }

  Future<void> _attachPending() async {
    final id = _pendingId;
    final record = _record;
    if (id == null || record == null) return;
    final response = await _client.rpc(
      'attach_property_authority_evidence',
      params: {'p_evidence_id': id, 'p_expected_version': record['version']},
    );
    final version = (response as Map)['version'];
    final evidence = await _client.rpc(
      'get_property_authority_evidence',
      params: {'p_hotel_id': widget.hotelId},
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingKey);
    if (!mounted) return;
    setState(() {
      _pendingId = null;
      _record = {
        ...record,
        'version': version,
        'status': record['status'] == 'legacy_approved'
            ? 'legacy_approved'
            : 'draft',
      };
      _evidence = List<Map<String, dynamic>>.from(
        (evidence as List).map((row) => Map<String, dynamic>.from(row as Map)),
      );
    });
  }

  Future<void> _confirmReload() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reload property verification?'),
        content: const Text('Unsaved declaration changes will be lost.'),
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

  Future<void> _upload(ImageSource source) async {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 2000,
      imageQuality: 85,
    );
    if (file == null || !mounted) return;
    if (await file.length() > 10 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Choose a file smaller than 10 MiB.')),
        );
      }
      return;
    }
    final lower = file.name.toLowerCase();
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
        ? 'image/webp'
        : 'image/jpeg';
    final requestId = const Uuid().v4();
    final result = Map<String, dynamic>.from(
      await _client.rpc(
            'begin_property_authority_evidence',
            params: {
              'p_hotel_id': widget.hotelId,
              'p_request_id': requestId,
              'p_evidence_type': _evidenceType,
              'p_content_type': mime,
            },
          )
          as Map,
    );
    final objectPath = result['object_path']?.toString();
    final evidenceId = result['id']?.toString();
    if (objectPath == null ||
        objectPath.isEmpty ||
        evidenceId == null ||
        evidenceId.isEmpty)
      throw Exception('Upload could not be prepared');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingKey, evidenceId);
    if (!mounted) return;
    setState(() => _pendingId = evidenceId);
    // Never delete on an ambiguous storage or attachment result; the pending
    // request can be reconciled by retrying attachment or refreshing the list.
    await _client.storage
        .from('kyc-documents')
        .upload(
          objectPath,
          File(file.path),
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
    await _attachPending();
  }

  @override
  void dispose() {
    _authority.dispose();
    for (final owner in _owners) {
      owner.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_error != null)
      return Scaffold(
        appBar: AppBar(title: const Text('Property verification')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    final record = _record!;
    final status = '${record['status'] ?? 'draft'}';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Property verification'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : _confirmReload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Status: $status',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'Tell us who may manage this property and who owns or controls the business. Declaring this information does not itself verify it.',
          ),
          if ('${record['applicant_message'] ?? ''}'.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Review feedback: ${record['applicant_message']}'),
            ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _relationship,
            decoration: const InputDecoration(
              labelText: 'Your relationship to this property',
            ),
            items: const [
              DropdownMenuItem(value: 'owner', child: Text('Owner')),
              DropdownMenuItem(
                value: 'authorized_manager',
                child: Text('Authorized manager'),
              ),
            ],
            onChanged: _busy ? null : (v) => setState(() => _relationship = v),
          ),
          TextField(
            controller: _authority,
            enabled: !_busy,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'How are you authorized to manage this property?',
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Beneficial owners',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'Add each required owner or controlling entity. You can save an incomplete draft.',
          ),
          for (var i = 0; i < _owners.length; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    TextField(
                      controller: _owners[i].name,
                      enabled: !_busy,
                      decoration: const InputDecoration(labelText: 'Name'),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: _owners[i].type,
                      decoration: const InputDecoration(
                        labelText: 'Owner type',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'person',
                          child: Text('Person'),
                        ),
                        DropdownMenuItem(
                          value: 'company',
                          child: Text('Company'),
                        ),
                      ],
                      onChanged: _busy
                          ? null
                          : (v) =>
                                setState(() => _owners[i].type = v ?? 'person'),
                    ),
                    TextField(
                      controller: _owners[i].control,
                      enabled: !_busy,
                      decoration: const InputDecoration(
                        labelText: 'Ownership or control description',
                      ),
                    ),
                    TextField(
                      controller: _owners[i].identifier,
                      enabled: !_busy,
                      decoration: const InputDecoration(
                        labelText: 'Identifier (if applicable)',
                      ),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              final removed = _owners.removeAt(i);
                              removed.dispose();
                            }),
                      child: const Text('Remove owner'),
                    ),
                  ],
                ),
              ),
            ),
          TextButton.icon(
            onPressed: _busy
                ? null
                : () => setState(() => _owners.add(_OwnerFields())),
            icon: const Icon(Icons.add),
            label: const Text('Add owner'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _run(_save),
            child: const Text('Save declaration'),
          ),
          const SizedBox(height: 20),
          Text(
            'Supporting evidence',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'Add a photo of evidence of property authority, registration, or ownership. Maximum 10 MiB.',
          ),
          for (final item in _evidence)
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text('${item['evidence_type'] ?? 'Evidence'}'),
              subtitle: Text('Attached ${item['attached_at'] ?? ''}'),
            ),
          DropdownButtonFormField<String>(
            initialValue: _evidenceType,
            decoration: const InputDecoration(labelText: 'Evidence type'),
            items: const [
              DropdownMenuItem(value: 'authority', child: Text('Authority')),
              DropdownMenuItem(
                value: 'registration',
                child: Text('Registration'),
              ),
              DropdownMenuItem(value: 'owner', child: Text('Ownership')),
            ],
            onChanged: _busy
                ? null
                : (v) => setState(() => _evidenceType = v ?? 'authority'),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy || _pendingId != null
                    ? null
                    : () => _run(() => _upload(ImageSource.gallery)),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose photo'),
              ),
              OutlinedButton.icon(
                onPressed: _busy || _pendingId != null
                    ? null
                    : () => _run(() => _upload(ImageSource.camera)),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Take photo'),
              ),
            ],
          ),
          if (_pendingId != null) ...[
            const Text(
              'An earlier upload may be awaiting attachment. Retry attachment before uploading again.',
            ),
            TextButton(
              onPressed: _busy ? null : () => _run(_attachPending),
              child: const Text('Retry attachment'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.remove(_pendingKey);
                      if (mounted) setState(() => _pendingId = null);
                    }),
              child: const Text('Select a different upload'),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : () => _run(_submit),
            icon: const Icon(Icons.send_outlined),
            label: const Text('Submit saved declaration and evidence'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Your declaration is saved when you submit. If a review is pending, customer features remain available.',
          ),
        ],
      ),
    );
  }
}
