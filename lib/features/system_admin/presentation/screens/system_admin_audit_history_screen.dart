import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _pageSize = 25;

/// Legacy audit data could have been created by clients before access was
/// restricted; event names alone cannot establish a trustworthy origin.
String adminAuditOriginLabel(String eventType) =>
    eventType.startsWith('client_reported_')
    ? 'Client-reported · unverified'
    : 'Origin not verified';

String _value(dynamic value, {String fallback = '—'}) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

class SystemAdminAuditHistoryScreen extends StatefulWidget {
  const SystemAdminAuditHistoryScreen({super.key});

  @override
  State<SystemAdminAuditHistoryScreen> createState() =>
      _SystemAdminAuditHistoryScreenState();
}

class _SystemAdminAuditHistoryScreenState
    extends State<SystemAdminAuditHistoryScreen> {
  final _search = TextEditingController();
  String _query = '';
  int _page = 0;
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await Supabase.instance.client.rpc(
      'admin_audit_history',
      params: {
        'p_search': _query,
        'p_offset': _page * _pageSize,
        'p_limit': _pageSize + 1,
      },
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _refresh() => setState(() => _future = _load());

  void _submit(String value) => setState(() {
    _query = value.trim();
    _page = 0;
    _future = _load();
  });

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Audit history',
    actions: [
      IconButton(
        tooltip: 'Refresh',
        onPressed: _refresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go('/system-admin/compliance'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back'),
                ),
              ),
              const Text(
                'Historical entries may have been supplied by clients and their origin cannot be verified. Client-reported events are identified below.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                onSubmitted: _submit,
                decoration: InputDecoration(
                  labelText: 'Search actor, action, target or reason',
                  suffixIcon: IconButton(
                    tooltip: 'Search',
                    icon: const Icon(Icons.search),
                    onPressed: () => _submit(_search.text),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AdminLoadView<List<Map<String, dynamic>>>(
            future: _future,
            onRetry: _refresh,
            builder: (context, rows) => Column(
              children: [
                Expanded(
                  child: rows.isEmpty
                      ? const AdminEmptyState(
                          message: 'No audit events match this search.',
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: rows.length > _pageSize
                              ? _pageSize
                              : rows.length,
                          itemBuilder: (context, index) {
                            final row = rows[index];
                            final event = _value(row['event_type']);
                            final actor = _value(
                              row['actor_user_id'],
                              fallback: 'Unknown or system',
                            );
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      event,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    Text(adminAuditOriginLabel(event)),
                                    AdminInfoRow(
                                      label: 'Time',
                                      value: _value(row['created_at']),
                                    ),
                                    AdminInfoRow(label: 'Actor', value: actor),
                                    AdminInfoRow(
                                      label: 'Target',
                                      value:
                                          '${_value(row['entity_type'])}: ${_value(row['entity_id'])}',
                                    ),
                                    AdminInfoRow(
                                      label: 'Reason',
                                      value: _value(
                                        row['reason'],
                                        fallback: 'Not recorded',
                                      ),
                                    ),
                                    AdminInfoRow(
                                      label: 'Event ID',
                                      value: _value(row['id']),
                                    ),
                                  ],
                                ),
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
                      onPressed: rows.length <= _pageSize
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
            ),
          ),
        ),
      ],
    ),
  );
}
