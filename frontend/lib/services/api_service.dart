import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiService {
  // Compile-time override passed via: flutter build web --dart-define=API_URL=https://your-api.com
  static const String _envBaseUrl = String.fromEnvironment('API_URL', defaultValue: '');

  // Default production backend URL (Render / Railway / Cloud Run)
  // Update this to your deployed backend URL:
  static String productionBaseUrl = 'https://roomiepay-backend.onrender.com';

  // Optional runtime override
  static String? _customBaseUrl;

  /// Sets a custom backend base URL at runtime (e.g. from app settings)
  static void setCustomBaseUrl(String url) {
    _customBaseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
  }

  /// Automatically resolves the correct backend API URL based on host environment:
  /// - Explicit runtime override if set
  /// - Explicit --dart-define=API_URL if provided at build time
  /// - If Web & running on localhost -> http://localhost:8000
  /// - If Web & hosted online (Firebase / Vercel) -> productionBaseUrl
  /// - If Android Emulator in debug -> http://10.0.2.2:8000
  /// - If Mobile app in release / physical device -> productionBaseUrl
  static String get baseUrl {
    if (_customBaseUrl != null && _customBaseUrl!.isNotEmpty) {
      return _customBaseUrl!;
    }

    if (_envBaseUrl.isNotEmpty) {
      return _envBaseUrl;
    }

    if (kIsWeb) {
      final host = Uri.base.host;
      final isLocalhost = host == 'localhost' || host == '127.0.0.1' || host.isEmpty;
      if (isLocalhost) {
        return 'http://localhost:8000';
      }
      // Running on Firebase Hosting (*.web.app), Vercel (*.vercel.app), or custom domain
      return productionBaseUrl;
    } else {
      // Mobile / Desktop
      if (kDebugMode) {
        if (defaultTargetPlatform == TargetPlatform.android) {
          return 'http://10.0.2.2:8000';
        }
        return 'http://localhost:8000';
      }
      return productionBaseUrl;
    }
  }

  // Headers for JSON requests
  static const Map<String, String> _headers = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  /// Check backend API & MongoDB connectivity status
  static Future<Map<String, dynamic>> checkHealth() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/api/health'))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return {'status': 'error', 'detail': 'Server error: ${response.statusCode}'};
    } catch (e) {
      return {'status': 'disconnected', 'detail': e.toString()};
    }
  }

  /// 1. Fetch group expenses and total calculations
  static Future<Map<String, dynamic>> fetchGroupExpenses(String groupId) async {
    final url = Uri.parse('$baseUrl/api/groups/$groupId/expenses');
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to load group expenses. HTTP ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('[ApiService] fetchGroupExpenses error: $e');
      rethrow;
    }
  }

  /// 2. Save new expense & automatically update member balances in MongoDB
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
    final url = Uri.parse('$baseUrl/api/expenses/');
    final payload = {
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
    };

    try {
      final response = await http.post(
        url,
        headers: _headers,
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode == 201 || response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to create expense: ${response.body}');
      }
    } catch (e) {
      debugPrint('[ApiService] createExpense error: $e');
      rethrow;
    }
  }

  /// 3. Upload receipt image for Gemini AI Parser (multipart)
  static Future<Map<String, dynamic>> uploadReceiptForAI({
    required Uint8List imageBytes,
    required String filename,
    String? promptHint,
    String? groupId,
    bool autoSave = false,
  }) async {
    final url = Uri.parse('$baseUrl/api/ai/parse-receipt');
    try {
      final request = http.MultipartRequest('POST', url);

      // Attach file
      final multipartFile = http.MultipartFile.fromBytes(
        'file',
        imageBytes,
        filename: filename,
      );
      request.files.add(multipartFile);

      // Form fields
      if (promptHint != null && promptHint.isNotEmpty) {
        request.fields['prompt_hint'] = promptHint;
      }
      if (groupId != null && groupId.isNotEmpty) {
        request.fields['group_id'] = groupId;
      }
      request.fields['auto_save'] = autoSave.toString();

      final streamedResponse = await request.send().timeout(const Duration(seconds: 25));
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('AI Receipt parse failed with status ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      debugPrint('[ApiService] uploadReceiptForAI error: $e');
      rethrow;
    }
  }

  /// 4. Parse natural language expense text via Gemini AI NLP
  static Future<Map<String, dynamic>> parseExpenseText(String text, {String? groupId}) async {
    final url = Uri.parse('$baseUrl/api/ai/parse-text');
    try {
      final response = await http.post(
        url,
        headers: _headers,
        body: jsonEncode({
          'text': text,
          'group_id': groupId,
        }),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('AI Text parse failed: ${response.body}');
      }
    } catch (e) {
      debugPrint('[ApiService] parseExpenseText error: $e');
      rethrow;
    }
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
    final url = Uri.parse('$baseUrl/api/settle/');
    try {
      final response = await http.post(
        url,
        headers: _headers,
        body: jsonEncode({
          'group_id': groupId,
          'from_user': fromUser,
          'to_user': toUser,
          'to_upi': toUpi,
          'amount': amount,
          'payment_method': paymentMethod,
          'reference_id': referenceId,
          'notes': notes,
        }),
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode == 201 || response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Settlement failed: ${response.body}');
      }
    } catch (e) {
      debugPrint('[ApiService] settleDebt error: $e');
      rethrow;
    }
  }

  /// 6. Fetch financial insights, category breakdown, & smart savings suggestions
  static Future<Map<String, dynamic>> fetchInsights(String groupId) async {
    final url = Uri.parse('$baseUrl/api/insights/$groupId');
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Failed to load insights: ${response.body}');
      }
    } catch (e) {
      debugPrint('[ApiService] fetchInsights error: $e');
      rethrow;
    }
  }

  /// 7. Fetch pairwise simplified debts
  static Future<List<dynamic>> fetchDebts(String groupId) async {
    final url = Uri.parse('$baseUrl/api/groups/$groupId/debts');
    try {
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as List<dynamic>;
      } else {
        return [];
      }
    } catch (e) {
      debugPrint('[ApiService] fetchDebts error: $e');
      return [];
    }
  }
}
