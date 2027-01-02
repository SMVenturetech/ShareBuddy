import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import 'auth_storage.dart';
import 'offline_queue_service.dart';

class ApiException implements Exception {
  final String message;
  final int statusCode;

  ApiException(this.message, [this.statusCode = 0]);

  @override
  String toString() => message;
}

class ApiClient {
  final AuthStorage storage;
  final OfflineQueueService offlineCache;
  bool lastReadWasOfflineCache = false;

  ApiClient(this.storage, [OfflineQueueService? cache])
      : offlineCache = cache ?? OfflineQueueService();

  Future<Map<String, String>> _headers({bool authenticated = true}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (authenticated) {
      final token = await storage.getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final baseUrl = await storage.getBaseUrl();
    if (baseUrl.isEmpty) {
      throw ApiException('Please configure your backend URL first.');
    }
    final uri = Uri.parse('$baseUrl$path');
    final headers = await _headers(authenticated: authenticated);

    late http.Response response;
    try {
      switch (method) {
        case 'GET':
          response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
          break;
        case 'POST':
          response = await http
              .post(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(const Duration(seconds: 15));
          break;
        case 'PUT':
          response = await http
              .put(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(const Duration(seconds: 15));
          break;
        case 'DELETE':
          response = await http.delete(uri, headers: headers).timeout(const Duration(seconds: 15));
          break;
        default:
          throw ApiException('Unsupported HTTP method: $method');
      }
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('Network error: Unable to reach cloud server ($e)');
    }

    Map<String, dynamic> decoded = {};
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body) as Map<String, dynamic>;
      } catch (_) {
        throw ApiException('Unexpected server response (${response.statusCode})', response.statusCode);
      }
    }

    if (response.statusCode >= 400) {
      final msg = (decoded['error'] as String?) ?? 'Request failed (${response.statusCode})';
      throw ApiException(msg, response.statusCode);
    }

    return decoded;
  }

  Future<void> testConnection() async {
    await _request('GET', '/api/health', authenticated: false);
  }

  Future<String> sendSignupOtp({
    required String name,
    required String email,
  }) async {
    final data = await _request(
      'POST',
      '/api/auth/send-signup-otp',
      authenticated: false,
      body: {'name': name, 'email': email},
    );
    return (data['message'] as String?) ?? 'Verification code sent.';
  }

  Future<({String token, AppUser user})> register({
    required String name,
    required String email,
    required String password,
    required String otp,
    String? upiId,
    String? whatsappPhone,
  }) async {
    final data = await _request(
      'POST',
      '/api/auth/register',
      authenticated: false,
      body: {
        'name': name,
        'email': email,
        'password': password,
        'otp': otp,
        if (upiId != null && upiId.trim().isNotEmpty) 'upiId': upiId.trim(),
        if (whatsappPhone != null && whatsappPhone.trim().isNotEmpty)
          'whatsappPhone': whatsappPhone.trim(),
      },
    );
    return (
      token: data['token'] as String,
      user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
    );
  }

  Future<({String token, AppUser user})> login({
    required String email,
    required String password,
  }) async {
    final data = await _request(
      'POST',
      '/api/auth/login',
      authenticated: false,
      body: {'email': email, 'password': password},
    );
    return (
      token: data['token'] as String,
      user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
    );
  }

  Future<({String token, AppUser user})> googleSignIn({required String idToken}) async {
    final data = await _request(
      'POST',
      '/api/auth/google',
      authenticated: false,
      body: {'idToken': idToken},
    );
    return (
      token: data['token'] as String,
      user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
    );
  }

  Future<String> sendEmailLoginOtp({required String email, String? name}) async {
    final data = await _request(
      'POST',
      '/api/auth/email-otp/send',
      authenticated: false,
      body: {
        'email': email,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      },
    );
    return (data['message'] as String?) ?? 'Login code sent to $email.';
  }

  Future<({String token, AppUser user})> verifyEmailLoginOtp({
    required String email,
    required String otp,
    String? name,
  }) async {
    final data = await _request(
      'POST',
      '/api/auth/email-otp/verify',
      authenticated: false,
      body: {
        'email': email,
        'otp': otp,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      },
    );
    return (
      token: data['token'] as String,
      user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
    );
  }

  Future<AppUser> fetchMe() async {
    final data = await _request('GET', '/api/auth/me');
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<AppUser> updateProfile({
    required String name,
    String? avatarData,
    bool updateAvatar = false,
    String? upiId,
    bool updateUpi = false,
    String? whatsappPhone,
    bool updateWhatsapp = false,
  }) async {
    final body = <String, dynamic>{'name': name};
    if (updateAvatar) {
      body['avatarData'] = avatarData;
    }
    if (updateUpi) {
      body['upiId'] = upiId;
    }
    if (updateWhatsapp) {
      body['whatsappPhone'] = whatsappPhone;
    }
    final data = await _request('PUT', '/api/auth/me', body: body);
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> deleteAccount() async {
    await _request('DELETE', '/api/auth/me');
  }

  Future<String> requestPasswordReset({required String email}) async {
    final data = await _request(
      'POST',
      '/api/auth/forgot-password',
      authenticated: false,
      body: {'email': email},
    );
    return (data['message'] as String?) ??
        'If an account exists for that email, a 6-digit reset code has been sent.';
  }

  Future<String> resetPassword({
    required String email,
    required String otp,
    required String newPassword,
  }) async {
    final data = await _request(
      'POST',
      '/api/auth/reset-password',
      authenticated: false,
      body: {'email': email, 'otp': otp, 'newPassword': newPassword},
    );
    return (data['message'] as String?) ??
        'Password updated. You can now log in with your new password.';
  }

  Future<OverallSummary> fetchSummary() async {
    try {
      final data = await _request('GET', '/api/summary');
      lastReadWasOfflineCache = false;
      await offlineCache.cacheSummaryJson(data);
      return OverallSummary.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 0) {
        final cached = await offlineCache.readCachedSummary();
        if (cached != null) {
          lastReadWasOfflineCache = true;
          return cached;
        }
      }
      rethrow;
    }
  }

  Future<List<GroupSummary>> fetchGroups() async {
    try {
      final data = await _request('GET', '/api/groups');
      lastReadWasOfflineCache = false;
      await offlineCache.cacheGroupsJson(data);
      final raw = data['groups'] as List<dynamic>? ?? [];
      return raw.map((e) => GroupSummary.fromJson(e as Map<String, dynamic>)).toList();
    } on ApiException catch (e) {
      if (e.statusCode == 0) {
        final cached = await offlineCache.readCachedGroups();
        if (cached != null) {
          lastReadWasOfflineCache = true;
          return cached;
        }
      }
      rethrow;
    }
  }

  Future<GroupSummary> createGroup({
    required String name,
    required String currency,
    String groupType = 'trip',
    String tripMode = 'friends',
    String? avatarData,
  }) async {
    final data = await _request(
      'POST',
      '/api/groups',
      body: {
        'name': name,
        'currency': currency,
        'groupType': groupType,
        if (groupType == 'trip') 'tripMode': tripMode,
        if (avatarData != null && avatarData.isNotEmpty) 'avatarData': avatarData,
      },
    );
    return GroupSummary.fromJson(data['group'] as Map<String, dynamic>);
  }

  Future<void> updateGroup({
    required String groupId,
    String? name,
    String? avatarData,
    bool updateAvatar = false,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (updateAvatar) body['avatarData'] = avatarData;
    await _request('PUT', '/api/groups/$groupId', body: body);
  }

  Future<void> joinGroupByCode(String inviteCode) async {
    await _request('POST', '/api/groups/join', body: {'inviteCode': inviteCode});
  }

  Future<void> completeGroup(String groupId) async {
    await _request('POST', '/api/groups/$groupId/complete');
  }

  Future<void> reopenGroup(String groupId) async {
    await _request('POST', '/api/groups/$groupId/reopen');
  }

  Future<void> archiveGroup(String groupId) async {
    await _request('POST', '/api/groups/$groupId/archive');
  }

  Future<void> unarchiveGroup(String groupId) async {
    await _request('POST', '/api/groups/$groupId/unarchive');
  }

  Future<GroupDetail> fetchGroupDetail(String groupId) async {
    try {
      final data = await _request('GET', '/api/groups/$groupId');
      lastReadWasOfflineCache = false;
      await offlineCache.cacheGroupDetailJson(groupId, data);
      return GroupDetail.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 0) {
        final cached = await offlineCache.readCachedGroupDetail(groupId);
        if (cached != null) {
          lastReadWasOfflineCache = true;
          return cached;
        }
      }
      rethrow;
    }
  }

  Future<void> addMemberByEmail({required String groupId, required String email}) async {
    await _request('POST', '/api/groups/$groupId/members', body: {'email': email});
  }

  Future<AppUser> addGuestMember({
    required String groupId,
    required String name,
    String? whatsappPhone,
    String? upiId,
  }) async {
    final data = await _request('POST', '/api/groups/$groupId/guests', body: {
      'name': name,
      if (whatsappPhone != null && whatsappPhone.trim().isNotEmpty)
        'whatsappPhone': whatsappPhone.trim(),
      if (upiId != null && upiId.trim().isNotEmpty) 'upiId': upiId.trim(),
    });
    return AppUser.fromJson(data['member'] as Map<String, dynamic>);
  }

  Future<void> setMemberFamilyGroup({
    required String groupId,
    required String userId,
    String? familyGroup,
  }) async {
    await _request('PUT', '/api/groups/$groupId/members/$userId/family', body: {
      'familyGroup': familyGroup,
    });
  }

  Future<void> createExpense({
    required String groupId,
    required String description,
    required int amountCents,
    required String paidBy,
    List<Map<String, dynamic>>? payers,
    required String splitType,
    int adjustmentCents = 0,
    List<Map<String, dynamic>>? items,
    required String category,
    required String expenseDate,
    required List<Map<String, dynamic>> splits,
    Map<String, dynamic>? recurring,
    String? recurringBillId,
    String? clientMutationId,
  }) async {
    await _request('POST', '/api/groups/$groupId/expenses', body: {
      'description': description,
      'amountCents': amountCents,
      'paidBy': paidBy,
      if (payers != null && payers.isNotEmpty) 'payers': payers,
      'splitType': splitType,
      if (splitType == 'items') 'adjustmentCents': adjustmentCents,
      if (items != null && items.isNotEmpty) 'items': items,
      'category': category,
      'expenseDate': expenseDate,
      'splits': splits,
      if (recurring != null) 'recurring': recurring,
      if (recurringBillId != null) 'recurringBillId': recurringBillId,
      if (clientMutationId != null && clientMutationId.isNotEmpty)
        'clientMutationId': clientMutationId,
    });
  }

  Future<void> postRecurringBill({
    required String groupId,
    required String billId,
    int? amountCents,
    String? description,
    List<Map<String, dynamic>>? splits,
  }) async {
    await _request('POST', '/api/groups/$groupId/recurring/$billId/post', body: {
      if (amountCents != null) 'amountCents': amountCents,
      if (description != null) 'description': description,
      if (splits != null) 'splits': splits,
    });
  }

  Future<void> skipRecurringBill({
    required String groupId,
    required String billId,
  }) async {
    await _request('POST', '/api/groups/$groupId/recurring/$billId/skip');
  }

  Future<void> deleteRecurringBill({
    required String groupId,
    required String billId,
  }) async {
    await _request('DELETE', '/api/groups/$groupId/recurring/$billId');
  }

  Future<void> updateExpense({
    required String groupId,
    required String expenseId,
    required String description,
    required int amountCents,
    required String paidBy,
    List<Map<String, dynamic>>? payers,
    required String splitType,
    int adjustmentCents = 0,
    List<Map<String, dynamic>>? items,
    required String category,
    required String expenseDate,
    required List<Map<String, dynamic>> splits,
  }) async {
    await _request('PUT', '/api/groups/$groupId/expenses/$expenseId', body: {
      'description': description,
      'amountCents': amountCents,
      'paidBy': paidBy,
      if (payers != null && payers.isNotEmpty) 'payers': payers,
      'splitType': splitType,
      if (splitType == 'items') 'adjustmentCents': adjustmentCents,
      if (items != null && items.isNotEmpty) 'items': items,
      'category': category,
      'expenseDate': expenseDate,
      'splits': splits,
    });
  }

  Future<void> deleteExpense({required String groupId, required String expenseId}) async {
    await _request('DELETE', '/api/groups/$groupId/expenses/$expenseId');
  }

  Future<void> createSettlement({
    required String groupId,
    required String fromUserId,
    required String toUserId,
    required int amountCents,
    String method = 'manual',
    String? receiptRef,
    String note = '',
  }) async {
    await _request('POST', '/api/groups/$groupId/settlements', body: {
      'fromUserId': fromUserId,
      'toUserId': toUserId,
      'amountCents': amountCents,
      'method': method,
      if (receiptRef != null && receiptRef.trim().isNotEmpty)
        'receiptRef': receiptRef.trim(),
      'note': note,
    });
  }

  Future<void> deleteSettlement({
    required String groupId,
    required String settlementId,
  }) async {
    await _request('DELETE', '/api/groups/$groupId/settlements/$settlementId');
  }

  Future<({bool sent, bool emailSent})> sendPaymentReminder({
    required String groupId,
    required String fromUserId,
    required String toUserId,
    required int amountCents,
    String kind = 'due_reminder',
  }) async {
    final data = await _request('POST', '/api/groups/$groupId/remind', body: {
      'fromUserId': fromUserId,
      'toUserId': toUserId,
      'amountCents': amountCents,
      'kind': kind,
    });
    return (
      sent: data['sent'] == true,
      emailSent: data['emailSent'] == true,
    );
  }

  Future<void> dismissReminder(String reminderId) async {
    await _request('POST', '/api/reminders/$reminderId/dismiss');
  }
}
