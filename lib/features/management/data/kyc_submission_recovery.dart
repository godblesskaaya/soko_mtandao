import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Only opaque identifiers are persisted; the KYC form and document bytes are not.
class PendingKycSubmission {
  const PendingKycSubmission({
    required this.requestId,
    required this.objectPath,
  });

  final String requestId;
  final String? objectPath;

  String encode() =>
      jsonEncode({'request_id': requestId, 'object_path': objectPath});

  static PendingKycSubmission? decode(String? encoded, String userId) {
    if (encoded == null) return null;
    try {
      final json = jsonDecode(encoded);
      if (json is! Map) return null;
      final requestId = json['request_id'];
      final objectPath = json['object_path'];
      if (requestId is! String ||
          (objectPath != null && objectPath is! String) ||
          !RegExp(r'^[0-9a-f-]{36}$').hasMatch(requestId) ||
          (objectPath != null &&
              !(objectPath as String).startsWith('$userId/'))) {
        return null;
      }
      return PendingKycSubmission(
        requestId: requestId,
        objectPath: objectPath as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

class KycSubmissionRecovery {
  KycSubmissionRecovery(this.preferences, {this.scope = 'business'});
  final SharedPreferences preferences;
  final String scope;

  String _key(String userId) => 'kyc_pending_submission_${scope}_$userId';

  PendingKycSubmission? read(String userId) =>
      PendingKycSubmission.decode(preferences.getString(_key(userId)), userId);

  Future<void> save(String userId, PendingKycSubmission pending) async {
    if (!await preferences.setString(_key(userId), pending.encode())) {
      throw StateError('Could not save upload recovery information.');
    }
  }

  Future<void> clear(String userId) async {
    await preferences.remove(_key(userId));
  }
}
