import 'package:flutter/material.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_widgets.dart';

/// Applicant-supplied business information; approval is a separate decision.
class AdminKycBusinessInfo extends StatelessWidget {
  const AdminKycBusinessInfo({super.key, required this.row});

  final Map<String, dynamic> row;

  String _text(String key) {
    final value = row[key]?.toString().trim() ?? '';
    return value.isEmpty ? 'Not provided' : value;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AdminSectionTitle(title: 'Business and beneficial owner'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Information supplied by the applicant. Confirm it against '
                  'appropriate evidence before making a decision.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                AdminInfoRow(
                  label: 'Business type',
                  value: _text('business_type'),
                ),
                AdminInfoRow(
                  label: 'Registration',
                  value: _text('business_registration_number'),
                ),
                AdminInfoRow(
                  label: 'Tax ID',
                  value: _text('tax_identification_number'),
                ),
                AdminInfoRow(
                  label: 'Owner name',
                  value: _text('beneficial_owner_name'),
                ),
                AdminInfoRow(
                  label: 'Owner ID',
                  value: _text('beneficial_owner_national_id'),
                ),
                AdminInfoRow(
                  label: 'Contact phone',
                  value: _text('compliance_contact_phone'),
                ),
                AdminInfoRow(
                  label: 'Contact email',
                  value: _text('compliance_contact_email'),
                ),
                AdminInfoRow(
                  label: 'Terms accepted',
                  value: _text('payout_terms_accepted_at'),
                ),
                AdminInfoRow(
                  label: 'Terms version',
                  value: _text('payout_terms_version'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
