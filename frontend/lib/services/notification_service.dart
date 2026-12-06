import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class NotificationService {
  /// Generates a structured bill split message for WhatsApp
  static String generateDuesShareText({
    required String groupName,
    required double totalExpense,
    required List<Map<String, dynamic>> dues,
    String? upiId = 'manya.sharma@oksbi',
  }) {
    final buffer = StringBuffer();
    buffer.writeln('🏡 *RoomiePay Flat Expense & Dues Summary*');
    buffer.writeln('📍 *Group:* $groupName');
    buffer.writeln('💰 *Total Flat Expenses:* ₹${totalExpense.toStringAsFixed(0)}');
    buffer.writeln('-----------------------------------');

    if (dues.isEmpty) {
      buffer.writeln('🎉 All settled up! No pending roomie dues.');
    } else {
      buffer.writeln('📊 *Pending Debts to Settle:*');
      for (final item in dues) {
        final from = item['from'] ?? item['from_user'] ?? 'Roomie';
        final to = item['to'] ?? item['to_user'] ?? 'Roomie';
        final amount = (item['amount'] as num?)?.toDouble() ?? 0.0;
        buffer.writeln('• *$from* owes *$to*: ₹${amount.toStringAsFixed(0)}');
      }
    }

    buffer.writeln('-----------------------------------');
    if (upiId != null && upiId.isNotEmpty) {
      buffer.writeln('📲 *Pay via UPI ID:* `$upiId`');
    }
    buffer.writeln('🌐 *Open RoomiePay Web App:* https://roomiepay.vercel.app');

    return buffer.toString();
  }

  /// Sends bill split alert directly to WhatsApp or copies safely to clipboard (Web & Mobile safe)
  static Future<void> shareDuesToWhatsApp({
    required BuildContext context,
    required String groupName,
    required double totalExpense,
    required List<Map<String, dynamic>> dues,
    String? upiId = 'manya.sharma@oksbi',
  }) async {
    final text = generateDuesShareText(
      groupName: groupName,
      totalExpense: totalExpense,
      dues: dues,
      upiId: upiId,
    );

    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (e) {
      debugPrint('[NotificationService] Clipboard warning: $e');
    }

    final encoded = Uri.encodeComponent(text);
    final whatsappUrl = Uri.parse('https://wa.me/?text=$encoded');

    bool launched = false;
    try {
      if (await canLaunchUrl(whatsappUrl)) {
        launched = await launchUrl(
          whatsappUrl,
          mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
        );
      }
    } catch (e) {
      debugPrint('[NotificationService] Error launching WhatsApp: $e');
    }

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                launched
                    ? 'Opening WhatsApp & copied summary to clipboard!'
                    : 'Copied dues summary card to clipboard for WhatsApp!',
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF25D366),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// Send individual payment reminder to a specific roommate
  static Future<void> remindSpecificRoomie({
    required BuildContext context,
    required String roomieName,
    required double amount,
    required String forItem,
    String upiId = 'manya.sharma@oksbi',
    String? phone,
  }) async {
    final message =
        'Hey $roomieName! 👋 Quick RoomiePay reminder for ₹${amount.toStringAsFixed(0)} '
        '($forItem).\n\nYou can pay directly to my UPI ID: $upiId\n'
        'Thank you! 🙏✨';

    try {
      await Clipboard.setData(ClipboardData(text: message));
    } catch (e) {
      debugPrint('[NotificationService] Clipboard warning: $e');
    }

    final cleanPhone = phone?.replaceAll(RegExp(r'[^\d]'), '') ?? '';
    final url = cleanPhone.isNotEmpty
        ? Uri.parse('https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}')
        : Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');

    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(
          url,
          mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
        );
      }
    } catch (e) {
      debugPrint('[NotificationService] URL launch skipped on platform: $e');
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Payment reminder for $roomieName copied to clipboard!'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Triggers an in-app/PWA notification safely across Web and Mobile without dart:io crashes
  static Future<void> triggerExpenseNotification({
    BuildContext? context,
    required String title,
    required String body,
  }) async {
    debugPrint('[NotificationService] Notification: $title - $body');
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$title: $body'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }
}
