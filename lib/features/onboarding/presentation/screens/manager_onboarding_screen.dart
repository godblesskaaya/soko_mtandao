import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:soko_mtandao/core/errors/error_mapper.dart';
import 'package:soko_mtandao/core/services/auth_service.dart';
import 'package:soko_mtandao/core/services/providers.dart';
import 'package:soko_mtandao/features/management/presentation/widgets/location_picker.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/manager_due_diligence_screen.dart';
import 'package:soko_mtandao/router/route_names.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ManagerOnboardingScreen extends ConsumerStatefulWidget {
  const ManagerOnboardingScreen({super.key});

  @override
  ConsumerState<ManagerOnboardingScreen> createState() =>
      _ManagerOnboardingScreenState();
}

class _ManagerOnboardingScreenState
    extends ConsumerState<ManagerOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  final _regionCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _websiteCtrl = TextEditingController();
  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _roomsCtrl = TextEditingController(text: '1');

  bool _isLoading = true;
  bool _isSaving = false;
  bool _loadFailed = false;
  String _kycStatus = 'pending';
  Map<String, dynamic> _loadedPayload = const {};
  String _savedSnapshot = '';

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _loadDraft();
  }

  Future<void> _loadDraft() async {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    try {
      final user = AuthService().currentUser;
      final userId = user?.id;
      if (userId == null) {
        _loadFailed = true;
        return;
      }

      final draft = await _client
          .from('hotel_onboarding_drafts')
          .select('hotel_payload')
          .eq('user_id', userId)
          .maybeSingle();

      final kyc = await _client
          .from('kyc_profiles')
          .select('status')
          .eq('user_id', userId)
          .maybeSingle();

      _kycStatus = (kyc?['status'] ?? 'pending').toString();

      final rawPayload = draft?['hotel_payload'];
      final payload = rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : const <String, dynamic>{};
      _loadedPayload = payload;

      _nameCtrl.text = (payload['name'] ?? '').toString();
      _addressCtrl.text = (payload['address'] ?? '').toString();
      _descriptionCtrl.text = (payload['description'] ?? '').toString();
      _regionCtrl.text = (payload['region'] ?? '').toString();
      _countryCtrl.text = (payload['country'] ?? '').toString();
      _cityCtrl.text = (payload['city'] ?? '').toString();
      _phoneCtrl.text = (payload['phoneNumber'] ?? '').toString();
      _emailCtrl.text = (payload['email'] ?? user?.email ?? '').toString();
      _websiteCtrl.text = (payload['website'] ?? '').toString();
      _latCtrl.text = (payload['lat'] ?? '').toString();
      _lngCtrl.text = (payload['lng'] ?? '').toString();
      _roomsCtrl.text = (payload['totalRooms'] ?? 1).toString();
      _savedSnapshot = jsonEncode(_payload());
    } catch (_) {
      // Do not let an empty form overwrite a draft that failed to load.
      _loadFailed = true;
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Map<String, dynamic> _payload() {
    return {
      ..._loadedPayload,
      'name': _nameCtrl.text.trim(),
      'address': _addressCtrl.text.trim(),
      'description': _descriptionCtrl.text.trim(),
      'region': _regionCtrl.text.trim(),
      'country': _countryCtrl.text.trim(),
      'city': _cityCtrl.text.trim(),
      'phoneNumber': _phoneCtrl.text.trim(),
      'email': _emailCtrl.text.trim(),
      'website': _websiteCtrl.text.trim(),
      'lat': double.tryParse(_latCtrl.text.trim()),
      'lng': double.tryParse(_lngCtrl.text.trim()),
      'totalRooms':
          int.tryParse(_roomsCtrl.text.trim()) ?? _roomsCtrl.text.trim(),
      'images': _loadedPayload['images'] ?? const <String>[],
    };
  }

  Future<void> _refreshKycStatus() async {
    try {
      final userId = AuthService().currentUser?.id;
      if (userId == null) return;
      final kyc = await _client
          .from('kyc_profiles')
          .select('status')
          .eq('user_id', userId)
          .maybeSingle();
      if (mounted)
        setState(() => _kycStatus = (kyc?['status'] ?? 'pending').toString());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not refresh KYC status. Your property edits are still here.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _openDueDiligence() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final userId = AuthService().currentUser?.id;
      if (userId == null) throw StateError('Authentication required');
      final row = await _client
          .from('operator_applications')
          .select('id')
          .eq('user_id', userId)
          .maybeSingle();
      if (!mounted) return;
      final id = row?['id']?.toString();
      if (id == null || id.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Save a property draft first, then add ownership and authority details.',
            ),
          ),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ManagerDueDiligenceScreen(applicationId: id),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open ownership details. Check your connection and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _leaveTo(String destination) async {
    if (_isSaving) return;
    if (jsonEncode(_payload()) == _savedSnapshot) {
      context.go(destination);
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save your property draft?'),
        content: const Text(
          'Your property edits have not been saved. Saving a draft may return a submitted application to draft status.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'stay'),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('Leave without saving'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Save draft and leave'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'stay') return;
    if (choice == 'discard') {
      context.go(destination);
      return;
    }
    await _runSubmission(
      () =>
          ref.read(userServiceProvider).saveManagerApplicationDraft(_payload()),
      successMessage: 'Draft saved.',
      onSuccess: () => context.go(destination),
    );
  }

  bool get _hasLocation {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lng = double.tryParse(_lngCtrl.text.trim());
    return lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
  }

  String get _locationSummary {
    if (!_hasLocation) return 'Choose the property position on the map.';
    final lat = double.parse(_latCtrl.text.trim());
    final lng = double.parse(_lngCtrl.text.trim());
    return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }

  Future<void> _pickLocation() async {
    final initialLat = double.tryParse(_latCtrl.text.trim());
    final initialLng = double.tryParse(_lngCtrl.text.trim());

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapboxLocationPicker(
          initialLat: initialLat,
          initialLng: initialLng,
          onLocationSelected: (lat, lng) {
            _latCtrl.text = lat.toStringAsFixed(6);
            _lngCtrl.text = lng.toStringAsFixed(6);
          },
        ),
      ),
    );

    if (mounted) setState(() {});
  }

  Future<void> _runSubmission(
    Future<void> Function() action, {
    required String successMessage,
    VoidCallback? onSuccess,
  }) async {
    final submittedSnapshot = jsonEncode(_payload());
    setState(() => _isSaving = true);
    try {
      await action();
      _savedSnapshot = submittedSnapshot;
      await ref.read(authNotifierProvider).refreshAccessProfile();
      if (!mounted) return;
      if (jsonEncode(_payload()) != submittedSnapshot) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Saved. Changes made while saving are still unsaved.',
            ),
          ),
        );
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
      onSuccess?.call();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userMessageForError(error))));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    for (final ctrl in [
      _nameCtrl,
      _addressCtrl,
      _descriptionCtrl,
      _regionCtrl,
      _countryCtrl,
      _cityCtrl,
      _phoneCtrl,
      _emailCtrl,
      _websiteCtrl,
      _latCtrl,
      _lngCtrl,
      _roomsCtrl,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Manager Onboarding')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Could not load your saved application. Try again before editing it.',
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _loadDraft, child: const Text('Retry')),
                TextButton(
                  onPressed: () => context.go(RouteNames.guestHome),
                  child: const Text('Continue as Customer'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final applicationStatus = ref
        .watch(authNotifierProvider)
        .accessProfile
        .managerApplicationStatus;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leaveTo(RouteNames.onboardingHub);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Manager Onboarding'),
          actions: [
            TextButton(
              onPressed: _isSaving
                  ? null
                  : () => context.push(RouteNames.pendingAccess),
              child: const Text('Status'),
            ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Set up your hotel',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              const Text(
                'Save a draft at any time. You can continue using customer features while your application is in progress.',
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your checklist',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text('1. Complete your contact profile.'),
                      const Text(
                        '2. Submit identity and business information for review.',
                      ),
                      const Text(
                        '3. Enter the property details below and submit your application.',
                      ),
                      const Text(
                        '4. Add property authority and beneficial owner details for review.',
                      ),
                      Text(
                        'Application: ${applicationStatus.replaceAll('_', ' ')}',
                      ),
                      Text(
                        'Identity review: ${_kycStatus.replaceAll('_', ' ')}',
                      ),
                      const Text(
                        'Payouts have separate verification requirements.',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _isSaving
                                ? null
                                : () async {
                                    await context.pushNamed(
                                      'editManagerProfile',
                                    );
                                    if (mounted) await _refreshKycStatus();
                                  },
                            icon: const Icon(Icons.person_outline),
                            label: const Text('Edit Profile'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isSaving
                                ? null
                                : () async {
                                    await context.pushNamed('managerKyc');
                                    if (mounted) await _refreshKycStatus();
                                  },
                            icon: const Icon(Icons.verified_user_outlined),
                            label: Text('KYC: ${_kycStatus.toUpperCase()}'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isSaving
                                ? null
                                : () => context.pushNamed('phoneVerification'),
                            icon: const Icon(Icons.phone_android_outlined),
                            label: const Text('Verify phone'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isSaving ? null : _openDueDiligence,
                            icon: const Icon(Icons.business_outlined),
                            label: const Text('Ownership and authority'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Property details',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              const Text(
                'Complete these details before submitting. Drafts can be saved with missing information.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Hotel name'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _addressCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionCtrl,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _regionCtrl,
                decoration: const InputDecoration(labelText: 'Region'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _countryCtrl,
                decoration: const InputDecoration(labelText: 'Country'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _cityCtrl,
                decoration: const InputDecoration(labelText: 'City'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Hotel phone'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Hotel email'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _websiteCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Website',
                  hintText: 'Optional',
                ),
              ),
              const SizedBox(height: 12),
              FormField<bool>(
                validator: (_) => _hasLocation
                    ? null
                    : 'Choose the hotel location on the map',
                builder: (field) {
                  final colorScheme = Theme.of(context).colorScheme;
                  return Card(
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(
                        color: field.hasError
                            ? colorScheme.error
                            : colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              _hasLocation
                                  ? Icons.location_on
                                  : Icons.add_location_alt_outlined,
                              color: _hasLocation
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                            ),
                            title: const Text('Hotel location'),
                            subtitle: Text(_locationSummary),
                            trailing: FilledButton.icon(
                              onPressed: _isSaving ? null : _pickLocation,
                              icon: const Icon(Icons.map_outlined),
                              label: Text(_hasLocation ? 'Change' : 'Choose'),
                            ),
                          ),
                          if (field.hasError) ...[
                            const SizedBox(height: 4),
                            Text(
                              field.errorText!,
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _roomsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Total rooms'),
                validator: (value) {
                  final rooms = int.tryParse((value ?? '').trim());
                  if (rooms == null || rooms < 1) {
                    return 'Enter at least 1 room';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),
              if (applicationStatus == 'submitted' ||
                  applicationStatus == 'under_review')
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Saving changes as a draft returns this application to draft status. Submit it again when ready.',
                  ),
                ),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isSaving
                        ? null
                        : () => _runSubmission(
                            () => ref
                                .read(userServiceProvider)
                                .saveManagerApplicationDraft(_payload()),
                            successMessage:
                                'Draft saved. You can continue editing or submit when ready.',
                          ),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save Draft'),
                  ),
                  FilledButton.icon(
                    onPressed: _isSaving
                        ? null
                        : () {
                            if (!(_formKey.currentState?.validate() ?? false)) {
                              return;
                            }
                            _runSubmission(
                              () => ref
                                  .read(userServiceProvider)
                                  .submitManagerApplication(_payload()),
                              successMessage:
                                  'Application submitted for review.',
                              onSuccess: () =>
                                  context.go(RouteNames.pendingAccess),
                            );
                          },
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_outlined),
                    label: const Text('Submit For Review'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _isSaving
                    ? null
                    : () => _leaveTo(RouteNames.guestHome),
                icon: const Icon(Icons.travel_explore_outlined),
                label: const Text('Continue as Customer'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _required(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Required';
    }
    return null;
  }
}
