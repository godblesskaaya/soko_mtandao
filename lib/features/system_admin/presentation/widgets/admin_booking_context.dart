import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminBookingContext extends StatefulWidget {
  const AdminBookingContext({super.key, required this.bookingId});
  final String? bookingId;

  @override
  State<AdminBookingContext> createState() => _AdminBookingContextState();
}

class _AdminBookingContextState extends State<AdminBookingContext> {
  late Future<dynamic>? _future = _load();

  Future<dynamic>? _load() {
    final id = widget.bookingId;
    if (id == null || id.isEmpty) return null;
    return Supabase.instance.client.rpc(
      'admin_booking_case_context',
      params: {'p_booking_id': id},
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_future == null) return const Text('No booking linked.');
    return FutureBuilder<dynamic>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const CircularProgressIndicator();
        if (snapshot.hasError)
          return Row(
            children: [
              const Expanded(child: Text('Could not load booking context.')),
              TextButton(
                onPressed: () => setState(() => _future = _load()),
                child: const Text('Retry'),
              ),
            ],
          );
        final values = snapshot.data as Map<String, dynamic>?;
        if (values == null)
          return const Text('Booking not found or unavailable.');
        final booking = Map<String, dynamic>.from(values['booking'] as Map);
        final payments = List<Map<String, dynamic>>.from(
          values['payments'] as List,
        );
        final refunds = List<Map<String, dynamic>>.from(
          values['refunds'] as List,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Booking ${booking['ticket_number'] ?? widget.bookingId} · ${booking['status'] ?? 'unknown'}',
            ),
            Text(
              'Customer: ${booking['customer_name'] ?? '-'} · Hotel: ${booking['hotel_id'] ?? '-'}',
            ),
            Text(
              'Total: ${booking['total_price'] ?? '-'} · Payment: ${booking['payment_status'] ?? '-'}',
            ),
            ...payments.map(
              (p) => Text(
                'Payment ${p['id']}: ${p['amount']} ${p['currency']} · ${p['status']}',
              ),
            ),
            ...refunds.map(
              (r) => TextButton(
                onPressed: () =>
                    context.push('/system-admin/refunds/${r['id']}'),
                child: Text(
                  'Refund ${r['id']}: ${r['amount']} ${r['currency']} · ${r['status']}',
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
