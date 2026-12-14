// ignore_for_file: deprecated_member_use

import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../db/app_database.dart';
import '../../domain/phone.dart';
import '../../providers/app_providers.dart';
import '../../services/logo_processor.dart';

class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _shopName = TextEditingController();
  final _ownerName = TextEditingController();
  final _ownerPhone = TextEditingController();
  final _upiId = TextEditingController();
  final _address = TextEditingController();
  final _gstin = TextEditingController();
  final _billPrefix = TextEditingController(text: 'INV-');
  final _details = ExpansibleController();

  Uint8List? _logoBytes;
  String? _logoError;
  String? _saveError;
  bool _pickingLogo = false;
  bool _saving = false;

  @override
  void dispose() {
    _shopName.dispose();
    _ownerName.dispose();
    _ownerPhone.dispose();
    _upiId.dispose();
    _address.dispose();
    _gstin.dispose();
    _billPrefix.dispose();
    _details.dispose();
    super.dispose();
  }

  bool get _canSave =>
      !_saving && !_pickingLogo && _shopName.text.trim().isNotEmpty;

  String? _normalizedPhone() =>
      parseOptionalPhone(_ownerPhone.text, allowNonStandard: true);

  String? get _phoneError {
    try {
      _normalizedPhone();
      return null;
    } on FormatException {
      return 'Enter a phone number with 7 to 15 digits.';
    }
  }

  Future<void> _pickLogo() async {
    if (_pickingLogo || _saving) return;
    setState(() {
      _pickingLogo = true;
      _logoError = null;
    });

    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (!mounted || picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final processed = await compute(processShopLogoBytes, bytes);
      if (!mounted) return;
      setState(() => _logoBytes = processed);
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() => _logoError = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _logoError = 'Could not open that image. Try another file.');
    } finally {
      if (mounted) setState(() => _pickingLogo = false);
    }
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final String? phone;
    try {
      phone = _normalizedPhone();
    } on FormatException {
      _details.expand();
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });

    try {
      final db = ref.read(appDatabaseProvider);
      await db.into(db.shopProfile).insert(
        ShopProfileCompanion.insert(
          id: const Value(1),
          shopName: _shopName.text.trim(),
          ownerName: Value.absentIfNull(_optionalText(_ownerName)),
          ownerPhone: Value.absentIfNull(phone),
          upiId: Value.absentIfNull(_optionalText(_upiId)),
          address: Value.absentIfNull(_optionalText(_address)),
          gstin: Value.absentIfNull(_optionalText(_gstin)),
          billPrefix: Value.absentIfNull(_optionalText(_billPrefix)),
          logoBytes: Value.absentIfNull(_logoBytes),
          updatedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'Could not save your shop details. Try Start Billing again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set up your shop')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      TextField(
                        controller: _shopName,
                        autofocus: true,
                        enabled: !_saving,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Shop Name',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 16),
                      ExpansionTile(
                        controller: _details,
                        maintainState: true,
                        tilePadding: EdgeInsets.zero,
                        title: const Text('More shop details (optional)'),
                        children: [_buildOptionalDetails(context)],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_saveError case final message?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            message,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      FilledButton(
                        onPressed: _canSave ? _save : null,
                        child: Text(
                          _saving ? 'Saving shop details…' : 'Start Billing',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionalDetails(BuildContext context) {
    final upiId = _upiId.text.trim();
    final logo = _logoBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        TextField(
          controller: _ownerName,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Owner Name'),
        ),
        TextField(
          controller: _ownerPhone,
          enabled: !_saving,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: 'Owner Phone',
            errorText: _phoneError,
          ),
          onChanged: (_) => setState(() {}),
        ),
        TextField(
          controller: _upiId,
          enabled: !_saving,
          autocorrect: false,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Merchant UPI ID',
            helperText: 'Use a business or merchant UPI ID for payment QR codes.',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (upiId.isNotEmpty && !upiId.contains('@'))
          Text(
            'Include @ in your UPI ID to use it for payment QR codes.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        TextField(
          controller: _address,
          enabled: !_saving,
          textCapitalization: TextCapitalization.sentences,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Address'),
        ),
        TextField(
          controller: _gstin,
          enabled: !_saving,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'GSTIN'),
        ),
        TextField(
          controller: _billPrefix,
          enabled: !_saving,
          decoration: const InputDecoration(labelText: 'Bill Prefix'),
        ),
        if (logo != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Image.memory(
              logo,
              width: 72,
              height: 72,
              fit: BoxFit.cover,
              semanticLabel: 'Shop logo preview',
            ),
          ),
        if (_logoError case final message?)
          Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _saving || _pickingLogo ? null : _pickLogo,
              icon: const Icon(Icons.photo_outlined),
              label: Text(_pickingLogo ? 'Preparing logo…' : 'Choose Logo'),
            ),
            if (logo != null)
              TextButton(
                onPressed: _saving || _pickingLogo
                    ? null
                    : () => setState(() {
                        _logoBytes = null;
                        _logoError = null;
                      }),
                child: const Text('Remove Logo'),
              ),
          ],
        ),
      ],
    );
  }
}

String? _optionalText(TextEditingController controller) {
  final text = controller.text.trim();
  return text.isEmpty ? null : text;
}
