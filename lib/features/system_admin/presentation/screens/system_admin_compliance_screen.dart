import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/data/system_admin_service.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SystemAdminComplianceScreen extends StatefulWidget {
  const SystemAdminComplianceScreen({super.key});
  @override
  State<SystemAdminComplianceScreen> createState() =>
      _SystemAdminComplianceScreenState();
}

class _SystemAdminComplianceScreenState
    extends State<SystemAdminComplianceScreen> {
  final _service = SystemAdminService();
  final _retentionController = TextEditingController();
  final _refundSearchController = TextEditingController();
  final _eventSearchController = TextEditingController();
  static const _pageSize = 20;
  String _refundSearch = '';
  String _eventSearch = '';
  String _refundStatus = 'all';
  int _refundPage = 0;
  int _eventPage = 0;
  late Future<int> _retention = _service.fetchRetentionDays();
  late Future<List<AdminRow>> _refunds = _loadRefunds();
  late Future<List<AdminRow>> _events = _loadEvents();
  bool _submitting = false;

  Future<List<AdminRow>> _loadRefunds() async {
    final rows = await Supabase.instance.client.rpc(
      'admin_refund_queue',
      params: {
        'p_search': _refundSearch,
        'p_status': _refundStatus,
        'p_offset': _refundPage * _pageSize,
        'p_limit': _pageSize + 1,
      },
    );
    return List<AdminRow>.from(rows);
  }

  Future<List<AdminRow>> _loadEvents() async {
    final rows = await Supabase.instance.client.rpc(
      'admin_investigation_queue',
      params: {
        'p_search': _eventSearch,
        'p_offset': _eventPage * _pageSize,
        'p_limit': _pageSize + 1,
      },
    );
    return List<AdminRow>.from(rows);
  }

  @override
  void dispose() {
    _retentionController.dispose();
    _refundSearchController.dispose();
    _eventSearchController.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {
    _retention = _service.fetchRetentionDays();
    _refunds = _loadRefunds();
    _events = _loadEvents();
  });

  Future<void> _saveRetention() async {
    final days = int.tryParse(_retentionController.text.trim());
    if (days == null || days < 30) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Retention must be at least 30 days.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change audit retention?'),
        content: Text('Set audit log retention to $days days?'),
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
      await _service.setRetentionDays(days);
      final actual = await _service.fetchRetentionDays();
      if (!mounted) return;
      _retentionController.text = '$actual';
      setState(() => _retention = Future.value(actual));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Retention policy updated.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update retention: $error')),
        );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    title: 'Compliance & Risk',
    actions: [
      IconButton(
        tooltip: 'Refresh',
        onPressed: _refresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => context.go('/system-admin/audit'),
            icon: const Icon(Icons.history),
            label: const Text('Open audit history'),
          ),
        ),
        const AdminSectionTitle(title: 'Audit retention'),
        AdminLoadView<int>(
          future: _retention,
          onRetry: _refresh,
          builder: (context, days) => Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Current policy: $days days. Minimum: 30 days.'),
                  TextField(
                    controller: _retentionController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'New retention days',
                      hintText: '$days',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _submitting ? null : _saveRetention,
                    child: const Text('Update retention'),
                  ),
                ],
              ),
            ),
          ),
        ),
        const AdminSectionTitle(title: 'Refund SLA tracker'),
        TextField(
          controller: _refundSearchController,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _applyRefundSearch(),
          decoration: InputDecoration(
            labelText: 'Search refund, booking or payment ID',
            suffixIcon: IconButton(
              tooltip: 'Search refunds',
              icon: const Icon(Icons.search),
              onPressed: _applyRefundSearch,
            ),
          ),
        ),
        DropdownButtonFormField<String>(
          value: _refundStatus,
          decoration: const InputDecoration(labelText: 'Refund status'),
          items: const [
            DropdownMenuItem(value: 'all', child: Text('All refunds')),
            DropdownMenuItem(value: 'breached', child: Text('SLA breached')),
            DropdownMenuItem(value: 'pending', child: Text('Pending')),
            DropdownMenuItem(value: 'processed', child: Text('Processed')),
            DropdownMenuItem(value: 'failed', child: Text('Failed')),
          ],
          onChanged: (value) => setState(() {
            _refundStatus = value ?? 'all';
            _refundPage = 0;
            _refunds = _loadRefunds();
          }),
        ),
        AdminLoadView<List<AdminRow>>(
          future: _refunds,
          onRetry: _refresh,
          builder: (context, rows) {
            return Column(
              children: [
                if (rows.isEmpty) const Text('No refunds match these filters.'),
                ...rows
                    .take(_pageSize)
                    .map(
                      (row) => ListTile(
                        leading: Icon(
                          row['is_breached'] == true
                              ? Icons.timer_off_outlined
                              : Icons.timer_outlined,
                        ),
                        title: Text('Refund ${_text(row['id'])}'),
                        subtitle: Text(
                          'Booking: ${_text(row['booking_id'])}\nDue: ${_text(row['sla_due_at'])}',
                        ),
                        isThreeLine: true,
                        trailing: AdminStatusChip(
                          label: row['is_breached'] == true
                              ? 'breached'
                              : _text(row['status']),
                        ),
                        onTap: () =>
                            context.push('/system-admin/refunds/${row['id']}'),
                      ),
                    ),
                _pagination(
                  _refundPage,
                  rows.length > _pageSize,
                  (page) => setState(() {
                    _refundPage = page;
                    _refunds = _loadRefunds();
                  }),
                ),
              ],
            );
          },
        ),
        const AdminSectionTitle(title: 'Investigation events'),
        TextField(
          controller: _eventSearchController,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _applyEventSearch(),
          decoration: InputDecoration(
            labelText: 'Search event, entity or actor',
            suffixIcon: IconButton(
              tooltip: 'Search investigations',
              icon: const Icon(Icons.search),
              onPressed: _applyEventSearch,
            ),
          ),
        ),
        AdminLoadView<List<AdminRow>>(
          future: _events,
          onRetry: _refresh,
          builder: (context, rows) {
            return Column(
              children: [
                if (rows.isEmpty)
                  const Text('No investigation events match this search.'),
                ...rows
                    .take(_pageSize)
                    .map(
                      (row) => ListTile(
                        leading: const Icon(Icons.manage_search_outlined),
                        title: Text(
                          '${_text(row['event_type'])} - ${_text(row['entity_type'])}',
                        ),
                        subtitle: Text(
                          'Entity: ${_text(row['entity_id'])}\nCreated: ${_text(row['created_at'])}',
                        ),
                        isThreeLine: true,
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('Investigation event'),
                            content: SingleChildScrollView(
                              child: SelectableText(
                                'Actor: ${_text(row['actor_user_id'])}\nEntity: ${_text(row['entity_type'])} / ${_text(row['entity_id'])}\nTime: ${_text(row['created_at'])}\n\n${const JsonEncoder.withIndent('  ').convert(row['payload'])}',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                _pagination(
                  _eventPage,
                  rows.length > _pageSize,
                  (page) => setState(() {
                    _eventPage = page;
                    _events = _loadEvents();
                  }),
                ),
              ],
            );
          },
        ),
      ],
    ),
  );
  void _applyRefundSearch() => setState(() {
    _refundSearch = _refundSearchController.text.trim();
    _refundPage = 0;
    _refunds = _loadRefunds();
  });

  void _applyEventSearch() => setState(() {
    _eventSearch = _eventSearchController.text.trim();
    _eventPage = 0;
    _events = _loadEvents();
  });

  Widget _pagination(int page, bool hasNext, ValueChanged<int> changePage) =>
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          TextButton(
            onPressed: page == 0 ? null : () => changePage(page - 1),
            child: const Text('Previous'),
          ),
          Text('Page ${page + 1}'),
          TextButton(
            onPressed: hasNext ? () => changePage(page + 1) : null,
            child: const Text('Next'),
          ),
        ],
      );
  String _text(dynamic value) =>
      value?.toString().trim().isNotEmpty == true ? value.toString() : '-';
}
