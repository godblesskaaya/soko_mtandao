import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/core/constants/roles.dart';
import 'package:soko_mtandao/core/services/providers.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_kyc_screen.dart';
import 'package:soko_mtandao/router/route_names.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Personal manager access is reviewed independently from adding a hotel.
class ManagerAccountOnboardingScreen extends ConsumerStatefulWidget {
  const ManagerAccountOnboardingScreen({super.key});

  @override
  ConsumerState<ManagerAccountOnboardingScreen> createState() =>
      _ManagerAccountOnboardingScreenState();
}

class _ManagerAccountOnboardingScreenState
    extends ConsumerState<ManagerAccountOnboardingScreen> {
  bool _loading = true;
  bool _submitting = false;
  bool _loadFailed = false;
  String _identityStatus = 'not submitted';
  String _applicationStatus = 'not submitted';
  String? _rejectionNotes;
  bool _profileComplete = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      if (user == null) throw StateError('Authentication required');
      final metadata = user.userMetadata ?? const <String, dynamic>{};
      bool hasValue(Object? value) =>
          value?.toString().trim().isNotEmpty == true;
      final profileComplete =
          hasValue(metadata['firstName']) && hasValue(metadata['lastName']);
      final identity = await client
          .from('kyc_profiles')
          .select('status')
          .eq('user_id', user.id)
          .maybeSingle();
      final response = await client.rpc('get_manager_access_application');
      if (!mounted) return;
      final application = response is Map
          ? Map<String, dynamic>.from(response)
          : const <String, dynamic>{};
      setState(() {
        _profileComplete = profileComplete;
        _identityStatus = identity?['status']?.toString() ?? 'not submitted';
        _applicationStatus =
            application['status']?.toString() ?? 'not submitted';
        _rejectionNotes = _applicationStatus == 'rejected'
            ? application['notes']?.toString()
            : null;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openProfile() async {
    await context.pushNamed('editManagerProfile');
    if (mounted) await _load();
  }

  Future<void> _openIdentity() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const ManagerKycScreen(personalOnly: true),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openPhone() async {
    await context.pushNamed('phoneVerification');
    if (mounted) await _load();
  }

  Future<void> _submit() async {
    if (_submitting || _loading || _loadFailed) return;
    setState(() => _submitting = true);
    try {
      await Supabase.instance.client.rpc('submit_manager_access_application');
      await ref.read(authNotifierProvider).refreshAccessProfile();
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Manager access request submitted for review.'),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not submit the request. Check your profile and identity details, then try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openWorkspace() async {
    try {
      await ref
          .read(authNotifierProvider)
          .setActivePersona(UserRole.hotelAdmin);
      if (mounted) context.go(RouteNames.hotelAdminHome);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open the manager workspace. Refresh your status and try again.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Manager account'),
      actions: [
        IconButton(
          tooltip: 'Refresh status',
          onPressed: _loading || _submitting ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ManagerAccountChecklist(
      loading: _loading,
      loadFailed: _loadFailed,
      submitting: _submitting,
      profileComplete: _profileComplete,
      identityStatus: _identityStatus,
      applicationStatus: _applicationStatus,
      rejectionNotes: _rejectionNotes,
      onRefresh: _load,
      onProfile: _openProfile,
      onIdentity: _openIdentity,
      onPhone: _openPhone,
      onSubmit: _submit,
      onWorkspace: _openWorkspace,
      onCustomer: () => context.go(RouteNames.guestHome),
    ),
  );
}

/// The checklist shows review status and actions; it never decides eligibility
/// on behalf of the server.
class ManagerAccountChecklist extends StatelessWidget {
  const ManagerAccountChecklist({
    super.key,
    required this.loading,
    required this.loadFailed,
    required this.submitting,
    required this.profileComplete,
    required this.identityStatus,
    required this.applicationStatus,
    required this.rejectionNotes,
    required this.onRefresh,
    required this.onProfile,
    required this.onIdentity,
    required this.onPhone,
    required this.onSubmit,
    required this.onWorkspace,
    required this.onCustomer,
  });
  final bool loading, loadFailed, submitting, profileComplete;
  final String identityStatus, applicationStatus;
  final String? rejectionNotes;
  final VoidCallback onRefresh,
      onProfile,
      onIdentity,
      onPhone,
      onSubmit,
      onWorkspace,
      onCustomer;

  @override
  Widget build(BuildContext context) {
    final identityReady =
        identityStatus == 'submitted' || identityStatus == 'approved';
    final pending =
        applicationStatus == 'submitted' || applicationStatus == 'under_review';
    final approved = applicationStatus == 'approved';
    final canSubmit =
        !loading &&
        !loadFailed &&
        !submitting &&
        profileComplete &&
        identityReady &&
        !pending &&
        !approved;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Set up your manager account',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Request manager access using your personal details. You can add a hotel after access is approved. Customer browsing and bookings remain available.',
        ),
        const SizedBox(height: 16),
        if (loadFailed)
          Card(
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: const Text('Could not load your status'),
              subtitle: const Text(
                'Your information is unchanged. Check your connection and retry.',
              ),
              trailing: TextButton(
                onPressed: onRefresh,
                child: const Text('Retry'),
              ),
            ),
          )
        else if (loading)
          const LinearProgressIndicator()
        else ...[
          Card(
            child: ListTile(
              title: const Text('Manager access'),
              subtitle: Text(applicationStatus.replaceAll('_', ' ')),
              leading: const Icon(Icons.badge_outlined),
            ),
          ),
          if (applicationStatus == 'rejected' &&
              rejectionNotes != null &&
              rejectionNotes!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Review feedback: ${rejectionNotes!.trim()}'),
            ),
        ],
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            title: const Text('1. Personal profile'),
            subtitle: Text(
              loading || loadFailed
                  ? 'First name and last name'
                  : profileComplete
                  ? 'Details provided'
                  : 'First name and last name required',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: submitting ? null : onProfile,
          ),
        ),
        Card(
          child: ListTile(
            title: const Text('2. Identity information'),
            subtitle: Text(
              loading || loadFailed
                  ? 'Submit identity information for review'
                  : 'Status: ${identityStatus.replaceAll('_', ' ')}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: submitting ? null : onIdentity,
          ),
        ),
        Card(
          child: ListTile(
            title: const Text('3. Phone verification'),
            subtitle: const Text(
              'Verification can be completed when a service is available. It is needed for payouts.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: submitting ? null : onPhone,
          ),
        ),
        const SizedBox(height: 16),
        if (pending)
          const Text(
            'Your request is awaiting review. Identity approval is required before manager access can be approved.',
          ),
        if (approved)
          FilledButton.icon(
            onPressed: submitting ? null : onWorkspace,
            icon: const Icon(Icons.dashboard_outlined),
            label: const Text('Open manager workspace'),
          )
        else
          FilledButton.icon(
            onPressed: canSubmit ? onSubmit : null,
            icon: const Icon(Icons.send_outlined),
            label: Text(
              submitting
                  ? 'Submitting…'
                  : applicationStatus == 'rejected'
                  ? 'Submit updated request'
                  : 'Request manager access',
            ),
          ),
        if (!loading && !loadFailed && !pending && !approved && !canSubmit)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Complete your profile and submit identity information before requesting access.',
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: submitting ? null : onCustomer,
          icon: const Icon(Icons.travel_explore_outlined),
          label: const Text('Continue as Customer'),
        ),
      ],
    );
  }
}
