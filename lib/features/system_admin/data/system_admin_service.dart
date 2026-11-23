import 'package:supabase_flutter/supabase_flutter.dart';

typedef AdminRow = Map<String, dynamic>;

class SystemAdminService {
  SystemAdminService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;

  Future<AdminRow?> fetchKycProfile(String userId) async {
    final row = await _client
        .from('kyc_profiles')
        .select(
          'id,user_id,legal_name,national_id,date_of_birth,physical_address,phone_verified,status,submitted_at,approved_at,rejected_at,suspended_at,reviewed_by,review_notes,metadata,created_at,updated_at,business_registration_number,tax_identification_number,business_type,beneficial_owner_name,beneficial_owner_national_id,compliance_contact_phone,compliance_contact_email,payout_terms_accepted_at,payout_terms_version,kyc_documents(id,document_type,document_url,created_at)',
        )
        .eq('user_id', userId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<AdminRow?> fetchManagerApplication(String applicationId) async {
    final row = await _client
        .from('operator_applications')
        .select(
          'id,user_id,status,submitted_at,reviewed_at,reviewed_by,updated_at,review_notes,application_payload',
        )
        .eq('id', applicationId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<AdminRow?> fetchDispute(String disputeId) async {
    final row = await _client
        .from('disputes')
        .select(
          'id,booking_id,ticket_number,submitted_by,status,category,description,admin_notes,sla_due_at,resolved_at,created_at,updated_at',
        )
        .eq('id', disputeId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  }

  Future<void> setDisputeStatus({
    required String disputeId,
    required String status,
    required String notes,
    required String? expectedUpdatedAt,
  }) {
    return _client.rpc(
      'admin_review_dispute',
      params: {
        'p_dispute_id': disputeId,
        'p_status': status,
        'p_admin_notes': notes.trim(),
        'p_expected_updated_at': expectedUpdatedAt,
      },
    );
  }

  Future<void> setAccountFreeze({
    required String userId,
    required bool isFrozen,
    required String reason,
  }) {
    return _client.rpc(
      'set_account_freeze',
      params: {
        'p_user_id': userId,
        'p_is_frozen': isFrozen,
        'p_reason': reason.trim(),
      },
    );
  }

  Future<int> fetchRetentionDays() async {
    final row = await _client
        .from('compliance_settings')
        .select('value_int')
        .eq('key', 'audit_log_retention_days')
        .maybeSingle();
    return (row?['value_int'] as num?)?.toInt() ?? 2555;
  }

  Future<void> setRetentionDays(int days) =>
      _client.rpc('set_retention_policy_days', params: {'p_days': days});
}
