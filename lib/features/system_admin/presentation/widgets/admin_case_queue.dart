import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_saved_views.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';
import 'package:soko_mtandao/router/route_names.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A server-paged work queue. Filters apply before pagination so older records
/// can always be found, including those that are no longer awaiting review.
enum AdminCaseKind { kyc, applications, disputes }

class AdminCaseQueue extends StatefulWidget {
  const AdminCaseQueue({super.key, required this.kind});

  final AdminCaseKind kind;

  @override
  State<AdminCaseQueue> createState() => _AdminCaseQueueState();
}

class _AdminCaseQueueState extends State<AdminCaseQueue> {
  static const _pageSize = 20;
  final _search = TextEditingController();
  String _searchTerm = '';
  String _status = 'open';
  String _sort = 'recent';
  DateTimeRange? _dateRange;
  int _page = 0;
  late Future<List<Map<String, dynamic>>> _future = _fetch();

  String get _title => switch (widget.kind) {
    AdminCaseKind.kyc => 'KYC Review',
    AdminCaseKind.applications => 'Manager Applications',
    AdminCaseKind.disputes => 'Disputes',
  };

  String get _searchLabel => switch (widget.kind) {
    AdminCaseKind.kyc => 'Search by legal name',
    AdminCaseKind.applications => 'Search by property name',
    AdminCaseKind.disputes => 'Search by ticket number',
  };

  Map<String, String> get _statuses => switch (widget.kind) {
    AdminCaseKind.kyc => {
      'open': 'Awaiting review',
      'all': 'All statuses',
      'pending': 'Pending',
      'submitted': 'Submitted',
      'approved': 'Approved',
      'rejected': 'Rejected',
      'suspended': 'Suspended',
    },
    AdminCaseKind.applications => {
      'open': 'Awaiting review',
      'all': 'All statuses',
      'draft': 'Draft',
      'submitted': 'Submitted',
      'under_review': 'Under review',
      'approved': 'Approved',
      'rejected': 'Rejected',
    },
    AdminCaseKind.disputes => {
      'open': 'Open',
      'all': 'All statuses',
      'submitted': 'Submitted',
      'under_review': 'Under review',
      'resolved': 'Resolved',
      'rejected': 'Rejected',
    },
  };

  Future<List<Map<String, dynamic>>> _fetch() async {
    final (table, columns, searchColumn, openStatuses) = switch (widget.kind) {
      AdminCaseKind.kyc => (
        'kyc_profiles',
        'id,user_id,legal_name,status,submitted_at,updated_at',
        'legal_name',
        ['pending', 'submitted'],
      ),
      AdminCaseKind.applications => (
        'operator_applications',
        'id,user_id,status,submitted_at,updated_at,application_payload',
        'application_payload->>name',
        ['submitted', 'under_review'],
      ),
      AdminCaseKind.disputes => (
        'disputes',
        'id,ticket_number,status,category,sla_due_at,created_at,updated_at',
        'ticket_number',
        ['submitted', 'under_review'],
      ),
    };
    var query = Supabase.instance.client.from(table).select(columns);
    if (_status == 'open') {
      query = query.inFilter('status', openStatuses);
    } else if (_status != 'all') {
      query = query.eq('status', _status);
    }
    if (_searchTerm.isNotEmpty) {
      query = query.ilike(searchColumn, '%$_searchTerm%');
    }
    if (_dateRange case final dates?) {
      final start = DateTime(
        dates.start.year,
        dates.start.month,
        dates.start.day,
      );
      final end = DateTime(dates.end.year, dates.end.month, dates.end.day + 1);
      query = query
          .gte('updated_at', start.toUtc().toIso8601String())
          .lt('updated_at', end.toUtc().toIso8601String());
    }
    final start = _page * _pageSize;
    final orderColumn = _sort == 'due' ? 'sla_due_at' : 'updated_at';
    final rows = await query
        .order(orderColumn, ascending: _sort != 'recent')
        .order('id', ascending: false)
        .range(start, start + _pageSize);
    return List<Map<String, dynamic>>.from(rows);
  }

  void _refresh() => setState(() => _future = _fetch());

  void _applySearch() {
    setState(() {
      _page = 0;
      _searchTerm = _search.text.trim();
      _future = _fetch();
    });
  }

  Future<void> _saveView() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    var draftName = '';
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Save queue view'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'View name'),
              onChanged: (value) => draftName = value,
              onSubmitted: (value) => Navigator.pop(dialogContext, value),
            ),
            const Text(
              'Views are saved on this device, including the search text.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, draftName),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted ||
        name == null ||
        Supabase.instance.client.auth.currentUser?.id != userId) {
      return;
    }
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter a view name.')));
      return;
    }
    try {
      final store = AdminSavedViews(userId: userId, queue: widget.kind.name);
      final views = await store.load();
      if (!mounted || Supabase.instance.client.auth.currentUser?.id != userId) {
        return;
      }
      if (views.length >= 25) {
        throw StateError('Delete a saved view before adding more.');
      }
      if (views.any(
        (view) => view.name.toLowerCase() == trimmedName.toLowerCase(),
      )) {
        throw StateError('A view with this name already exists.');
      }
      views.add(
        AdminSavedView(
          name: trimmedName,
          search: _search.text.trim(),
          status: _status,
          sort: _sort,
          startDate: _dateRange?.start,
          endDate: _dateRange?.end,
        ),
      );
      await store.write(views);
      if (!mounted || Supabase.instance.client.auth.currentUser?.id != userId) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('View saved on this device.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _openSavedViews() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    try {
      final store = AdminSavedViews(userId: userId, queue: widget.kind.name);
      final views = await store.load();
      if (!mounted || Supabase.instance.client.auth.currentUser?.id != userId) {
        return;
      }
      var deleting = false;
      final selected = await showDialog<AdminSavedView>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => AlertDialog(
            title: const Text('Saved views'),
            content: SizedBox(
              width: 420,
              child: views.isEmpty
                  ? const Text('No saved views for this queue on this device.')
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final view in views)
                            ListTile(
                              title: Text(view.name),
                              subtitle: Text(
                                _statuses[view.status] ?? view.status,
                              ),
                              onTap: deleting
                                  ? null
                                  : () => Navigator.pop(dialogContext, view),
                              trailing: IconButton(
                                tooltip: 'Delete ${view.name}',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: deleting
                                    ? null
                                    : () async {
                                        if (Supabase
                                                .instance
                                                .client
                                                .auth
                                                .currentUser
                                                ?.id !=
                                            userId) {
                                          return;
                                        }
                                        updateDialog(() {
                                          deleting = true;
                                        });
                                        final remaining = views
                                            .where((item) => item != view)
                                            .toList();
                                        try {
                                          await store.write(remaining);
                                          if (!dialogContext.mounted) return;
                                          updateDialog(() {
                                            views.remove(view);
                                            deleting = false;
                                          });
                                        } catch (_) {
                                          if (!dialogContext.mounted) return;
                                          updateDialog(() {
                                            deleting = false;
                                          });
                                          ScaffoldMessenger.of(
                                            dialogContext,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Could not delete the saved view.',
                                              ),
                                            ),
                                          );
                                        }
                                      },
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
      if (!mounted ||
          selected == null ||
          Supabase.instance.client.auth.currentUser?.id != userId) {
        return;
      }
      setState(() {
        _search.text = selected.search;
        _searchTerm = selected.search;
        _status = _statuses.containsKey(selected.status)
            ? selected.status
            : 'open';
        _sort =
            selected.sort == 'oldest' ||
                (selected.sort == 'due' &&
                    widget.kind == AdminCaseKind.disputes)
            ? selected.sort
            : 'recent';
        _dateRange = selected.startDate != null && selected.endDate != null
            ? DateTimeRange(start: selected.startDate!, end: selected.endDate!)
            : null;
        _page = 0;
        _future = _fetch();
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _chooseDates() async {
    final now = DateTime.now();
    final chosen = await showDateRangePicker(
      context: context,
      initialDateRange: _dateRange,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2),
    );
    if (!mounted || chosen == null) return;
    setState(() {
      _dateRange = chosen;
      _page = 0;
      _future = _fetch();
    });
  }

  Future<void> _open(Map<String, dynamic> row) async {
    final (base, id) = switch (widget.kind) {
      AdminCaseKind.kyc => (RouteNames.systemAdminKycQueue, row['user_id']),
      AdminCaseKind.applications => (
        RouteNames.systemAdminManagerApplications,
        row['id'],
      ),
      AdminCaseKind.disputes => (RouteNames.systemAdminDisputes, row['id']),
    };
    if (id == null) return;
    await context.push('$base/$id');
    if (mounted) _refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: _title,
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Saved views',
          icon: const Icon(Icons.bookmarks_outlined),
          onSelected: (value) {
            if (value == 'open') {
              _openSavedViews();
            } else if (value == 'save') {
              _saveView();
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'open', child: Text('Saved views')),
            PopupMenuItem(value: 'save', child: Text('Save current view')),
          ],
        ),
        IconButton(
          tooltip: 'Refresh',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              children: [
                TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _applySearch(),
                  decoration: InputDecoration(
                    labelText: _searchLabel,
                    suffixIcon: IconButton(
                      tooltip: 'Search',
                      onPressed: _applySearch,
                      icon: const Icon(Icons.search),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: _statuses.entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      _status = value;
                      _page = 0;
                      _future = _fetch();
                    });
                  },
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: _chooseDates,
                      icon: const Icon(Icons.date_range),
                      label: Text(
                        _dateRange == null
                            ? 'Updated date'
                            : 'Updated ${_dateRange!.start.toIso8601String().substring(0, 10)} – ${_dateRange!.end.toIso8601String().substring(0, 10)}',
                      ),
                    ),
                    if (_dateRange != null)
                      TextButton(
                        onPressed: () => setState(() {
                          _dateRange = null;
                          _page = 0;
                          _future = _fetch();
                        }),
                        child: const Text('Clear dates'),
                      ),
                    DropdownButton<String>(
                      value: _sort,
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          _sort = value;
                          _page = 0;
                          _future = _fetch();
                        });
                      },
                      items: [
                        const DropdownMenuItem(
                          value: 'recent',
                          child: Text('Recently updated'),
                        ),
                        const DropdownMenuItem(
                          value: 'oldest',
                          child: Text('Oldest updated'),
                        ),
                        if (widget.kind == AdminCaseKind.disputes)
                          const DropdownMenuItem(
                            value: 'due',
                            child: Text('SLA due soonest'),
                          ),
                      ],
                    ),
                  ],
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
                              message: 'No records match these filters.',
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              itemCount: visible.length,
                              itemBuilder: (context, index) =>
                                  _caseTile(visible[index]),
                            ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: _page == 0
                              ? null
                              : () => setState(() {
                                  _page--;
                                  _future = _fetch();
                                }),
                          icon: const Icon(Icons.chevron_left),
                          label: const Text('Previous'),
                        ),
                        Text('Page ${_page + 1}'),
                        TextButton.icon(
                          onPressed: !hasNext
                              ? null
                              : () => setState(() {
                                  _page++;
                                  _future = _fetch();
                                }),
                          icon: const Icon(Icons.chevron_right),
                          label: const Text('Next'),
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

  Widget _caseTile(Map<String, dynamic> row) {
    final payload = row['application_payload'];
    final property = payload is Map ? payload : const {};
    final (title, subtitle, icon) = switch (widget.kind) {
      AdminCaseKind.kyc => (
        _text(row['legal_name'], fallback: 'Unnamed user'),
        'User: ${_text(row['user_id'])}\nUpdated: ${_text(row['updated_at'])}',
        Icons.verified_user_outlined,
      ),
      AdminCaseKind.applications => (
        _text(property['name'], fallback: 'Unnamed hotel'),
        'City: ${_text(property['city'])}\nSubmitted: ${_text(row['submitted_at'])}',
        Icons.business_center_outlined,
      ),
      AdminCaseKind.disputes => (
        'Ticket ${_text(row['ticket_number'])}',
        '${_text(row['category'])}\nSLA: ${_text(row['sla_due_at'])}',
        Icons.report_problem_outlined,
      ),
    };
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        isThreeLine: true,
        trailing: AdminStatusChip(label: _text(row['status'])),
        onTap: () => _open(row),
      ),
    );
  }

  String _text(dynamic value, {String fallback = '-'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }
}
