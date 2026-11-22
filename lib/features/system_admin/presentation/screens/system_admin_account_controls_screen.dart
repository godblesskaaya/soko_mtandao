import 'package:flutter/material.dart';
import 'package:soko_mtandao/features/system_admin/data/system_admin_service.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SystemAdminAccountControlsScreen extends StatefulWidget {
  const SystemAdminAccountControlsScreen({super.key});

  @override
  State<SystemAdminAccountControlsScreen> createState() =>
      _SystemAdminAccountControlsScreenState();
}

class _SystemAdminAccountControlsScreenState
    extends State<SystemAdminAccountControlsScreen> {
  static const _pageSize = 25;
  final _client = Supabase.instance.client;
  final _service = SystemAdminService();
  final _searchController = TextEditingController();
  final _reasonController = TextEditingController();
  late Future<List<AdminRow>> _accounts = _searchAccounts();
  Future<List<AdminRow>>? _history;
  AdminRow? _selected;
  String _query = '';
  int _page = 0;
  int _historyPage = 0;
  bool _frozenOnly = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _searchController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<List<AdminRow>> _searchAccounts() async {
    final rows = await _client.rpc(
      'admin_search_accounts',
      params: {
        'p_query': _query,
        'p_offset': _page * _pageSize,
        'p_limit': _pageSize + 1,
        'p_frozen_only': _frozenOnly,
      },
    );
    return List<AdminRow>.from(rows as List);
  }

  Future<List<AdminRow>> _loadHistory(String userId) async {
    final rows = await _client
        .from('audit_log')
        .select('id,actor_user_id,payload,created_at')
        .eq('entity_type', 'user')
        .eq('entity_id', userId)
        .eq('event_type', 'account_freeze_changed')
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .range(_historyPage * _pageSize, (_historyPage + 1) * _pageSize);
    return List<AdminRow>.from(rows);
  }

  void _refresh() {
    setState(() {
      _accounts = _searchAccounts();
      _selected = null;
      _history = null;
    });
  }

  void _select(AdminRow account) {
    setState(() {
      _selected = account;
      _historyPage = 0;
      _reasonController.clear();
      _history = _loadHistory(account['user_id'].toString());
    });
  }

  Future<void> _setFreeze() async {
    final account = _selected;
    if (account == null || _isSubmitting) return;
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a reason for this action.')),
      );
      return;
    }
    final shouldFreeze = account['is_frozen'] != true;
    final action = shouldFreeze ? 'Freeze' : 'Unfreeze';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$action account?'),
        content: Text(
          '$action ${_identity(account)}\nUser ID: ${account['user_id']}\n\nReason: $reason',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isSubmitting = true);
    try {
      await _service.setAccountFreeze(
        userId: account['user_id'].toString(),
        isFrozen: shouldFreeze,
        reason: reason,
      );
      if (!mounted) return;
      _reasonController.clear();
      setState(() {
        _selected = {...account, 'is_frozen': shouldFreeze};
        _accounts = _searchAccounts();
        _historyPage = 0;
        _history = _loadHistory(account['user_id'].toString());
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(shouldFreeze ? 'Account frozen.' : 'Account unfrozen.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
      // A concurrent change may have made the displayed account stale.
      setState(() {
        _selected = null;
        _history = null;
        _accounts = _searchAccounts();
      });
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return AdminPage(
      title: 'Account Controls',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _isSubmitting ? null : _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _searchController,
            enabled: !_isSubmitting,
            decoration: InputDecoration(
              labelText: 'Search name, email, phone or user ID',
              suffixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: _runSearch,
              ),
            ),
            onSubmitted: (_) => _runSearch(),
          ),
          SwitchListTile(
            title: const Text('Frozen accounts only'),
            value: _frozenOnly,
            onChanged: _isSubmitting
                ? null
                : (value) {
                    setState(() => _frozenOnly = value);
                    _runSearch();
                  },
          ),
          const SizedBox(height: 12),
          AdminLoadView<List<AdminRow>>(
            future: _accounts,
            onRetry: _refresh,
            builder: (context, rows) {
              if (rows.isEmpty) return const Text('No matching accounts.');
              final visible = rows.take(_pageSize);
              return Column(
                children: [
                  ...visible.map(
                    (row) => Card(
                      child: ListTile(
                        title: Text(_identity(row)),
                        subtitle: Text(
                          '${_text(row['email'])} · ${_text(row['phone'])}\n${row['user_id']}',
                        ),
                        isThreeLine: true,
                        trailing: AdminStatusChip(
                          label: row['is_frozen'] == true ? 'frozen' : 'active',
                        ),
                        selected: selected?['user_id'] == row['user_id'],
                        onTap: _isSubmitting ? null : () => _select(row),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: _isSubmitting || _page == 0
                            ? null
                            : () => _changePage(-1),
                        child: const Text('Previous'),
                      ),
                      Text('Page ${_page + 1}'),
                      TextButton(
                        onPressed: _isSubmitting || rows.length <= _pageSize
                            ? null
                            : () => _changePage(1),
                        child: const Text('Next'),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          if (selected != null) ...[
            const AdminSectionTitle(title: 'Selected account'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _identity(selected),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    AdminInfoRow(
                      label: 'User ID',
                      value: _text(selected['user_id']),
                    ),
                    AdminInfoRow(
                      label: 'Email',
                      value: _text(selected['email']),
                    ),
                    AdminInfoRow(
                      label: 'Phone',
                      value: _text(selected['phone']),
                    ),
                    AdminInfoRow(
                      label: 'Status',
                      value: selected['is_frozen'] == true
                          ? 'Frozen'
                          : 'Active',
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _reasonController,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Reason (required)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _isSubmitting ? null : _setFreeze,
                      icon: Icon(
                        selected['is_frozen'] == true
                            ? Icons.lock_open
                            : Icons.lock,
                      ),
                      label: Text(
                        selected['is_frozen'] == true
                            ? 'Unfreeze account'
                            : 'Freeze account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const AdminSectionTitle(title: 'Account freeze history'),
            AdminLoadView<List<AdminRow>>(
              future: _history!,
              onRetry: () => _changeHistoryPage(0),
              builder: (context, rows) {
                if (rows.isEmpty)
                  return const Text('No recorded freeze actions.');
                return Column(
                  children: [
                    ...rows.take(_pageSize).map((row) {
                      final payload = row['payload'] is Map
                          ? Map<String, dynamic>.from(row['payload'] as Map)
                          : <String, dynamic>{};
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          payload['is_frozen'] == true
                              ? 'Account frozen'
                              : 'Account unfrozen',
                        ),
                        subtitle: Text(
                          'Reason: ${_text(payload['reason'])}\nBy: ${_text(row['actor_user_id'])} · ${_text(row['created_at'])}',
                        ),
                        isThreeLine: true,
                      );
                    }),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: _historyPage == 0
                              ? null
                              : () => _changeHistoryPage(-1),
                          child: const Text('Previous'),
                        ),
                        Text('History page ${_historyPage + 1}'),
                        TextButton(
                          onPressed: rows.length <= _pageSize
                              ? null
                              : () => _changeHistoryPage(1),
                          child: const Text('Next'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  void _runSearch() {
    setState(() {
      _query = _searchController.text.trim();
      _page = 0;
      _selected = null;
      _history = null;
      _accounts = _searchAccounts();
    });
  }

  void _changePage(int delta) {
    setState(() {
      _page += delta;
      _selected = null;
      _history = null;
      _accounts = _searchAccounts();
    });
  }

  void _changeHistoryPage(int delta) {
    final selected = _selected;
    if (selected == null) return;
    setState(() {
      _historyPage += delta;
      _history = _loadHistory(selected['user_id'].toString());
    });
  }

  String _identity(AdminRow row) {
    final name = _text(row['display_name'], fallback: '');
    return name.isEmpty
        ? _text(row['email'], fallback: 'Unnamed account')
        : name;
  }

  String _text(dynamic value, {String fallback = '—'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }
}
