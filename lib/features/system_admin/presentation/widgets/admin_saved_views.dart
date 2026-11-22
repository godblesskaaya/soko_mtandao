import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Saved locally on this device, partitioned by signed-in user and queue.
class AdminSavedView {
  const AdminSavedView({
    required this.name,
    required this.search,
    required this.status,
    required this.sort,
    this.startDate,
    this.endDate,
  });

  final String name;
  final String search;
  final String status;
  final String sort;
  final DateTime? startDate;
  final DateTime? endDate;

  Map<String, dynamic> toJson() => {
    'name': name,
    'search': search,
    'status': status,
    'sort': sort,
    'startDate': startDate?.toIso8601String(),
    'endDate': endDate?.toIso8601String(),
  };

  static AdminSavedView? fromJson(dynamic value) {
    if (value is! Map) return null;
    final name = value['name'];
    final search = value['search'];
    final status = value['status'];
    final sort = value['sort'];
    if (name is! String ||
        name.trim().isEmpty ||
        search is! String ||
        status is! String ||
        sort is! String) {
      return null;
    }
    final start = value['startDate'];
    final end = value['endDate'];
    final startDate = start is String ? DateTime.tryParse(start) : null;
    final endDate = end is String ? DateTime.tryParse(end) : null;
    if ((start != null || end != null) &&
        (startDate == null || endDate == null || startDate.isAfter(endDate))) {
      return null;
    }
    return AdminSavedView(
      name: name,
      search: search,
      status: status,
      sort: sort,
      startDate: startDate,
      endDate: endDate,
    );
  }
}

class AdminSavedViews {
  const AdminSavedViews({required this.userId, required this.queue});

  final String userId;
  final String queue;

  String get _key => 'admin.saved_views.v1.$userId.$queue';

  Future<List<AdminSavedView>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .map(AdminSavedView.fromJson)
          .whereType<AdminSavedView>()
          .toList();
    } on FormatException {
      return [];
    }
  }

  Future<void> write(List<AdminSavedView> views) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      _key,
      jsonEncode(views.map((v) => v.toJson()).toList()),
    );
    if (!saved) throw StateError('Could not save views on this device.');
  }
}
