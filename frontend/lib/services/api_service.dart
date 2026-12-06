import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'offline_storage_service.dart';

class ApiException implements Exception {
  final int? statusCode;
  final String message;

  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ApiService {
  // Environment-driven API URL passed via:
  // flutter run/build --dart-define=API_BASE_URL=https://your-api.onrender.com
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: '');
  static const String _legacyEnvBaseUrl = String.fromEnvironment('API_URL', defaultValue: '');

  // Production backend fallback URL (Render)
  static String productionBaseUrl = 'https://roomiepay-backend.onrender.com';

  // Local development default URL
  static const String localDefaultBaseUrl = 'http://127.0.0.1:8000';

  static String? _customBaseUrl;
  static String? _authToken;
  static Map<String, dynamic>? _currentUser;

  /// Optional callback fired centrally whenever any API returns 401 Unauthorized
  static VoidCallback? onUnauthorized;

  /// Sets a custom backend base URL at runtime
  static void setCustomBaseUrl(String url) {
    _customBaseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
  }

  /// Resolves the configurable backend API base URL
  static String get baseUrl {
    if (_customBaseUrl != null && _customBaseUrl!.isNotEmpty) {
      return _customBaseUrl!;
    }
    if (_envBaseUrl.isNotEmpty) {
      return _envBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    }
    if (_legacyEnvBaseUrl.isNotEmpty) {
      return _legacyEnvBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    }

    if (kIsWeb) {
      final host = Uri.base.host;
      final isLocalhost = host == 'localhost' || host == '127.0.0.1' || host.isEmpty;
      if (isLocalhost) {
        return localDefaultBaseUrl;
      }
      return productionBaseUrl;
    } else {
      if (kDebugMode) {
        if (defaultTargetPlatform == TargetPlatform.android) {
          return 'http://10.0.2.2:8000';
        }
        return localDefaultBaseUrl;
      }
      return productionBaseUrl;
    }
  }

  static bool get isAuthenticated => _authToken != null && _authToken!.isNotEmpty;
  static String? get authToken => _authToken;
  static Map<String, dynamic>? get currentUser => _currentUser;
  static String get currentUserName =>
      (_currentUser?['name'] as String?)?.isNotEmpty == true
          ? _currentUser!['name'] as String
          : 'You (Manya)';

  /// Restore persisted JWT session on app launch
  static Future<void> restoreSession() async {
    _authToken ??= await OfflineStorageService.getAuthToken();
    _currentUser ??= await OfflineStorageService.getCurrentUser();
  }

  /// Persist JWT token and user details
  static Future<void> setAuthSession(String token, Map<String, dynamic> user) async {
    _authToken = token;
    _currentUser = user;
    await OfflineStorageService.saveAuthToken(token);
    await OfflineStorageService.saveCurrentUser(user);
  }

  /// Clear JWT session on logout or 401
  static Future<void> clearAuthSession() async {
    _authToken = null;
    _currentUser = null;
    await OfflineStorageService.clearAuthSession();
  }

  /// Build headers with automatic JWT injection
  static Future<Map<String, String>> _buildHeaders({bool includeAuth = true}) async {
    if (includeAuth && (_authToken == null || _authToken!.isEmpty)) {
      _authToken = await OfflineStorageService.getAuthToken();
    }
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (includeAuth && _authToken != null && _authToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_authToken';
    }
    return headers;
  }

  /// Centralized HTTP handler with JWT injection & 401 / network error handling
  static Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool includeAuth = true,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = await _buildHeaders(includeAuth: includeAuth);

    try {
      late http.Response response;
      if (method == 'GET') {
        response = await http.get(uri, headers: headers).timeout(timeout);
      } else if (method == 'POST') {
        response = await http
            .post(uri, headers: headers, body: body != null ? jsonEncode(body) : null)
            .timeout(timeout);
      } else if (method == 'PUT') {
        response = await http
            .put(uri, headers: headers, body: body != null ? jsonEncode(body) : null)
            .timeout(timeout);
      } else if (method == 'DELETE') {
        response = await http.delete(uri, headers: headers).timeout(timeout);
      } else {
        throw ApiException('Unsupported HTTP method: $method');
      }

      if (response.statusCode == 401) {
        await clearAuthSession();
        onUnauthorized?.call();
        String detail = 'Session expired. Please sign in again.';
        try {
          final parsed = jsonDecode(response.body);
          if (parsed is Map && parsed['detail'] != null) {
            detail = parsed['detail'].toString();
          }
        } catch (_) {}
        throw ApiException(detail, statusCode: 401);
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (response.body.isEmpty) return {};
        return jsonDecode(response.body);
      }

      String errorMsg = 'Server error (${response.statusCode})';
      try {
        final parsed = jsonDecode(response.body);
        if (parsed is Map && parsed['detail'] != null) {
          errorMsg = parsed['detail'].toString();
        }
      } catch (_) {}
      throw ApiException(errorMsg, statusCode: response.statusCode);
    } on TimeoutException {
      throw ApiException('Request timed out. Check your connection to RoomiePay server.');
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException('Network error: Unable to reach backend ($e)');
    }
  }

  /// Check backend API & MongoDB connectivity status
  static Future<Map<String, dynamic>> checkHealth() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/api/health'))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {'status': 'error', 'detail': 'Server error: ${response.statusCode}'};
    } catch (e) {
      return {'status': 'disconnected', 'detail': e.toString()};
    }
  }

  /// Ensure an authenticated session exists (used seamlessly for demo quick-start)
  static Future<bool> ensureDemoSession() async {
    await restoreSession();
    if (isAuthenticated) return true;
    try {
      await login(emailOrName: 'manya.sharma@hostel.edu', password: r'Roomie@2026');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Login with email/username & password and persist JWT
  static Future<Map<String, dynamic>> login({
    required String emailOrName,
    String? password,
  }) async {
    final data = await _request(
      'POST',
      '/api/users/login',
      includeAuth: false,
      body: {
        'email_or_name': emailOrName,
        'password': password,
      },
    ) as Map<String, dynamic>;

    final token = data['access_token']?.toString() ?? '';
    final user = Map<String, dynamic>.from((data['user'] as Map?) ?? {});
    if (token.isNotEmpty) {
      await setAuthSession(token, user);
    }
    return data;
  }

  /// Sign up a new user with hashed password and persist JWT
  static Future<Map<String, dynamic>> register({
    required String name,
    String? email,
    String? upiId,
    String? password,
  }) async {
    final data = await _request(
      'POST',
      '/api/users/register',
      includeAuth: false,
      body: {
        'name': name,
        'email': email,
        'upi_id': upiId,
        'password': password,
      },
    ) as Map<String, dynamic>;

    final token = data['access_token']?.toString() ?? '';
    final user = Map<String, dynamic>.from((data['user'] as Map?) ?? {});
    if (token.isNotEmpty) {
      await setAuthSession(token, user);
    }
    return data;
  }

  /// Fetch current user profile
  static Future<Map<String, dynamic>> fetchCurrentUser() async {
    return await _request('GET', '/api/users/me') as Map<String, dynamic>;
  }

  /// Create a shared room/group (auto-generates invite room code)
  static Future<Map<String, dynamic>> createRoom({
    required String name,
    String category = 'Flatmates',
    List<String> members = const [],
  }) async {
    return await _request(
      'POST',
      '/api/rooms/',
      body: {
        'name': name,
        'category': category,
        'members': members,
      },
    ) as Map<String, dynamic>;
  }

  /// Join a room via 6-char room invite code
  static Future<Map<String, dynamic>> joinRoomByCode(String roomCode) async {
    return await _request(
      'POST',
      '/api/rooms/join',
      body: {'room_code': roomCode.trim().toUpperCase()},
    ) as Map<String, dynamic>;
  }

  /// List rooms for current user
  static Future<List<dynamic>> fetchRooms() async {
    return await _request('GET', '/api/rooms/') as List<dynamic>;
  }

  /// Fetch debt simplification & net balances for a room
  static Future<Map<String, dynamic>> fetchRoomBalances(String roomId) async {
    final encoded = Uri.encodeComponent(roomId);
    return await _request('GET', '/api/rooms/$encoded/balances') as Map<String, dynamic>;
  }

  /// 1. Fetch group expenses and total calculations
  static Future<Map<String, dynamic>> fetchGroupExpenses(String groupId) async {
    final encoded = Uri.encodeComponent(groupId);
    return await _request('GET', '/api/groups/$encoded/expenses') as Map<String, dynamic>;
  }

  /// 2. Save new expense (equal, exact, or percentage split) & update balances
  static Future<Map<String, dynamic>> createExpense({
    required String groupId,
    required String title,
    required double amount,
    required String category,
    required String paidBy,
    required List<String> participants,
    String splitType = 'equal',
    Map<String, double>? splitShares,
    String paymentApp = 'Google Pay',
    String? notes,
  }) async {
    return await _request(
      'POST',
      '/api/expenses/',
      body: {
        'group_id': groupId,
        'title': title,
        'amount': amount,
        'category': category,
        'paid_by': paidBy,
        'participants': participants,
        'split_type': splitType,
        'split_shares': splitShares,
        'payment_app': paymentApp,
        'notes': notes,
      },
    ) as Map<String, dynamic>;
  }

  /// Delete an expense & reverse balances
  static Future<void> deleteExpense(String expenseId) async {
    await _request('DELETE', '/api/expenses/$expenseId');
  }

  /// 3. Unified AI Expense Parser (/api/ai/parse-expense) supporting image OR text prompt
  static Future<Map<String, dynamic>> parseExpenseAI({
    Uint8List? imageBytes,
    String? filename,
    String? textPrompt,
  }) async {
    if (imageBytes != null) {
      return await uploadReceiptForAI(
        imageBytes: imageBytes,
        filename: filename ?? 'receipt.jpg',
        promptHint: textPrompt,
        useUnifiedEndpoint: true,
      );
    }

    if (textPrompt == null || textPrompt.trim().isEmpty) {
      throw ApiException('Please provide a bill photo or text description.');
    }

    return await _request(
      'POST',
      '/api/ai/parse-expense',
      body: {'text': textPrompt.trim()},
      timeout: const Duration(seconds: 15),
    ) as Map<String, dynamic>;
  }

  /// Upload receipt image for Gemini AI Parser (multipart)
  static Future<Map<String, dynamic>> uploadReceiptForAI({
    required Uint8List imageBytes,
    required String filename,
    String? promptHint,
    String? groupId,
    bool autoSave = false,
    bool useUnifiedEndpoint = false,
  }) async {
    final path = useUnifiedEndpoint ? '/api/ai/parse-expense' : '/api/ai/parse-receipt';
    final url = Uri.parse('$baseUrl$path');
    final headers = await _buildHeaders();

    try {
      final request = http.MultipartRequest('POST', url);
      if (headers['Authorization'] != null) {
        request.headers['Authorization'] = headers['Authorization']!;
      }

      request.files.add(
        http.MultipartFile.fromBytes('file', imageBytes, filename: filename),
      );

      if (promptHint != null && promptHint.isNotEmpty) {
        request.fields['prompt_hint'] = promptHint;
      }
      if (groupId != null && groupId.isNotEmpty) {
        request.fields['group_id'] = groupId;
      }
      if (!useUnifiedEndpoint) {
        request.fields['auto_save'] = autoSave.toString();
      }

      final streamedResponse = await request.send().timeout(const Duration(seconds: 25));
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 401) {
        await clearAuthSession();
        onUnauthorized?.call();
        throw ApiException('Unauthorized. Please log in again.', statusCode: 401);
      }

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      throw ApiException(
        'AI Receipt parse failed (${response.statusCode}): ${response.body}',
        statusCode: response.statusCode,
      );
    } catch (e) {
      debugPrint('[ApiService] uploadReceiptForAI error: $e');
      rethrow;
    }
  }

  /// Parse natural language expense text via Gemini AI NLP
  static Future<Map<String, dynamic>> parseExpenseText(String text, {String? groupId}) async {
    return await _request(
      'POST',
      '/api/ai/parse-expense',
      body: {
        'text': text,
        'group_id': groupId,
      },
      timeout: const Duration(seconds: 12),
    ) as Map<String, dynamic>;
  }

  /// 5. Record settlement payment between roomies
  static Future<Map<String, dynamic>> settleDebt({
    required String groupId,
    required String fromUser,
    required String toUser,
    required double amount,
    String? toUpi,
    String paymentMethod = 'UPI Direct',
    String? referenceId,
    String? notes,
  }) async {
    return await _request(
      'POST',
      '/api/settle/',
      body: {
        'group_id': groupId,
        'from_user': fromUser,
        'to_user': toUser,
        'to_upi': toUpi,
        'amount': amount,
        'payment_method': paymentMethod,
        'reference_id': referenceId,
        'notes': notes,
      },
    ) as Map<String, dynamic>;
  }

  /// 6. Fetch financial insights, category breakdown, & smart savings suggestions
  static Future<Map<String, dynamic>> fetchInsights(String groupId) async {
    final encoded = Uri.encodeComponent(groupId);
    return await _request('GET', '/api/insights/$encoded') as Map<String, dynamic>;
  }

  /// 7. Fetch pairwise simplified debts
  static Future<List<dynamic>> fetchDebts(String groupId) async {
    try {
      final encoded = Uri.encodeComponent(groupId);
      return await _request('GET', '/api/groups/$encoded/debts') as List<dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchDebts error: $e');
      return [];
    }
  }

  /// 8. Fetch recurring bills (Rent, WiFi, Electricity, Cook)
  static Future<List<dynamic>> fetchRecurringBills(String groupId) async {
    try {
      final encoded = Uri.encodeComponent(groupId);
      return await _request('GET', '/api/recurring/$encoded') as List<dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchRecurringBills error: $e');
      return [];
    }
  }

  /// 9. Create recurring bill
  static Future<Map<String, dynamic>> createRecurringBill({
    required String groupId,
    required String title,
    required double amount,
    required String category,
    required int dueDay,
    required List<String> splitAmong,
    String paidBy = 'You (Manya)',
    String? notes,
  }) async {
    return await _request(
      'POST',
      '/api/recurring/',
      body: {
        'group_id': groupId,
        'title': title,
        'amount': amount,
        'category': category,
        'due_day': dueDay,
        'paid_by': paidBy,
        'split_among': splitAmong,
        'notes': notes,
      },
    ) as Map<String, dynamic>;
  }

  /// 10. Split a recurring bill into an expense
  static Future<Map<String, dynamic>> splitRecurringBill(String billId) async {
    return await _request('POST', '/api/recurring/$billId/split') as Map<String, dynamic>;
  }

  /// 11. Delete a recurring bill
  static Future<void> deleteRecurringBill(String billId) async {
    try {
      await _request('DELETE', '/api/recurring/$billId');
    } catch (e) {
      debugPrint('[ApiService] deleteRecurringBill error: $e');
    }
  }

  /// 12. Fetch activity feed & settlement history
  static Future<List<dynamic>> fetchActivity(String groupId) async {
    try {
      final encoded = Uri.encodeComponent(groupId);
      return await _request('GET', '/api/activity/$encoded') as List<dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchActivity error: $e');
      return [];
    }
  }

  /// 13. Create Razorpay / UPI Payment Order
  static Future<Map<String, dynamic>> createPaymentOrder({
    required String groupId,
    required String fromUser,
    required String toUser,
    required double amount,
    String currency = 'INR',
    String? notes,
  }) async {
    return await _request(
      'POST',
      '/api/payments/create-order',
      body: {
        'group_id': groupId,
        'from_user': fromUser,
        'to_user': toUser,
        'amount': amount,
        'currency': currency,
        'notes': notes ?? 'RoomiePay Settlement',
      },
    ) as Map<String, dynamic>;
  }

  /// 14. Verify Razorpay / UPI Payment & automatically update balances
  static Future<Map<String, dynamic>> verifyPayment({
    required String groupId,
    required String fromUser,
    required String toUser,
    required double amount,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    String? razorpaySignature,
    String paymentMethod = 'Razorpay UPI',
    String? notes,
  }) async {
    return await _request(
      'POST',
      '/api/payments/verify',
      body: {
        'group_id': groupId,
        'from_user': fromUser,
        'to_user': toUser,
        'amount': amount,
        'razorpay_order_id': razorpayOrderId,
        'razorpay_payment_id': razorpayPaymentId,
        'razorpay_signature': razorpaySignature,
        'payment_method': paymentMethod,
        'notes': notes,
      },
    ) as Map<String, dynamic>;
  }

  /// 15. Fetch settlement transactions for a group
  static Future<List<dynamic>> fetchTransactions(String groupId) async {
    try {
      final encoded = Uri.encodeComponent(groupId);
      return await _request('GET', '/api/payments/transactions/$encoded') as List<dynamic>;
    } catch (e) {
      debugPrint('[ApiService] fetchTransactions error: $e');
      return [];
    }
  }
}
