import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _payoutPath = '/system-admin/payout-accounts';
const _pageSize = 25;

class _PayoutService {
  final _client = Supabase.instance.client;

  Future<List<Map<String, dynamic>>> fetch({
    String search = '',
    String status = '',
    int offset = 0,
    int limit = _pageSize + 1,
    String? accountId,
  }) async {
    final rows = await _client.rpc(
      'admin_payout_accounts',
      params: {
        'p_search': search,
        'p_status': status,
        'p_offset': offset,
        'p_limit': limit,
        'p_account_id': accountId,
      },
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<void> review(
    Map<String, dynamic> account,
    String status,
    String notes,
  ) async {
    await _client.rpc(
      'admin_review_payout_account',
      params: {
        'p_account_id': account['id'],
        'p_status': status,
        'p_notes': notes.trim(),
        'p_expected_updated_at': account['updated_at'],
      },
    );
  }
}

String _text(dynamic value, {String fallback = '—'}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

class SystemAdminPayoutAccountsScreen extends StatefulWidget {
  const SystemAdminPayoutAccountsScreen({super.key});

  @override
  State<SystemAdminPayoutAccountsScreen> createState() =>
      _SystemAdminPayoutAccountsScreenState();
}

class _SystemAdminPayoutAccountsScreenState
    extends State<SystemAdminPayoutAccountsScreen> {
  final _service = _PayoutService();
  final _searchController = TextEditingController();
  String _search = '';
  String _status = 'pending';
  int _page = 0;
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() => _service.fetch(
    search: _search,
    status: _status,
    offset: _page * _pageSize,
  );

  void _refresh() => setState(() => _future = _load());

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'Payout Accounts',
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
        ),
      ],
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    labelText: 'Search hotel, account holder or ID',
                    suffixIcon: IconButton(
                      tooltip: 'Search',
                      icon: const Icon(Icons.search),
                      onPressed: () => setState(() {
                        _search = _searchController.text.trim();
                        _page = 0;
                        _future = _load();
                      }),
                    ),
                  ),
                  onSubmitted: (value) => setState(() {
                    _search = value.trim();
                    _page = 0;
                    _future = _load();
                  }),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(
                      value: 'approved',
                      child: Text('Approved'),
                    ),
                    DropdownMenuItem(
                      value: 'rejected',
                      child: Text('Rejected'),
                    ),
                    DropdownMenuItem(
                      value: 'suspended',
                      child: Text('Suspended'),
                    ),
                    DropdownMenuItem(value: '', child: Text('All statuses')),
                  ],
                  onChanged: (value) => setState(() {
                    _status = value ?? '';
                    _page = 0;
                    _future = _load();
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: AdminLoadView<List<Map<String, dynamic>>>(
              future: _future,
              onRetry: _refresh,
              builder: (context, rows) {
                final hasNext = rows.length > _pageSize;
                final visible = rows.take(_pageSize).toList();
                return Column(
                  children: [
                    Expanded(
                      child: visible.isEmpty
                          ? const AdminEmptyState(
                              message:
                                  'No payout accounts match these filters.',
                            )
                          : ListView.builder(
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final row = visible[index];
                                return Card(
                                  child: ListTile(
                                    title: Text(
                                      _text(
                                        row['hotel_name'],
                                        fallback: 'Unnamed hotel',
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${_text(row['account_name'])} · ${_text(row['provider_name'])}\nUpdated: ${_text(row['updated_at'])}',
                                    ),
                                    isThreeLine: true,
                                    trailing: AdminStatusChip(
                                      label: _text(row['verification_status']),
                                    ),
                                    onTap: () async {
                                      await context.push(
                                        '$_payoutPath/${row['id']}',
                                      );
                                      if (mounted) _refresh();
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton(
                          onPressed: _page == 0
                              ? null
                              : () => setState(() {
                                  _page--;
                                  _future = _load();
                                }),
                          child: const Text('Previous'),
                        ),
                        Text('Page ${_page + 1}'),
                        TextButton(
                          onPressed: !hasNext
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class SystemAdminPayoutAccountReviewScreen extends StatefulWidget {
  const SystemAdminPayoutAccountReviewScreen({
    super.key,
    required this.accountId,
  });
  final String accountId;

  @override
  State<SystemAdminPayoutAccountReviewScreen> createState() =>
      _SystemAdminPayoutAccountReviewScreenState();
}

class _SystemAdminPayoutAccountReviewScreenState
    extends State<SystemAdminPayoutAccountReviewScreen> {
  final _service = _PayoutService();
  final _notes = TextEditingController();
  late Future<List<Map<String, dynamic>>> _future = _load();
  bool _submitting = false;

  Future<List<Map<String, dynamic>>> _load() =>
      _service.fetch(accountId: widget.accountId, limit: 1);
  void _refresh() => setState(() => _future = _load());

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _review(Map<String, dynamic> row, String status) async {
    if (_submitting) return;
    final reason = _notes.text.trim();
    if ((status == 'rejected' || status == 'suspended') && reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a reason for this decision.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          '${status[0].toUpperCase()}${status.substring(1)} payout account?',
        ),
        content: Text(
          'Apply this decision to ${_text(row['hotel_name'])}? This does not send a payout.',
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
    if (confirmed != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      await _service.review(row, status, reason);
      if (!mounted) return;
      _notes.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Payout account marked $status.')));
      _refresh();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save decision: $error')),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: 'Payout Account Review',
      actions: [
        IconButton(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
        ),
      ],
      child: AdminLoadView<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _refresh,
        builder: (context, rows) {
          if (rows.isEmpty)
            return const AdminEmptyState(message: 'Payout account not found.');
          final row = rows.first;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go(_payoutPath);
                    }
                  },
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Payout accounts'),
                ),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _text(row['hotel_name']),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      AdminStatusChip(label: _text(row['verification_status'])),
                      AdminInfoRow(
                        label: 'Hotel ID',
                        value: _text(row['hotel_id']),
                      ),
                      AdminInfoRow(
                        label: 'Manager ID',
                        value: _text(row['manager_user_id']),
                      ),
                      AdminInfoRow(
                        label: 'Manager KYC',
                        value: _text(
                          row['kyc_status'],
                          fallback: 'Not submitted',
                        ),
                      ),
                      AdminInfoRow(
                        label: 'Account holder',
                        value: _text(row['account_name']),
                      ),
                      AdminInfoRow(
                        label: 'Provider',
                        value: _text(row['provider_name']),
                      ),
                      AdminInfoRow(
                        label: 'Type',
                        value: _text(row['provider_type']),
                      ),
                      AdminInfoRow(
                        label: 'Destination',
                        value: _text(row['destination_masked']),
                      ),
                      AdminInfoRow(
                        label: 'Currency',
                        value: _text(row['currency']),
                      ),
                      AdminInfoRow(
                        label: 'Country',
                        value: _text(row['country_code']),
                      ),
                      AdminInfoRow(
                        label: 'Updated',
                        value: _text(row['updated_at']),
                      ),
                      AdminInfoRow(
                        label: 'Last reviewer',
                        value: _text(row['verified_by']),
                      ),
                      AdminInfoRow(
                        label: 'Previous notes',
                        value: _text(row['verification_notes']),
                      ),
                      if (row['manager_user_id'] != null)
                        TextButton.icon(
                          onPressed: () => context.push(
                            '/system-admin/kyc/${row['manager_user_id']}',
                          ),
                          icon: const Icon(Icons.verified_user_outlined),
                          label: const Text('View manager KYC'),
                        ),
                    ],
                  ),
                ),
              ),
              const AdminSectionTitle(title: 'Decision'),
              const Text(
                'Approval allows this account to satisfy the payout-account review requirement. Other payout checks still apply.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText:
                      'Decision notes (required for rejection or suspension)',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _submitting
                        ? null
                        : () => _review(row, 'approved'),
                    child: const Text('Approve'),
                  ),
                  OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => _review(row, 'rejected'),
                    child: const Text('Reject'),
                  ),
                  OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => _review(row, 'suspended'),
                    child: const Text('Suspend'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
