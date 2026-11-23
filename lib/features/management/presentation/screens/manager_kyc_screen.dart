import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:soko_mtandao/core/errors/error_mapper.dart';
import 'package:soko_mtandao/features/management/data/kyc_submission_recovery.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class ManagerKycScreen extends StatefulWidget {
  const ManagerKycScreen({super.key, this.personalOnly = false});

  /// Personal registration deliberately does not collect property ownership
  /// or business and payout compliance information.
  final bool personalOnly;

  @override
  State<ManagerKycScreen> createState() => _ManagerKycScreenState();
}

class _ManagerKycScreenState extends State<ManagerKycScreen> {
  final _formKey = GlobalKey<FormState>();
  final _legalNameCtrl = TextEditingController();
  final _nationalIdCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _businessRegistrationCtrl = TextEditingController();
  final _taxIdCtrl = TextEditingController();
  final _businessTypeCtrl = TextEditingController();
  final _beneficialOwnerNameCtrl = TextEditingController();
  final _beneficialOwnerIdCtrl = TextEditingController();
  final _compliancePhoneCtrl = TextEditingController();
  final _complianceEmailCtrl = TextEditingController();

  bool _phoneVerified = false;
  bool _payoutTermsAccepted = false;
  bool _isLoading = true;
  bool _isSubmitting = false;
  String _status = 'pending';
  String? _lastUpdated;
  String? _documentStoragePath;
  String? _documentFilePath;
  String? _documentFileName;
  PendingKycSubmission? _pendingSubmission;
  KycSubmissionRecovery? _recovery;
  bool _pendingUploadAvailable = false;
  String? _recoveryMessage;

  final _picker = ImagePicker();

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _loadKyc();
  }

  Future<void> _loadKyc() async {
    setState(() => _isLoading = true);
    try {
      final user = _client.auth.currentUser;
      if (user == null) {
        setState(() => _isLoading = false);
        return;
      }

      _recovery = KycSubmissionRecovery(
        await SharedPreferences.getInstance(),
        scope: widget.personalOnly ? 'personal' : 'business',
      );
      _pendingSubmission = _recovery!.read(user.id);
      final pending = _pendingSubmission;
      if (pending != null) {
        try {
          final received =
              await _client.rpc(
                'get_kyc_submission_receipt',
                params: {'p_request_id': pending.requestId},
              ) ==
              true;
          if (received) {
            await _recovery!.clear(user.id);
            _pendingSubmission = null;
            _recoveryMessage = 'Your previous KYC submission was received.';
          } else if (pending.objectPath != null) {
            _pendingUploadAvailable =
                await _client.rpc(
                  'kyc_submission_object_exists',
                  params: {'p_object_path': pending.objectPath},
                ) ==
                true;
            _recoveryMessage = _pendingUploadAvailable
                ? 'Your uploaded document is ready to retry. Review your details and submit.'
                : 'Your previous upload did not finish. Please select the document again.';
          }
        } catch (_) {
          _recoveryMessage =
              'Could not check your previous submission. Reconnect and try again.';
        }
      }

      final row = await _client
          .from('kyc_profiles')
          .select(
            'id,legal_name,national_id,date_of_birth,physical_address,phone_verified,status,updated_at,business_registration_number,tax_identification_number,business_type,beneficial_owner_name,beneficial_owner_national_id,compliance_contact_phone,compliance_contact_email,payout_terms_accepted_at,personal_contact_phone',
          )
          .eq('user_id', user.id)
          .maybeSingle();

      if (row != null) {
        _legalNameCtrl.text = (row['legal_name'] ?? '').toString();
        _nationalIdCtrl.text = (row['national_id'] ?? '').toString();
        final dob = (row['date_of_birth'] ?? '').toString();
        _dobCtrl.text = dob.isEmpty ? '' : dob.substring(0, 10);
        _addressCtrl.text = (row['physical_address'] ?? '').toString();
        _businessRegistrationCtrl.text =
            (row['business_registration_number'] ?? '').toString();
        _taxIdCtrl.text = (row['tax_identification_number'] ?? '').toString();
        _businessTypeCtrl.text = (row['business_type'] ?? '').toString();
        _beneficialOwnerNameCtrl.text = (row['beneficial_owner_name'] ?? '')
            .toString();
        _beneficialOwnerIdCtrl.text =
            (row['beneficial_owner_national_id'] ?? '').toString();
        _compliancePhoneCtrl.text =
            (row[widget.personalOnly
                        ? 'personal_contact_phone'
                        : 'compliance_contact_phone'] ??
                    '')
                .toString();
        _complianceEmailCtrl.text = (row['compliance_contact_email'] ?? '')
            .toString();
        _phoneVerified = row['phone_verified'] == true;
        _payoutTermsAccepted = row['payout_terms_accepted_at'] != null;
        _status = (row['status'] ?? 'pending').toString();
        _lastUpdated = row['updated_at']?.toString();

        final kycProfileId = row['id']?.toString();
        if (kycProfileId != null && kycProfileId.isNotEmpty) {
          final document = await _client
              .from('kyc_documents')
              .select('document_url')
              .eq('kyc_profile_id', kycProfileId)
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();
          _documentStoragePath = document?['document_url']?.toString();
          _documentFileName = _documentStoragePath == null
              ? null
              : _documentStoragePath!.split('/').last;
        }
      }
    } catch (_) {
      // Surface via snackbars on submit to keep this screen simple.
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickDocument(ImageSource source) async {
    final file = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 85,
    );

    if (file == null) return;
    final userId = _client.auth.currentUser?.id;
    final pending = _pendingSubmission;
    if (pending != null && userId != null) {
      try {
        final received =
            await _client.rpc(
              'get_kyc_submission_receipt',
              params: {'p_request_id': pending.requestId},
            ) ==
            true;
        if (!mounted) return;
        if (received) {
          await _recovery?.clear(userId);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Your previous submission was received. Refresh before submitting a new document.',
              ),
            ),
          );
          await _loadKyc();
          return;
        }
        await _recovery?.clear(userId);
        _pendingSubmission = null;
        _pendingUploadAvailable = false;
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Reconnect to check your previous submission before choosing another document.',
              ),
            ),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _documentFilePath = file.path;
      _documentFileName = file.name;
      _recoveryMessage = null;
    });
  }

  Future<void> _submissionSucceeded(
    String userId, {
    bool recovered = false,
  }) async {
    try {
      await _recovery?.clear(userId);
    } catch (_) {
      // A stale receipt is safe: the next visit reconciles it with the server.
    }
    _pendingSubmission = null;
    _pendingUploadAvailable = false;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          recovered
              ? 'Your previous KYC submission was received. Review it before making further changes.'
              : 'KYC submitted for compliance review.',
        ),
      ),
    );
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      await _loadKyc();
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);
    String? userId;
    try {
      userId = _client.auth.currentUser?.id;
      if (userId == null || userId.isEmpty) {
        throw Exception('Authentication required to submit KYC.');
      }
      final recovery = _recovery ??= KycSubmissionRecovery(
        await SharedPreferences.getInstance(),
        scope: widget.personalOnly ? 'personal' : 'business',
      );
      final dob = DateTime.tryParse(_dobCtrl.text.trim());
      if (dob == null)
        throw Exception('Invalid date of birth. Use YYYY-MM-DD.');
      if (!widget.personalOnly && !_payoutTermsAccepted) {
        throw Exception(
          'Accept the payout compliance terms before submitting.',
        );
      }
      if (_documentFilePath == null &&
          _documentStoragePath == null &&
          !_pendingUploadAvailable) {
        throw Exception('Upload a KYC document before submitting.');
      }

      var pending = _pendingSubmission;
      if (pending != null) {
        final received =
            await _client.rpc(
              'get_kyc_submission_receipt',
              params: {'p_request_id': pending.requestId},
            ) ==
            true;
        if (received) {
          await _submissionSucceeded(userId, recovered: true);
          return;
        }
      } else {
        String? objectPath;
        if (_documentFilePath != null) {
          final file = File(_documentFilePath!);
          if (!await file.exists())
            throw Exception(
              'Your selected file is no longer available. Please select it again.',
            );
          if (await file.length() > 10 * 1024 * 1024)
            throw Exception('Choose a document smaller than 10 MB.');
          final contentType = _contentTypeFor(_documentFileName ?? '');
          final extension = contentType == 'image/png'
              ? 'png'
              : contentType == 'image/webp'
              ? 'webp'
              : 'jpg';
          objectPath = '$userId/${const Uuid().v4()}.$extension';
        }
        pending = PendingKycSubmission(
          requestId: const Uuid().v4(),
          objectPath: objectPath,
        );
        // Persist only opaque IDs before the upload so an interrupted request
        // can be reconciled without retaining the KYC form or document locally.
        await recovery.save(userId, pending);
        _pendingSubmission = pending;
      }

      final objectPath = pending.objectPath;
      if (objectPath != null) {
        final exists =
            await _client.rpc(
              'kyc_submission_object_exists',
              params: {'p_object_path': objectPath},
            ) ==
            true;
        if (!exists) {
          final localPath = _documentFilePath;
          if (localPath == null || !await File(localPath).exists()) {
            throw Exception(
              'The upload did not finish. Please select your document again.',
            );
          }
          final file = File(localPath);
          if (await file.length() > 10 * 1024 * 1024)
            throw Exception('Choose a document smaller than 10 MB.');
          await _client.storage
              .from('kyc-documents')
              .upload(
                objectPath,
                file,
                fileOptions: FileOptions(
                  contentType: _contentTypeFor(_documentFileName ?? ''),
                  upsert: false,
                ),
              );
        }
        _pendingUploadAvailable = true;
      }

      await _client.rpc(
        widget.personalOnly
            ? 'submit_personal_kyc_idempotent'
            : 'submit_kyc_profile_idempotent',
        params: {
          'p_request_id': pending.requestId,
          'p_payload': {
            'legal_name': _legalNameCtrl.text.trim(),
            'national_id': _nationalIdCtrl.text.trim(),
            'date_of_birth': dob.toIso8601String().substring(0, 10),
            'physical_address': _addressCtrl.text.trim(),
            'document_url': objectPath,
            if (widget.personalOnly)
              'personal_contact_phone': _compliancePhoneCtrl.text.trim(),
            if (!widget.personalOnly)
              'business_registration_number':
                  _businessRegistrationCtrl.text.trim().isEmpty
                  ? null
                  : _businessRegistrationCtrl.text.trim(),
            if (!widget.personalOnly)
              'tax_identification_number': _taxIdCtrl.text.trim().isEmpty
                  ? null
                  : _taxIdCtrl.text.trim(),
            if (!widget.personalOnly)
              'business_type': _businessTypeCtrl.text.trim(),
            if (!widget.personalOnly)
              'beneficial_owner_name': _beneficialOwnerNameCtrl.text.trim(),
            if (!widget.personalOnly)
              'beneficial_owner_national_id': _beneficialOwnerIdCtrl.text
                  .trim(),
            if (!widget.personalOnly)
              'compliance_contact_phone': _compliancePhoneCtrl.text.trim(),
            if (!widget.personalOnly)
              'compliance_contact_email': _complianceEmailCtrl.text.trim(),
            if (!widget.personalOnly)
              'payout_terms_accepted': _payoutTermsAccepted,
            if (!widget.personalOnly)
              'payout_terms_version': 'azampay-payouts-v1',
          },
        },
      );
      await _submissionSucceeded(userId);
    } catch (error) {
      // Never delete an upload here: a timeout can mean the DB committed even
      // when the client did not receive the response.
      final pending = _pendingSubmission;
      if (pending != null && userId != null) {
        try {
          final received =
              await _client.rpc(
                'get_kyc_submission_receipt',
                params: {'p_request_id': pending.requestId},
              ) ==
              true;
          if (received) {
            await _submissionSucceeded(userId, recovered: true);
            return;
          }
        } catch (_) {
          // Retry later with the same request ID; no sensitive form is stored.
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${userMessageForError(error)} Your upload is retained safely; retry or select the document again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  static String _contentTypeFor(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  @override
  void dispose() {
    _legalNameCtrl.dispose();
    _nationalIdCtrl.dispose();
    _dobCtrl.dispose();
    _addressCtrl.dispose();
    _businessRegistrationCtrl.dispose();
    _taxIdCtrl.dispose();
    _businessTypeCtrl.dispose();
    _beneficialOwnerNameCtrl.dispose();
    _beneficialOwnerIdCtrl.dispose();
    _compliancePhoneCtrl.dispose();
    _complianceEmailCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.personalOnly ? 'Personal identity' : 'Manager KYC'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_recoveryMessage != null) ...[
                      Text(_recoveryMessage!),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Chip(label: Text('Status: ${_status.toUpperCase()}')),
                        if (_lastUpdated != null)
                          Chip(
                            label: Text(
                              'Updated: ${_lastUpdated!.substring(0, 10)}',
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _legalNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Legal Name',
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nationalIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'National ID / NIDA',
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _dobCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Date of Birth (YYYY-MM-DD)',
                      ),
                      validator: (v) =>
                          v == null || DateTime.tryParse(v.trim()) == null
                          ? 'Use YYYY-MM-DD'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _addressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Physical Address',
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    FormField<String>(
                      validator: (_) =>
                          _documentFilePath == null &&
                              _documentStoragePath == null &&
                              !_pendingUploadAvailable
                          ? 'Upload a KYC document'
                          : null,
                      builder: (field) {
                        final colorScheme = Theme.of(context).colorScheme;
                        return Card(
                          margin: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            side: BorderSide(
                              color: field.hasError
                                  ? colorScheme.error
                                  : colorScheme.outlineVariant,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    _documentFileName == null
                                        ? Icons.upload_file_outlined
                                        : Icons.description_outlined,
                                  ),
                                  title: const Text('Identity document'),
                                  subtitle: Text(
                                    _pendingUploadAvailable
                                        ? 'Your previous upload is ready to submit.'
                                        : _documentFileName ??
                                              'Choose a clear photo up to 10 MB.',
                                  ),
                                ),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: _isSubmitting
                                          ? null
                                          : () => _pickDocument(
                                              ImageSource.gallery,
                                            ),
                                      icon: const Icon(
                                        Icons.photo_library_outlined,
                                      ),
                                      label: const Text('Choose Photo'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _isSubmitting
                                          ? null
                                          : () => _pickDocument(
                                              ImageSource.camera,
                                            ),
                                      icon: const Icon(
                                        Icons.photo_camera_outlined,
                                      ),
                                      label: const Text('Take Photo'),
                                    ),
                                  ],
                                ),
                                if (field.hasError) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    field.errorText!,
                                    style: TextStyle(color: colorScheme.error),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    if (widget.personalOnly) ...[
                      TextFormField(
                        controller: _compliancePhoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone number (optional)',
                          hintText: '+255700000000',
                          helperText:
                              'A verified number is required before payouts.',
                        ),
                        validator: (value) {
                          final phone = (value ?? '').trim();
                          if (phone.isNotEmpty &&
                              !RegExp(
                                r'^\+[1-9][0-9]{7,14}$',
                              ).hasMatch(phone)) {
                            return 'Include + and the country code';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (!widget.personalOnly) ...[
                      const Divider(height: 32),
                      const Text(
                        'Business & Payout Compliance',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _businessTypeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Business Type',
                          hintText: 'Sole proprietor, company, partnership',
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _businessRegistrationCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Business Registration Number (optional)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _taxIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'TIN (optional)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _beneficialOwnerNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Beneficial Owner Full Name',
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _beneficialOwnerIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Beneficial Owner National ID / NIDA',
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _compliancePhoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Compliance Contact Phone',
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _complianceEmailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Compliance Contact Email',
                        ),
                        validator: (v) {
                          final value = v?.trim() ?? '';
                          if (value.isEmpty) return 'Required';
                          if (!value.contains('@'))
                            return 'Enter a valid email';
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _phoneVerified
                              ? Icons.verified_user_outlined
                              : Icons.pending_actions_outlined,
                        ),
                        title: const Text('Phone verification'),
                        subtitle: Text(
                          _phoneVerified
                              ? 'Verified and recorded by compliance.'
                              : 'Pending compliance verification. Managers cannot self-verify this field.',
                        ),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _payoutTermsAccepted,
                        title: const Text(
                          'I confirm this information is accurate and may be used for payout compliance review.',
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: (v) =>
                            setState(() => _payoutTermsAccepted = v ?? false),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : _submit,
                        child: _isSubmitting
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Submit KYC for Review'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
