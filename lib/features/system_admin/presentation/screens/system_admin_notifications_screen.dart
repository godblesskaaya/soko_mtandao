import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Personal in-app inbox for important dispute and refund activity.
class SystemAdminNotificationsScreen extends StatefulWidget {
  const SystemAdminNotificationsScreen({super.key});

  @override
  State<SystemAdminNotificationsScreen> createState() =>
      _SystemAdminNotificationsScreenState();
}

class _SystemAdminNotificationsScreenState
    extends State<SystemAdminNotificationsScreen> {
  static const _pageSize = 25;
  final _client = Supabase.instance.client;
  int _offset = 0;
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await _client.rpc(
      'admin_case_inbox',
      params: {'p_offset': _offset, 'p_limit': _pageSize + 1},
    );
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _refresh() => setState(() => _future = _load());

  Future<void> _open(Map<String, dynamic> row) async {
    try {
      await _client.rpc(
        'mark_admin_case_notification_read',
        params: {'p_notification_id': row['notification_id']},
      );
      if (!mounted) return;
      final type = row['case_type']?.toString();
      final id = row['case_id']?.toString();
      if (id == null || (type != 'refund' && type != 'dispute')) {
        throw StateError('Notification has no valid case.');
      }
      _refresh();
      context.push(
        '/system-admin/${type == 'refund' ? 'refunds' : 'disputes'}/$id',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the notification. Please retry.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Notifications',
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
        final visible = rows.take(_pageSize).toList();
        return Column(
          children: [
            Expanded(
              child: visible.isEmpty
                  ? const AdminEmptyState(
                      message: 'No notifications on this page.',
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final row = visible[index];
                        final type = row['case_type'] == 'refund'
                            ? 'Refund'
                            : 'Dispute';
                        final event = row['event_type'] == 'created'
                            ? 'New $type case'
                            : '$type marked ${row['new_status'] ?? 'updated'}';
                        final unread = row['read_at'] == null;
                        return ListTile(
                          leading: Icon(
                            unread
                                ? Icons.notifications_active_outlined
                                : Icons.notifications_none,
                          ),
                          title: Text(
                            event,
                            style: TextStyle(
                              fontWeight: unread
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          subtitle: Text(
                            '${row['created_at'] ?? ''}\nCase: ${row['case_id'] ?? '-'}'
                            '${row['case_type'] == 'dispute' && row['event_type'] == 'created' ? '\nAdditional new disputes for this booking may be grouped; check the dispute queue.' : ''}',
                          ),
                          isThreeLine: true,
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _open(row),
                        );
                      },
                    ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: _offset == 0
                      ? null
                      : () {
                          setState(() {
                            _offset -= _pageSize;
                            _future = _load();
                          });
                        },
                  child: const Text('Previous'),
                ),
                Text('Page ${_offset ~/ _pageSize + 1}'),
                TextButton(
                  onPressed: rows.length <= _pageSize
                      ? null
                      : () {
                          setState(() {
                            _offset += _pageSize;
                            _future = _load();
                          });
                        },
                  child: const Text('Next'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
