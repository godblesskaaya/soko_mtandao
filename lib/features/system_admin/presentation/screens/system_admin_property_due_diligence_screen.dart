import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:soko_mtandao/router/route_names.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const _queuePath = '/system-admin/properties';
const _pageSize = 20;
String _text(dynamic value) =>
    value?.toString().trim().isNotEmpty == true ? value.toString() : '—';

class SystemAdminPropertyQueueScreen extends StatefulWidget {
  const SystemAdminPropertyQueueScreen({super.key});
  @override
  State<SystemAdminPropertyQueueScreen> createState() =>
      _SystemAdminPropertyQueueScreenState();
}

class _SystemAdminPropertyQueueScreenState
    extends State<SystemAdminPropertyQueueScreen> {
  int _page = 0;
  late Future<List<Map<String, dynamic>>> _future = _fetch();
  Future<List<Map<String, dynamic>>> _fetch() async {
    final rows = await Supabase.instance.client.rpc(
      'list_property_due_diligence',
      params: {'p_offset': _page * _pageSize, 'p_limit': _pageSize + 1},
    );
    return List<Map<String, dynamic>>.from(
      (rows as List).map((row) => Map<String, dynamic>.from(row as Map)),
    );
  }

  void _refresh() => setState(() => _future = _fetch());
  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Property reviews',
    actions: [
      IconButton(
        tooltip: 'Refresh',
        onPressed: _refresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: Column(
      children: [
        Expanded(
          child: AdminLoadView<List<Map<String, dynamic>>>(
            future: _future,
            onRetry: _refresh,
            builder: (context, rows) {
              if (rows.isEmpty)
                return const AdminEmptyState(message: 'No properties found.');
              return ListView.builder(
                itemCount: rows.length > _pageSize ? _pageSize : rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i];
                  return ListTile(
                    title: Text(_text(row['hotel_name'])),
                    subtitle: Text('Manager: ${_text(row['manager_user_id'])}'),
                    trailing: AdminStatusChip(label: _text(row['status'])),
                    onTap: () async {
                      await context.push('$_queuePath/${row['hotel_id']}');
                      if (mounted) _refresh();
                    },
                  );
                },
              );
            },
          ),
        ),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snapshot) => Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _page == 0
                    ? null
                    : () => setState(() {
                        _page--;
                        _future = _fetch();
                      }),
                child: const Text('Previous'),
              ),
              Text('Page ${_page + 1}'),
              TextButton(
                onPressed: (snapshot.data?.length ?? 0) <= _pageSize
                    ? null
                    : () => setState(() {
                        _page++;
                        _future = _fetch();
                      }),
                child: const Text('Next'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class SystemAdminPropertyReviewScreen extends StatefulWidget {
  const SystemAdminPropertyReviewScreen({super.key, required this.hotelId});
  final String hotelId;
  @override
  State<SystemAdminPropertyReviewScreen> createState() =>
      _SystemAdminPropertyReviewScreenState();
}

class _SystemAdminPropertyReviewScreenState
    extends State<SystemAdminPropertyReviewScreen> {
  final _client = Supabase.instance.client;
  final _method = TextEditingController();
  final _reference = TextEditingController();
  final _internal = TextEditingController();
  final _applicant = TextEditingController();
  bool _busy = false;
  late Future<List<dynamic>> _future = _fetch();
  Future<List<dynamic>> _fetch() => Future.wait<dynamic>([
    _client.rpc(
      'get_property_due_diligence',
      params: {'p_hotel_id': widget.hotelId},
    ),
    _client.rpc(
      'get_property_authority_evidence',
      params: {'p_hotel_id': widget.hotelId},
    ),
    _client
        .from('hotels')
        .select(
          'name,address,city,region,country,phone_number,email,total_rooms,manager_user_id,is_active',
        )
        .eq('id', widget.hotelId)
        .single(),
  ]);
  void _refresh() => setState(() => _future = _fetch());
  @override
  void dispose() {
    _method.dispose();
    _reference.dispose();
    _internal.dispose();
    _applicant.dispose();
    super.dispose();
  }

  Future<void> _openDocument(String path) async {
    try {
      final url = await _client.storage
          .from('kyc-documents')
          .createSignedUrl(path, 60);
      if (!await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      ))
        throw Exception('Unable to open');
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open this evidence. Please retry.'),
          ),
        );
    }
  }

  Future<void> _review(String decision, dynamic version) async {
    if (_busy) return;
    if (decision == 'approved' &&
        (_method.text.trim().isEmpty ||
            _reference.text.trim().isEmpty ||
            _internal.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Approval requires the verification method, evidence reference and internal notes.',
          ),
        ),
      );
      return;
    }
    if (decision != 'approved' && _applicant.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter feedback for the applicant.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm review'),
        content: Text('Set this property review to $decision?'),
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
    if (!mounted || confirmed != true || _busy) return;
    setState(() => _busy = true);
    try {
      await _client.rpc(
        'review_property_due_diligence',
        params: {
          'p_hotel_id': widget.hotelId,
          'p_decision': decision,
          'p_method': _method.text.trim(),
          'p_evidence_reference': _reference.text.trim(),
          'p_internal_notes': _internal.text.trim(),
          'p_applicant_message': _applicant.text.trim(),
          'p_expected_version': version,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Property review saved.')));
      _refresh();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save. The record may have changed or required evidence may be missing. Refresh and review it again.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Property review',
    actions: [
      IconButton(
        tooltip: 'Refresh',
        onPressed: _busy ? null : _refresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: AdminLoadView<List<dynamic>>(
      future: _future,
      onRetry: _refresh,
      builder: (context, result) {
        final row = Map<String, dynamic>.from(result[0] as Map);
        final evidence = List<Map<String, dynamic>>.from(
          (result[1] as List).map((e) => Map<String, dynamic>.from(e as Map)),
        );
        final hotel = Map<String, dynamic>.from(result[2] as Map);
        final owners = row['beneficial_owners'] is List
            ? row['beneficial_owners'] as List
            : const [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go(_queuePath),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back'),
              ),
            ),
            AdminInfoRow(label: 'Hotel ID', value: widget.hotelId),
            AdminInfoRow(label: 'Property', value: _text(hotel['name'])),
            AdminInfoRow(label: 'Address', value: _text(hotel['address'])),
            AdminInfoRow(
              label: 'City / region',
              value: '${_text(hotel['city'])} / ${_text(hotel['region'])}',
            ),
            AdminInfoRow(label: 'Country', value: _text(hotel['country'])),
            AdminInfoRow(label: 'Phone', value: _text(hotel['phone_number'])),
            AdminInfoRow(label: 'Email', value: _text(hotel['email'])),
            AdminInfoRow(label: 'Rooms', value: _text(hotel['total_rooms'])),
            AdminInfoRow(
              label: 'Manager',
              value: _text(hotel['manager_user_id']),
            ),
            if (hotel['manager_user_id'] != null)
              TextButton.icon(
                onPressed: () => context.push(
                  '${RouteNames.systemAdminKycQueue}/${hotel['manager_user_id']}',
                ),
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text('Review manager identity'),
              ),
            AdminInfoRow(label: 'Status', value: _text(row['status'])),
            AdminInfoRow(
              label: 'Relationship',
              value: _text(row['relationship']),
            ),
            AdminInfoRow(
              label: 'Authority',
              value: _text(row['authority_summary']),
            ),
            const AdminSectionTitle(title: 'Declared beneficial owners'),
            if (owners.isEmpty) const Text('No owners declared.'),
            for (final owner in owners.whereType<Map>())
              Card(
                child: ListTile(
                  title: Text(_text(owner['name'])),
                  subtitle: Text(
                    '${_text(owner['entity_type'])}\nControl: ${_text(owner['control_description'])}\nIdentifier: ${_text(owner['identifier'])}',
                  ),
                  isThreeLine: true,
                ),
              ),
            const AdminSectionTitle(title: 'Supporting evidence'),
            if (evidence.isEmpty) const Text('No evidence attached.'),
            for (final item in evidence)
              ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text(_text(item['evidence_type'])),
                subtitle: Text('Attached: ${_text(item['attached_at'])}'),
                trailing: const Icon(Icons.open_in_new),
                onTap: item['object_path'] == null
                    ? null
                    : () => _openDocument(item['object_path'].toString()),
              ),
            const AdminSectionTitle(title: 'Previous review'),
            AdminInfoRow(label: 'Method', value: _text(row['review_method'])),
            AdminInfoRow(
              label: 'Reference',
              value: _text(row['review_evidence_reference']),
            ),
            AdminInfoRow(label: 'Reviewer', value: _text(row['reviewed_by'])),
            AdminInfoRow(
              label: 'Internal notes',
              value: _text(row['internal_notes']),
            ),
            AdminInfoRow(
              label: 'Applicant feedback',
              value: _text(row['applicant_message']),
            ),
            const AdminSectionTitle(title: 'Record a decision'),
            const Text(
              'Declarations and attachments are not verification. Record the method and evidence reviewed.',
            ),
            TextField(
              controller: _method,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Verification method',
              ),
            ),
            TextField(
              controller: _reference,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Evidence reference',
              ),
            ),
            TextField(
              controller: _internal,
              enabled: !_busy,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Internal notes'),
            ),
            TextField(
              controller: _applicant,
              enabled: !_busy,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Feedback visible to applicant',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _review('approved', row['version']),
                  child: const Text('Approve'),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _review('needs_information', row['version']),
                  child: const Text('Request information'),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _review('rejected', row['version']),
                  child: const Text('Reject'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
