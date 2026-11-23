import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/data/system_admin_service.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_kyc_business_info.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:soko_mtandao/router/route_names.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class SystemAdminKycReviewScreen extends StatefulWidget {
  final String userId;

  const SystemAdminKycReviewScreen({super.key, required this.userId});

  @override
  State<SystemAdminKycReviewScreen> createState() =>
      _SystemAdminKycReviewScreenState();
}

class _SystemAdminKycReviewScreenState
    extends State<SystemAdminKycReviewScreen> {
  final _service = SystemAdminService();
  final _notesController = TextEditingController();
  late Future<AdminRow?> _future = _service.fetchKycProfile(widget.userId);
  bool _isSubmitting = false;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _future = _service.fetchKycProfile(widget.userId);
    });
  }

  Future<void> _setStatus(
    String status,
    String previousNotes,
    dynamic version,
  ) async {
    if (_isSubmitting) return;
    final notes = _notesController.text.trim();
    if ((status == 'rejected' || status == 'suspended') && notes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a reason for this decision.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm KYC decision'),
        content: Text('Mark this user’s KYC as $status?'),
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
    if (confirmed != true || !mounted || _isSubmitting) return;

    try {
      setState(() => _isSubmitting = true);
      await Supabase.instance.client.rpc(
        'admin_review_kyc',
        params: {
          'p_user_id': widget.userId,
          'p_status': status,
          'p_notes': notes.isEmpty ? previousNotes : notes,
          'p_expected_updated_at': version,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('KYC marked $status.')));
      _notesController.clear();
      _refresh();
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

  Future<void> _openDocument(String path) async {
    if (path.isEmpty || Uri.tryParse(path)?.hasScheme == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This document has an unsupported storage reference.'),
        ),
      );
      return;
    }
    try {
      final url = await Supabase.instance.client.storage
          .from('kyc-documents')
          .createSignedUrl(path, 60);
      if (!await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        throw Exception('Could not open the document on this device.');
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open the document. Check access and try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'KYC Detail',
      actions: [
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
            return const AdminEmptyState(message: 'KYC profile not found.');
          }

          final documents = List<Map<String, dynamic>>.from(
            row['kyc_documents'] as List? ?? const [],
          );
          final previousNotes = _text(row['review_notes'], fallback: '');
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go(RouteNames.systemAdminKycQueue),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back'),
                ),
              ),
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
                              _text(
                                row['legal_name'],
                                fallback: 'Unnamed user',
                              ),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          AdminStatusChip(
                            label: _text(row['status'], fallback: 'pending'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      AdminInfoRow(label: 'User id', value: widget.userId),
                      AdminInfoRow(
                        label: 'National ID',
                        value: _text(row['national_id']),
                      ),
                      AdminInfoRow(
                        label: 'Date of birth',
                        value: _text(row['date_of_birth']),
                      ),
                      AdminInfoRow(
                        label: 'Address',
                        value: _text(row['physical_address']),
                      ),
                      AdminInfoRow(
                        label: 'Phone verified',
                        value: (row['phone_verified'] == true).toString(),
                      ),
                      AdminInfoRow(
                        label: 'Submitted',
                        value: _text(row['submitted_at']),
                      ),
                      AdminInfoRow(
                        label: 'Updated',
                        value: _text(row['updated_at']),
                      ),
                      AdminInfoRow(
                        label: 'Reviewed by',
                        value: _text(row['reviewed_by']),
                      ),
                    ],
                  ),
                ),
              ),
              AdminKycBusinessInfo(row: row),
              const AdminSectionTitle(title: 'Documents'),
              if (documents.isEmpty)
                const Text('No documents attached.')
              else
                ...documents.map(
                  (doc) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.description_outlined),
                    title: Text(_text(doc['document_type'])),
                    subtitle: Text('Submitted: ${_text(doc['created_at'])}'),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () =>
                        _openDocument(_text(doc['document_url'], fallback: '')),
                  ),
                ),
              if (previousNotes.isNotEmpty) ...[
                const AdminSectionTitle(title: 'Previous review notes'),
                Text(previousNotes),
              ],
              const AdminSectionTitle(title: 'Decision notes'),
              TextField(
                controller: _notesController,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Admin notes',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _isSubmitting
                        ? null
                        : () => _setStatus(
                            'approved',
                            previousNotes,
                            row['updated_at'],
                          ),
                    icon: const Icon(Icons.check),
                    label: const Text('Approve'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isSubmitting
                        ? null
                        : () => _setStatus(
                            'rejected',
                            previousNotes,
                            row['updated_at'],
                          ),
                    icon: const Icon(Icons.close),
                    label: const Text('Reject'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isSubmitting
                        ? null
                        : () => _setStatus(
                            'suspended',
                            previousNotes,
                            row['updated_at'],
                          ),
                    icon: const Icon(Icons.block),
                    label: const Text('Suspend'),
                  ),
                ],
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
