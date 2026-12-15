import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A failure the user can read, thrown by [PhoneOtpService].
class PhoneOtpException implements Exception {
  final String message;
  const PhoneOtpException(this.message);

  @override
  String toString() => message;
}

/// Talks to the `sendPharmacyPhoneOtp` / `verifyPharmacyPhoneOtp` callables
/// (see `functions/index.js`). Fast2SMS sends the SMS and its API key stays
/// on the server, so the app never holds it.
class PhoneOtpService {
  final FirebaseFunctions _functions;

  PhoneOtpService({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  Future<void> sendOtp(String phone) async {
    try {
      await _functions
          .httpsCallable('sendPharmacyPhoneOtp')
          .call({'phone': phone.trim()});
    } on FirebaseFunctionsException catch (e) {
      throw PhoneOtpException(_message(e));
    }
  }

  Future<void> verifyOtp({
    required String phone,
    required String code,
  }) async {
    try {
      final result = await _functions
          .httpsCallable('verifyPharmacyPhoneOtp')
          .call({'phone': phone.trim(), 'code': code.trim()});
      final data = result.data;
      if (data is Map && data['verified'] == true) return;
      throw const PhoneOtpException('Could not verify the code. Try again.');
    } on FirebaseFunctionsException catch (e) {
      throw PhoneOtpException(_message(e));
    }
  }

  String _message(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'not-found':
      case 'unimplemented':
        return 'Mobile verification is not set up on the server yet.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'No connection to the server. Try again.';
    }
    final message = e.message?.trim() ?? '';
    return message.isNotEmpty
        ? message
        : 'Could not complete mobile verification. Try again.';
  }
}

final phoneOtpServiceProvider =
    Provider<PhoneOtpService>((ref) => PhoneOtpService());
