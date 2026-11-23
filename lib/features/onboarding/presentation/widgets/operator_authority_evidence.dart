import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

/// Uploaded files remain private; a declaration version changes only when attached.
class OperatorAuthorityEvidence extends StatefulWidget {
  const OperatorAuthorityEvidence({
    super.key,
    required this.applicationId,
    required this.version,
    this.readOnly = false,
    this.onAttached,
  });
  final String applicationId;
  final int version;
  final bool readOnly;
  final ValueChanged<int>? onAttached;
  @override
  State<OperatorAuthorityEvidence> createState() =>
      _OperatorAuthorityEvidenceState();
}

class _OperatorAuthorityEvidenceState extends State<OperatorAuthorityEvidence> {
  final _client = Supabase.instance.client;
  late Future<List<Map<String, dynamic>>> _future = _load();
  bool _busy = false;
  String get _key =>
      'operator_evidence_${_client.auth.currentUser?.id}_${widget.applicationId}';

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await _client.rpc(
      'get_operator_authority_evidence',
      params: {'p_application_id': widget.applicationId},
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<void> _open(String path) async {
    try {
      final signed = await _client.storage
          .from('kyc-documents')
          .createSignedUrl(path, 60);
      if (!await launchUrl(
        Uri.parse(signed),
        mode: LaunchMode.externalApplication,
      )) {
        throw StateError('Could not open document');
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open evidence. Try again.')),
        );
    }
  }

  Future<void> _upload({ImageSource source = ImageSource.gallery}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getString(_key);
      var requestId = pending?.split('.').first;
      final pendingExtension = pending?.split('.').last;
      Map<String, dynamic>? reservation;
      if (requestId != null) {
        final result = await _client.rpc(
          'begin_operator_authority_evidence',
          params: {
            'p_application_id': widget.applicationId,
            'p_request_id': requestId,
            'p_evidence_type': 'property_authority',
            'p_extension': pendingExtension,
          },
        );
        reservation = Map<String, dynamic>.from(result as Map);
        final path = reservation['object_path'] as String;
        final uploaded =
            await _client.rpc(
              'kyc_submission_object_exists',
              params: {'p_object_path': path},
            ) ==
            true;
        if (!uploaded && reservation['state'] != 'attached') {
          // The prior file was not uploaded. Start a new opaque request and
          // leave its old, unreferenced object untouched for safe cleanup.
          requestId = null;
          reservation = null;
        }
      }
      if (requestId == null) {
        final picked = await ImagePicker().pickImage(
          source: source,
          maxWidth: 1600,
          imageQuality: 85,
        );
        if (picked == null) return;
        final file = File(picked.path);
        if (!await file.exists() || await file.length() > 10 * 1024 * 1024) {
          throw StateError('Choose an image smaller than 10 MB.');
        }
        requestId = const Uuid().v4();
        final ext = picked.name.toLowerCase().endsWith('.png')
            ? 'png'
            : picked.name.toLowerCase().endsWith('.webp')
            ? 'webp'
            : 'jpg';
        // Record extension with the opaque request so retries use the same key.
        await prefs.setString(_key, '$requestId.$ext');
        final result = await _client.rpc(
          'begin_operator_authority_evidence',
          params: {
            'p_application_id': widget.applicationId,
            'p_request_id': requestId,
            'p_evidence_type': 'property_authority',
            'p_extension': ext,
          },
        );
        reservation = Map<String, dynamic>.from(result as Map);
        final path = reservation['object_path'] as String;
        await _client.storage
            .from('kyc-documents')
            .upload(
              path,
              file,
              fileOptions: FileOptions(
                contentType: ext == 'png'
                    ? 'image/png'
                    : ext == 'webp'
                    ? 'image/webp'
                    : 'image/jpeg',
                upsert: false,
              ),
            );
      }
      final response = await _client.rpc(
        'attach_operator_authority_evidence',
        params: {
          'p_evidence_id': requestId,
          'p_expected_version': widget.version,
        },
      );
      final version = (response as Map)['version'] as num;
      await prefs.remove(_key);
      if (!mounted) return;
      widget.onAttached?.call(version.toInt());
      setState(() => _future = _load());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Evidence attached for review.')),
      );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not attach evidence. Retry when connected; your upload will not be deleted.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      Text(
        'Property authority evidence',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const Text('Evidence is private and requires independent review.'),
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return TextButton(
              onPressed: () => setState(() => _future = _load()),
              child: const Text('Could not load evidence. Retry'),
            );
          if (!snapshot.hasData) return const LinearProgressIndicator();
          if (snapshot.data!.isEmpty)
            return const Text('No authority evidence attached.');
          return Column(
            children: snapshot.data!
                .map(
                  (row) => ListTile(
                    title: const Text('Authority document'),
                    subtitle: Text('${row['attached_at'] ?? ''}'),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () => _open('${row['object_path']}'),
                  ),
                )
                .toList(),
          );
        },
      ),
      if (!widget.readOnly)
        OutlinedButton.icon(
          onPressed: _busy || widget.version < 1 ? null : () => _upload(),
          icon: const Icon(Icons.upload_file),
          label: Text(_busy ? 'Working…' : 'Add or resume evidence'),
        ),
      if (!widget.readOnly)
        TextButton.icon(
          onPressed: _busy || widget.version < 1
              ? null
              : () => _upload(source: ImageSource.camera),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Take a photo'),
        ),
      if (!widget.readOnly && widget.version < 1)
        const Text('Save ownership details before adding evidence.'),
    ],
  );
}
