import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:first_app/app_colors.dart';
import 'package:first_app/kyc_api.dart';
import 'package:first_app/api_client.dart';
import 'package:first_app/kyc_upgrade_api.dart';

/// Two steps:
///   1. details + BVN or NIN (the user's choice) -> 9PSB sends a code to the phone linked to that ID
///   2. enter the 6-digit code -> the user's personal 9PSB account number is created
class BvnKycScreen extends StatefulWidget {
  const BvnKycScreen({super.key});

  @override
  State<BvnKycScreen> createState() => _BvnKycScreenState();
}

class _BvnKycScreenState extends State<BvnKycScreen> {
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _idNumber = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  DateTime? _dob;
  String? _gender; // 'male' | 'female'
  String _idType = 'bvn'; // 'bvn' | 'nin'
  bool _pep = false;
  String? _photoPath;

  bool _isSubmitting = false;
  bool _isChecking = true;
  String? _error;
  KYCStatus? _result;

  @override
  void initState() {
    super.initState();
    _checkExistingStatus();
  }

  /// A returning user with an account number sees it at once; one part-way through sees the code step.
  Future<void> _checkExistingStatus() async {
    try {
      final status = await KYCApi.getStatus();
      if (mounted && (status.isActive || status.isOtpPending)) {
        setState(() => _result = status);
      }
    } catch (_) {
      // Show the blank form.
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _firstName,
      _lastName,
      _idNumber,
      _address,
      _phone,
      _otp,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _canSubmit =>
      _firstName.text.trim().isNotEmpty &&
      _lastName.text.trim().isNotEmpty &&
      _idNumber.text.length == 11 &&
      _phone.text.length == 11 &&
      _dob != null &&
      _gender != null &&
      _address.text.trim().length >= 5 &&
      _photoPath != null &&
      !_isSubmitting;

  bool get _canVerify => _otp.text.length == 6 && !_isSubmitting;

  String _two(int n) => n.toString().padLeft(2, '0');

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: DateTime(now.year - 18, now.month, now.day),
      helpText: 'Date of birth (as on your BVN or NIN)',
    );
    if (picked != null && mounted) setState(() => _dob = picked);
  }

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a selfie'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    // Let the sheet finish closing before the camera opens (avoids a freeze on iPhones).
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 1024,
        imageQuality: 50,
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Couldn\'t open the camera. Check camera access in Settings, or choose a photo from your gallery.',
        );
      }
      return;
    }
    if (picked == null || !mounted) return;

    final size = await File(picked.path).length();
    if (!mounted) return;
    if (size > 500 * 1024) {
      setState(
        () => _error =
            'That photo is too large (over 500KB). Take it again or choose a smaller one.',
      );
      return;
    }
    setState(() {
      _photoPath = picked!.path;
      _error = null;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    String? error;
    KYCStatus? result;
    try {
      final d = _dob!;
      result = await KYCApi.submitKYC(
        idType: _idType,
        idNumber: _idNumber.text,
        firstName: _firstName.text.trim(),
        lastName: _lastName.text.trim(),
        dateOfBirth: '${d.year}-${_two(d.month)}-${_two(d.day)}',
        gender: _gender!,
        address: _address.text.trim(),
        pep: _pep ? 'YES' : 'NO',
        photoPath: _photoPath!,
        phoneNumber: _phone.text,
      );
    } on ApiException catch (e) {
      error = e.message;
    } on UpgradeException catch (e) {
      error = e.message;
    } catch (_) {
      error =
          'Couldn\'t reach the server. Check your connection and try again.';
    }
    if (!mounted) return;
    _otp.clear();
    setState(() {
      _isSubmitting = false;
      _error = error;
      if (result != null) _result = result;
    });
  }

  Future<void> _verifyOtp() async {
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    String? error;
    KYCStatus? result;
    try {
      result = await KYCApi.verifyOtp(otp: _otp.text);
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error =
          'Couldn\'t reach the server. Check your connection and try again.';
    }
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _error = error;
      if (result != null) _result = result;
    });
  }

  void _startOver() {
    setState(() {
      _result = null;
      _error = null;
      _otp.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final title = r == null
        ? 'Verify your identity'
        : r.isActive
        ? 'You\'re verified'
        : r.isOtpPending
        ? 'Enter your code'
        : 'Verification';
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: r?.isActive != true,
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        child: _isChecking
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.teal),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: r == null
                    ? _buildForm()
                    : r.isActive
                    ? _buildSuccess()
                    : r.isFailed
                    ? _buildFailed()
                    : r.isOtpPending
                    ? _buildOtp()
                    : _buildForm(),
              ),
      ),
    );
  }

  Widget _errorBox(String message) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFDECEC),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(message, style: const TextStyle(color: Color(0xFFD64545))),
  );

  Widget _buildForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'One quick step before you fund your wallet',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'We\'ll text a code to the phone number linked to your BVN or NIN, then '
          'create a personal 9PSB account number just for you.',
          style: TextStyle(fontSize: 15.5, height: 1.5),
        ),
        const SizedBox(height: 24),
        if (_error != null) _errorBox(_error!),
        _field('First name', _firstName, 'Danola'),
        _field('Last name', _lastName, 'Okafor'),
        _label('Date of birth'),
        OutlinedButton.icon(
          onPressed: _pickDob,
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
          label: Text(
            _dob == null
                ? 'DD/MM/YYYY'
                : '${_two(_dob!.day)}/${_two(_dob!.month)}/${_dob!.year}',
          ),
        ),
        const SizedBox(height: 18),
        _label('Gender'),
        _choice({'male': 'Male', 'female': 'Female'}, _gender, (v) {
          setState(() => _gender = v);
        }),
        _field(
          'Home address',
          _address,
          '12 Allen Avenue, Ikeja, Lagos',
          maxLength: 100,
        ),
        _field(
          'Phone number',
          _phone,
          '08012345678',
          maxLength: 11,
          digits: true,
        ),
        _label('Which ID should we use?'),
        _choice({'bvn': 'BVN', 'nin': 'NIN'}, _idType, (v) {
          setState(() {
            if (v != _idType) _idNumber.clear();
            _idType = v;
          });
        }),
        _field(
          _idType == 'bvn'
              ? 'Bank Verification Number (BVN)'
              : 'National Identification Number (NIN)',
          _idNumber,
          '12345678901',
          maxLength: 11,
          digits: true,
        ),
        Text(
          _idType == 'bvn'
              ? 'Dial *565*0# on your registered phone if you don\'t know your BVN.'
              : 'Your NIN is the 11-digit number on your NIN slip or in the NIMC app.',
          style: const TextStyle(fontSize: 13.5),
        ),
        const SizedBox(height: 14),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _pep,
          activeColor: AppColors.teal,
          title: const Text('I hold, or recently held, a senior public office'),
          subtitle: const Text('Politically exposed person'),
          onChanged: (v) => setState(() => _pep = v),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: _photoPath == null
              ? const Icon(
                  Icons.add_a_photo_outlined,
                  color: AppColors.teal,
                  size: 40,
                )
              : Image.file(
                  File(_photoPath!),
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                ),
          title: const Text('Your photo'),
          subtitle: Text(
            _photoPath == null
                ? 'A clear selfie with your face visible'
                : 'Added. Tap to change.',
          ),
          onTap: _isSubmitting ? null : _pickPhoto,
        ),
        const SizedBox(height: 24),
        _primaryButton('Send me a code', _canSubmit, _submit),
        const SizedBox(height: 12),
        const Text(
          'Verified securely through 9PSB (9Payment Service Bank).',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildOtp() {
    final phone = _result?.maskedPhone ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Enter the code we sent you',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          phone.isEmpty
              ? 'We sent a 6-digit code to the phone number linked to your BVN or NIN. It expires in 10 minutes.'
              : 'We sent a 6-digit code to $phone, the phone number linked to your BVN or NIN. It expires in 10 minutes.',
          style: const TextStyle(fontSize: 15.5, height: 1.5),
        ),
        const SizedBox(height: 24),
        if (_error != null) _errorBox(_error!),
        _label('6-digit code'),
        TextField(
          controller: _otp,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          style: const TextStyle(
            fontSize: 20,
            letterSpacing: 4,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            hintText: '123456',
            filled: true,
            fillColor: AppColors.card,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 28),
        _primaryButton('Verify and generate account', _canVerify, _verifyOtp),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _isSubmitting ? null : _startOver,
            child: const Text('Didn\'t get a code? Start again'),
          ),
        ),
      ],
    );
  }

  Widget _buildFailed() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 30),
        const Icon(Icons.close_rounded, color: Color(0xFFD64545), size: 56),
        const SizedBox(height: 18),
        const Text(
          'We couldn\'t verify those details',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          _result?.failureReason ??
              'Please double-check your details and try again.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 28),
        _primaryButton('Try again', true, _startOver),
      ],
    );
  }

  Widget _buildSuccess() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 30),
        const Icon(Icons.check_circle, color: AppColors.teal, size: 64),
        const SizedBox(height: 18),
        const Text(
          'Here\'s your personal account number. Fund your wallet anytime by transferring to it.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Text(
          _result?.dedicatedAccountBankName ?? '',
          textAlign: TextAlign.center,
        ),
        SelectableText(
          _result?.dedicatedAccountNumber ?? '',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 28),
        _primaryButton('Done', true, () => Navigator.of(context).pop(true)),
      ],
    );
  }

  Widget _primaryButton(String label, bool enabled, VoidCallback onTap) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.tealDark,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
      onPressed: enabled ? onTap : null,
      child: _isSubmitting
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
    ),
  );

  Widget _field(
    String label,
    TextEditingController controller,
    String hint, {
    int? maxLength,
    bool digits = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label(label),
          TextField(
            controller: controller,
            keyboardType: digits ? TextInputType.number : TextInputType.text,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [
              if (digits) FilteringTextInputFormatter.digitsOnly,
              if (maxLength != null)
                LengthLimitingTextInputFormatter(maxLength),
            ],
            decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: AppColors.card,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }

  Widget _choice(
    Map<String, String> options,
    String? selected,
    ValueChanged<String> onSelected,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Wrap(
        spacing: 12,
        children: [
          for (final o in options.entries)
            ChoiceChip(
              label: Text(o.value),
              selected: selected == o.key,
              onSelected: (_) => onSelected(o.key),
            ),
        ],
      ),
    );
  }
}
