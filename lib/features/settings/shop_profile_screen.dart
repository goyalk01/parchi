// ignore_for_file: deprecated_member_use

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/ledger_types.dart';
import '../../domain/phone.dart';
import '../../providers/app_providers.dart';
import '../../services/shop_logo_picker.dart';
import '../shared/app_spacing.dart';
import '../shared/shop_logo_preview.dart';

class ShopProfileScreen extends ConsumerStatefulWidget {
  const ShopProfileScreen({super.key, required this.profile});

  final ShopProfileView profile;

  @override
  ConsumerState<ShopProfileScreen> createState() => _ShopProfileScreenState();
}

class _ShopProfileScreenState extends ConsumerState<ShopProfileScreen> {
  static final _upiShape = RegExp(r'^[^\s@]+@[^\s@]+$');

  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.shopName);
  late final _owner = TextEditingController(text: widget.profile.ownerName);
  late final _phone = TextEditingController(text: widget.profile.ownerPhone);
  late final _address = TextEditingController(text: widget.profile.address);
  late final _upi = TextEditingController(text: widget.profile.upiId);
  late final _gstin = TextEditingController(text: widget.profile.gstin);
  late final _prefix = TextEditingController(text: widget.profile.billPrefix);
  Uint8List? _newLogo;
  bool _clearLogo = false;
  bool _picking = false;
  bool _saving = false;
  bool _confirmingDiscard = false;
  String? _logoError;
  String? _saveError;

  bool get _busy => _picking || _saving;

  bool get _dirty =>
      _name.text != widget.profile.shopName ||
      _owner.text != (widget.profile.ownerName ?? '') ||
      _phone.text != (widget.profile.ownerPhone ?? '') ||
      _address.text != (widget.profile.address ?? '') ||
      _upi.text != (widget.profile.upiId ?? '') ||
      _gstin.text != (widget.profile.gstin ?? '') ||
      _prefix.text != widget.profile.billPrefix ||
      _newLogo != null || _clearLogo;

  @override
  void dispose() {
    for (final controller in [_name, _owner, _phone, _address, _upi, _gstin, _prefix]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseLogo() async {
    if (_busy) return;
    setState(() {
      _picking = true;
      _logoError = null;
    });
    try {
      final bytes = await pickShopLogo();
      if (!mounted || bytes == null) return;
      setState(() {
        _newLogo = bytes;
        _clearLogo = false;
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _logoError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _logoError = 'Could not open that image. Try another file.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _discard() async {
    if (_busy || !_dirty || _confirmingDiscard) return;
    _confirmingDiscard = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    _confirmingDiscard = false;
    if (mounted && discard == true) Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      if (_prefix.text.trim() != widget.profile.billPrefix) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Change bill prefix?'),
            content: const Text(
              'New bills will use this prefix. Old bill numbers do not change.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save changes'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      }
      await ref.read(appDatabaseProvider).updateShopProfile(
        shopName: _name.text,
        ownerName: _owner.text,
        ownerPhone: parseOptionalPhone(_phone.text, allowNonStandard: true),
        address: _address.text,
        upiId: _upi.text,
        gstin: _gstin.text,
        billPrefix: _prefix.text,
        logoBytes: _newLogo,
        clearLogo: _clearLogo,
        nowEpoch: ref.read(nowEpochProvider)(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Shop details saved.')),
      );
      Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _saveError = 'Could not save your shop details.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _phoneError(String? value) {
    try {
      parseOptionalPhone(value, allowNonStandard: true);
      return null;
    } on FormatException {
      return 'Enter a phone number with 7 to 15 digits.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final errorStyle = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error);
    final upi = _upi.text.trim();
    final logo = _clearLogo ? null : _newLogo ?? widget.profile.logoBytes;
    return PopScope<void>(
      canPop: !_busy && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _discard();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Shop details')),
        body: SafeArea(
          child: Form(
            key: _form,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            onChanged: () => setState(() {}),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.page),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.field,
                  children: [
                    TextFormField(
                      controller: _name,
                      enabled: !_busy,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Shop Name'),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter a shop name.'
                          : null,
                    ),
                    TextFormField(
                      controller: _owner,
                      enabled: !_busy,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Owner Name'),
                    ),
                    TextFormField(
                      controller: _phone,
                      enabled: !_busy,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Owner Phone'),
                      validator: _phoneError,
                    ),
                    TextFormField(
                      controller: _address,
                      enabled: !_busy,
                      maxLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(labelText: 'Address'),
                    ),
                    TextFormField(
                      controller: _upi,
                      enabled: !_busy,
                      autocorrect: false,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'UPI ID',
                        helperText: 'A business/merchant UPI ID works best; '
                            'personal IDs may be limited for QR payments.',
                        helperMaxLines: 3,
                      ),
                    ),
                    if (upi.isNotEmpty && !_upiShape.hasMatch(upi))
                      Text('Check the UPI ID', style: errorStyle),
                    TextFormField(
                      controller: _gstin,
                      enabled: !_busy,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(labelText: 'GSTIN'),
                    ),
                    TextFormField(
                      controller: _prefix,
                      enabled: !_busy,
                      decoration: const InputDecoration(labelText: 'Bill Prefix'),
                      validator: (value) => billPrefixError(value ?? ''),
                    ),
                    if (logo != null) ShopLogoPreview(bytes: logo),
                    if (_logoError case final message?) Text(message, style: errorStyle),
                    Wrap(
                      spacing: AppSpacing.compact,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _chooseLogo,
                          icon: const Icon(Icons.photo_outlined),
                          label: Text(_picking ? 'Preparing logo…' : 'Change logo'),
                        ),
                        if (logo != null)
                          TextButton(
                            onPressed: _busy ? null : () => setState(() {
                              _newLogo = null;
                              _clearLogo = widget.profile.logoBytes != null;
                              _logoError = null;
                            }),
                            child: const Text('Remove logo'),
                          ),
                      ],
                    ),
                    if (_saveError case final message?) Text(message, style: errorStyle),
                    FilledButton(
                      onPressed: _busy ? null : _save,
                      child: Text(_saving ? 'Saving…' : 'Save'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
