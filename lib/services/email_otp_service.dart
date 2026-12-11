import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A failure the user can read, thrown by [EmailOtpService].
class EmailOtpException implements Exception {
  final String message;
  const EmailOtpException(this.message);

  @override
  String toString() => message;
}

/// Talks to the `sendPharmacyEmailOtp` / `verifyPharmacyEmailOtp`
/// callables (see `functions/index.js`). The Resend key stays on the
/// server, so the app never holds it.
class EmailOtpService {
  final FirebaseFunctions _functions;

  EmailOtpService({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  Future<void> sendOtp(String email) async {
    try {
      await _functions
          .httpsCallable('sendPharmacyEmailOtp')
          .call({'email': email.trim()});
    } on FirebaseFunctionsException catch (e) {
      throw EmailOtpException(_message(e));
    }
  }

  Future<void> verifyOtp({
    required String email,
    required String code,
  }) async {
    try {
      final result = await _functions
          .httpsCallable('verifyPharmacyEmailOtp')
          .call({'email': email.trim(), 'code': code.trim()});
      final data = result.data;
      if (data is Map && data['verified'] == true) return;
      throw const EmailOtpException('Could not verify the code. Try again.');
    } on FirebaseFunctionsException catch (e) {
      throw EmailOtpException(_message(e));
    }
  }

  String _message(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'not-found':
      case 'unimplemented':
        return 'Email verification is not set up on the server yet.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'No connection to the server. Try again.';
    }
    final message = e.message?.trim() ?? '';
    return message.isNotEmpty
        ? message
        : 'Could not complete email verification. Try again.';
  }
}

final emailOtpServiceProvider =
    Provider<EmailOtpService>((ref) => EmailOtpService());
