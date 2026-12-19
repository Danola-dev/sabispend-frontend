import 'api_client.dart';
import 'kyc_upgrade_api.dart';
import 'token_storage.dart';

/// The limits of one wallet tier, as agreed with 9PSB (set on the server in WALLET_TIER_LIMITS).
class TierLimit {
  final int tier;
  final String? maximumDeposit; // highest single deposit
  final String? maximumBalance; // highest balance; null = no limit

  TierLimit({required this.tier, this.maximumDeposit, this.maximumBalance});

  factory TierLimit.fromJson(Map<String, dynamic> json) => TierLimit(
    tier: (json['tier'] as num?)?.toInt() ?? 1,
    maximumDeposit: json['maximum_deposit']?.toString(),
    maximumBalance: json['maximum_balance']?.toString(),
  );

  /// 50000 -> ₦50,000. A missing value is shown as [ifNull].
  static String money(String? raw, {String ifNull = 'No limit'}) {
    if (raw == null || raw.isEmpty) return ifNull;
    final value = double.tryParse(raw);
    if (value == null) return raw;
    final whole = value.round().toString();
    final buffer = StringBuffer();
    for (int i = 0; i < whole.length; i++) {
      if (i != 0 && (whole.length - i) % 3 == 0) buffer.write(',');
      buffer.write(whole[i]);
    }
    return '₦$buffer';
  }

  String get depositText => money(maximumDeposit, ifNull: '—');
  String get balanceText => money(maximumBalance);

  String get depositLine => 'Single deposit up to $depositText';
  String get balanceLine => maximumBalance == null
      ? 'No limit on your balance'
      : 'Balance up to $balanceText';

  /// One sentence for places with little room.
  String get summary => maximumBalance == null
      ? 'Receive up to $depositText at a time. No balance limit.'
      : 'Receive up to $depositText at a time and hold up to $balanceText.';
}

class KYCStatus {
  final String status; // 'not_submitted' | 'otp_pending' | 'active' | 'failed'
  final String? failureReason;
  final String? maskedPhone;
  final int walletTier; // 1 = BVN only; 2 / 3 after an approved upgrade
  final bool
  ninOnFile; // true if the user gave their NIN (at tier 1, or at the tier 2 upgrade)
  final bool
  bvnOnFile; // true if the user gave their BVN (at tier 1, or at the tier 2 upgrade)
  final TierLimit? tierLimits; // limits of the user's current tier
  final String upgradeStatus; // 'none' | 'pending' | 'approved' | 'declined'
  final String? upgradeMessage;
  final String? dedicatedAccountNumber;
  final String? dedicatedAccountBankName;
  final String? dedicatedAccountName;

  KYCStatus({
    required this.status,
    this.failureReason,
    this.maskedPhone,
    this.walletTier = 1,
    this.ninOnFile = false,
    this.bvnOnFile = true,
    this.tierLimits,
    this.upgradeStatus = 'none',
    this.upgradeMessage,
    this.dedicatedAccountNumber,
    this.dedicatedAccountBankName,
    this.dedicatedAccountName,
  });

  factory KYCStatus.fromJson(Map<String, dynamic> json) {
    return KYCStatus(
      status: json['status'] as String,
      failureReason: json['failure_reason'] as String?,
      maskedPhone: json['masked_phone'] as String?,
      walletTier: (json['wallet_tier'] as num?)?.toInt() ?? 1,
      ninOnFile: (json['nin_on_file'] as bool?) ?? false,
      bvnOnFile: (json['bvn_on_file'] as bool?) ?? true,
      tierLimits: json['tier_limits'] is Map<String, dynamic>
          ? TierLimit.fromJson(json['tier_limits'] as Map<String, dynamic>)
          : null,
      upgradeStatus: (json['upgrade_status'] as String?) ?? 'none',
      upgradeMessage: json['upgrade_message'] as String?,
      dedicatedAccountNumber: json['dedicated_account_number'] as String?,
      dedicatedAccountBankName: json['dedicated_account_bank_name'] as String?,
      dedicatedAccountName: json['dedicated_account_name'] as String?,
    );
  }

  bool get isActive => status == 'active';
  bool get isFailed => status == 'failed';
  bool get isOtpPending => status == 'otp_pending';
  bool get isUpgradePending => upgradeStatus == 'pending';
  bool get isUpgradeDeclined => upgradeStatus == 'declined';
}

class KYCApi {
  /// Step 1. SECURITY: the BVN or NIN travels only to YOUR backend, over the same
  /// authenticated connection as every other API call.
  ///
  /// [idType] is 'bvn' or 'nin': the ID the user chose, and [idNumber] its 11 digits.
  /// [dateOfBirth] is sent as yyyy-MM-dd and [gender] as 'male' or 'female'.
  /// [pep] is 'YES' or 'NO' (politically exposed person). [photoPath] is the user's own photo
  /// (JPG/PNG, at most 500KB), so this goes out as a file upload and can throw [UpgradeException].
  /// [phoneNumber] is the 11-digit number the backend sends to 9PSB.
  /// 9PSB sends a 6-digit code to the phone linked to that BVN or NIN; the result then
  /// has status 'otp_pending' and the user continues with [verifyOtp].
  static Future<KYCStatus> submitKYC({
    required String idType,
    required String idNumber,
    required String firstName,
    required String lastName,
    required String dateOfBirth,
    required String gender,
    required String address,
    required String pep,
    required String photoPath,
    required String phoneNumber,
  }) {
    return KYCUpgradeApi.postMultipart(
      '/kyc/submit/',
      {
        'id_type': idType,
        'id_number': idNumber,
        'first_name': firstName,
        'last_name': lastName,
        'date_of_birth': dateOfBirth,
        'gender': gender,
        'address': address,
        'pep': pep,
        'phone_number': phoneNumber,
      },
      {'user_photo': photoPath},
    );
  }

  /// Step 2. Confirms the 6-digit code. On success the backend opens the
  /// user's 9PSB account number and the result has status 'active'.
  static Future<KYCStatus> verifyOtp({required String otp}) async {
    final token = await TokenStorage.getAccessToken();

    final response = await ApiClient.post('/kyc/verify-otp/', {
      'otp': otp,
    }, accessToken: token);
    return KYCStatus.fromJson(response);
  }

  static Future<KYCStatus> getStatus() async {
    final token = await TokenStorage.getAccessToken();
    final response = await ApiClient.get('/kyc/status/', accessToken: token);
    return KYCStatus.fromJson(response);
  }
}
