import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soko_mtandao/core/services/phone_verification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PhoneVerificationScreen extends StatefulWidget {
  const PhoneVerificationScreen({super.key, this.service});
  final PhoneVerificationService? service;
  @override
  State<PhoneVerificationScreen> createState() =>
      _PhoneVerificationScreenState();
}

class _PhoneVerificationScreenState extends State<PhoneVerificationScreen> {
  late final PhoneVerificationService _service =
      widget.service ?? createPhoneVerificationService();
  StreamSubscription<String>? _codeSubscription;
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _challenge;
  String? _result;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _codeSubscription = _service.codeSuggestions.listen((code) {
      if (mounted) setState(() => _code.text = code);
    });
    if (widget.service == null) {
      final user = Supabase.instance.client.auth.currentUser;
      final accountPhone = user?.phone;
      final metadataPhone = user?.userMetadata?['phone']?.toString();
      _phone.text =
          (accountPhone?.isNotEmpty == true
                  ? accountPhone!
                  : metadataPhone ?? '')
              .trim();
    }
  }

  @override
  void dispose() {
    _codeSubscription?.cancel();
    if (widget.service == null) _service.dispose();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _start({bool resend = false}) async {
    if (_busy) return;
    final phone = _phone.text.trim();
    if (!RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(phone)) {
      setState(
        () => _result =
            'Enter a phone number with its country code, for example +255700000000.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final result = resend && _challenge != null
          ? await _service.resend(_challenge!)
          : await _service.start(phone);
      final id = result['challenge_id'] as String;
      if (!mounted) return;
      setState(() {
        _challenge = id;
        _result = 'Enter the code and confirm it below.';
      });
    } catch (_) {
      if (mounted)
        setState(
          () => _result =
              'Could not start verification. Check the number or try again later.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final id = _challenge;
    if (_busy || id == null) return;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final status = await _service.verify(id, _code.text.trim());
      if (!mounted) return;
      setState(() {
        _result = status == 'verified'
            ? _service.successMessage
            : 'Verification was not completed ($status). Request another code if needed.';
        if (status == 'verified') {
          _challenge = null;
          _code.clear();
        }
      });
    } catch (_) {
      if (mounted)
        setState(
          () => _result = 'Could not verify the code. Please try again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Phone verification')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!_service.available)
          Text(_service.description)
        else ...[
          Text(_service.description),
          const SizedBox(height: 16),
          TextField(
            controller: _phone,
            enabled: !_busy,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Phone number',
              hintText: '+255700000000',
            ),
            onChanged: (_) {
              if (_challenge != null)
                setState(() {
                  _challenge = null;
                  _code.clear();
                  _result = null;
                });
            },
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _start,
            child: const Text('Get code'),
          ),
          if (_challenge != null) ...[
            TextField(
              controller: _code,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Verification code'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _verify,
              child: const Text('Confirm code'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _start(resend: true),
              child: const Text('Resend code'),
            ),
          ],
        ],
        if (_result != null) ...[const SizedBox(height: 16), Text(_result!)],
      ],
    ),
  );
}
