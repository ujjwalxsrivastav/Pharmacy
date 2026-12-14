import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/providers.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

/// Shown when a pharmacy account is signed in but may not use the app yet:
/// the email is not verified, or an admin has not approved the account.
class AccountStatusScreen extends ConsumerWidget {
  final String title;
  final String message;
  final IconData icon;

  const AccountStatusScreen({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.hourglass_top_rounded,
  });

  /// The email check failed.
  const AccountStatusScreen.verifyEmail({super.key})
      : title = 'Verify your email',
        message = 'We cannot open the app until your email is verified.\n'
            'The account is deleted if the email stays unverified for 5 days.',
        icon = Icons.mark_email_unread_outlined;

  /// The email is fine, but no admin has approved the account yet.
  const AccountStatusScreen.pendingApproval({super.key})
      : title = 'Waiting for admin approval',
        message = 'An admin will check your pharmacy details.\n'
            'We send you an email when the account is approved. '
            'If the admin does not approve it, the account is deleted and the email tells you why.',
        icon = Icons.hourglass_top_rounded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final email = ref.watch(authUserProvider).valueOrNull?.email ?? '';

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56, color: AppColors.primary),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: colors.textSecondary,
                  height: 1.5,
                ),
              ),
              if (email.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  email,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () {
                  ref.invalidate(emailVerifiedProvider);
                  ref.invalidate(pharmacyApprovedProvider);
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Check again'),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () => ref.read(authServiceProvider).signOut(),
                icon: const Icon(Icons.logout),
                label: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
