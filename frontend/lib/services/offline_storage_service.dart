import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineStorageService {
  static const String _keyExpensesPrefix = 'roomiepay_cached_expenses_';
  static const String _keyRecentList = 'roomiepay_recent_expenses';
  static const String _keyThemeMode = 'roomiepay_is_dark_theme';
  static const String _keyOfflineQueue = 'roomiepay_offline_sync_queue';
  static const String _keyLastSync = 'roomiepay_last_sync_time_';

  /// Save full group expenses payload to local cache
  static Future<void> saveGroupExpenses(String groupId, Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_keyExpensesPrefix$groupId', jsonEncode(data));
      await prefs.setString('$_keyLastSync$groupId', DateTime.now().toIso8601String());
    } catch (e) {
      debugPrint('[OfflineStorage] Error saving group expenses: $e');
    }
  }

  /// Retrieve cached group expenses payload if offline
  static Future<Map<String, dynamic>?> getCachedGroupExpenses(String groupId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString('$_keyExpensesPrefix$groupId');
      if (str != null && str.isNotEmpty) {
        return jsonDecode(str) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('[OfflineStorage] Error reading cached group expenses: $e');
    }
    return null;
  }

  /// Get human-readable last synced time
  static Future<String?> getLastSyncTime(String groupId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final iso = prefs.getString('$_keyLastSync$groupId');
      if (iso != null) {
        final dt = DateTime.tryParse(iso);
        if (dt != null) {
          final diff = DateTime.now().difference(dt);
          if (diff.inSeconds < 60) return 'Just now';
          if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
          if (diff.inHours < 24) return '${diff.inHours}h ago';
          return '${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
        }
      }
    } catch (_) {}
    return null;
  }

  /// Save recent expenses list for home screens
  static Future<void> saveRecentExpenses(List<Map<String, dynamic>> expenses) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cleanList = expenses.map((e) {
        final copy = Map<String, dynamic>.from(e);
        // Remove IconData or non-json serializable objects
        copy.remove('category');
        copy.remove('categoryColor');
        return copy;
      }).toList();
      await prefs.setString(_keyRecentList, jsonEncode(cleanList));
    } catch (e) {
      debugPrint('[OfflineStorage] Error saving recent expenses: $e');
    }
  }

  /// Retrieve cached recent expenses list
  static Future<List<Map<String, dynamic>>> getCachedRecentExpenses() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_keyRecentList);
      if (str != null && str.isNotEmpty) {
        final decoded = jsonDecode(str) as List<dynamic>;
        return decoded.map((item) => Map<String, dynamic>.from(item as Map)).toList();
      }
    } catch (e) {
      debugPrint('[OfflineStorage] Error reading recent expenses: $e');
    }
    return [];
  }

  /// Save and retrieve Theme Mode (Light / Dark)
  static Future<void> saveThemeMode(bool isDark) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyThemeMode, isDark);
    } catch (e) {
      debugPrint('[OfflineStorage] Error saving theme mode: $e');
    }
  }

  static Future<bool> getThemeMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_keyThemeMode) ?? false;
    } catch (e) {
      return false;
    }
  }

  /// Queue an expense created offline to be synced when network restores
  static Future<void> queueOfflineExpense(Map<String, dynamic> expense) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final queueStr = prefs.getString(_keyOfflineQueue);
      List<dynamic> queue = [];
      if (queueStr != null && queueStr.isNotEmpty) {
        queue = jsonDecode(queueStr) as List<dynamic>;
      }
      queue.add(expense);
      await prefs.setString(_keyOfflineQueue, jsonEncode(queue));
    } catch (e) {
      debugPrint('[OfflineStorage] Error queueing offline expense: $e');
    }
  }

  /// Get all queued offline expenses
  static Future<List<Map<String, dynamic>>> getOfflineQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final queueStr = prefs.getString(_keyOfflineQueue);
      if (queueStr != null && queueStr.isNotEmpty) {
        final list = jsonDecode(queueStr) as List<dynamic>;
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Clear the offline queue after syncing
  static Future<void> clearOfflineQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyOfflineQueue);
    } catch (_) {}
  }
}
