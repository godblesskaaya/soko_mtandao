import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:soko_mtandao/core/config/env_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The UI uses the same operations for all verification channels.
abstract class PhoneVerificationService {
  bool get available;
  String get description;
  String get successMessage;
  Stream<String> get codeSuggestions;
  Future<Map<String, dynamic>> start(String phone);
  Future<Map<String, dynamic>> resend(String challengeId);
  Future<String> verify(String challengeId, String code);
  void dispose();
}

/// Select a channel once; later channels can implement the same contract.
PhoneVerificationService createPhoneVerificationService({
  SupabaseClient? client,
}) {
  const channel = String.fromEnvironment(
    'PHONE_VERIFICATION_CHANNEL',
    defaultValue: 'unavailable',
  );
  if (channel == 'mock') return MockPhoneVerificationChannel(client: client);
  return UnavailablePhoneVerificationChannel();
}

class UnavailablePhoneVerificationChannel implements PhoneVerificationService {
  @override
  bool get available => false;
  @override
  String get description =>
      'Phone verification is not available yet. You can continue using customer features and save your application. A verified phone will be required before payouts.';
  @override
  String get successMessage => 'Verification complete.';
  @override
  Stream<String> get codeSuggestions => const Stream.empty();
  @override
  Future<Map<String, dynamic>> start(String phone) async =>
      throw StateError('Phone verification is not available.');
  @override
  Future<Map<String, dynamic>> resend(String challengeId) async =>
      throw StateError('Phone verification is not available.');
  @override
  Future<String> verify(String challengeId, String code) async =>
      throw StateError('Phone verification is not available.');
  @override
  void dispose() {}
}

/// Simulated delivery is enabled only for the separately installed local fixture.
/// It does not modify a real phone verification or payout readiness.
class MockPhoneVerificationChannel implements PhoneVerificationService {
  MockPhoneVerificationChannel({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;
  final _suggestions = StreamController<String>.broadcast();
  static bool isSafeMockTarget(
    String url, {
    required bool enabled,
    required bool debug,
  }) {
    final uri = Uri.tryParse(url);
    return debug &&
        enabled &&
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        const {'localhost', '127.0.0.1', '::1', '10.0.2.2'}.contains(uri.host);
  }

  @override
  bool get available => isSafeMockTarget(
    EnvConfig.supabaseUrl,
    enabled:
        const String.fromEnvironment('PHONE_VERIFICATION_CHANNEL') == 'mock',
    debug: kDebugMode,
  );
  @override
  String get description =>
      'Development channel: no message is sent and this cannot enable payouts.';
  @override
  String get successMessage =>
      'Test verification complete. This does not verify your phone or enable payouts.';
  @override
  Stream<String> get codeSuggestions => _suggestions.stream;
  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> params,
  ) async {
    if (!available || _client.auth.currentUser == null)
      throw StateError('Phone verification is not available.');
    final result = await _client.rpc(name, params: params);
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> _deliver(
    String method,
    Map<String, dynamic> params,
  ) async {
    final result = await _call(method, params);
    final code = await _call('phone_mock_read_code', {
      'p_challenge_id': result['challenge_id'],
    });
    if (!_suggestions.isClosed) _suggestions.add(code['code'] as String);
    return result;
  }

  @override
  Future<Map<String, dynamic>> start(String phone) => _deliver(
    'phone_mock_start',
    {'p_phone': phone, 'p_purpose': 'onboarding'},
  );
  @override
  Future<Map<String, dynamic>> resend(String challengeId) =>
      _deliver('phone_mock_resend', {'p_challenge_id': challengeId});
  @override
  Future<String> verify(String challengeId, String code) async =>
      (await _call('phone_mock_verify', {
            'p_challenge_id': challengeId,
            'p_code': code,
          }))['status']
          as String;
  @override
  void dispose() {
    _suggestions.close();
  }
}
