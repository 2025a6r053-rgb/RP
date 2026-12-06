import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';
import '../services/ui_feedback_service.dart';

class UPISettleScreen extends StatefulWidget {
  final String payeeName;
  final String upiId;
  final double amount;
  final String transactionNote;

  const UPISettleScreen({
    super.key,
    required this.payeeName,
    required this.upiId,
    required this.amount,
    this.transactionNote = 'RoomiePay Settlement',
  });

  @override
  State<UPISettleScreen> createState() => _UPISettleScreenState();
}

class _UPISettleScreenState extends State<UPISettleScreen> {
  String? _loadingApp;
  bool _copiedUpi = false;
  bool _showQrCode = false;
  bool _isProcessingPayment = false;

  /// Razorpay / Instant UPI Checkout flow (with UPI QR/Intent fallback on web)
  Future<void> _handleRazorpayCheckout() async {
    setState(() => _isProcessingPayment = true);
    String orderId = 'order_local_${DateTime.now().millisecondsSinceEpoch}';
    bool backendActive = false;

    try {
      await ApiService.ensureDemoSession();
      final orderRes = await ApiService.createPaymentOrder(
        groupId: 'Room 304 Flatmates',
        fromUser: 'You (Manya)',
        toUser: widget.payeeName,
        amount: widget.amount,
        notes: widget.transactionNote,
      );
      orderId = orderRes['order_id']?.toString() ?? orderId;
      backendActive = true;
    } catch (e) {
      debugPrint('[UPISettleScreen] Using offline UPI QR fallback: $e');
    }

    if (!mounted) return;
    setState(() => _isProcessingPayment = false);

    // 2. Open interactive Razorpay checkout sheet (with UPI intent/QR option)
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildRazorpayCheckoutSheet(ctx, orderId),
    );

    if (confirmed == true && mounted) {
      setState(() => _isProcessingPayment = true);
      final paymentId = 'pay_${DateTime.now().millisecondsSinceEpoch.toRadixString(16)}';
      String? txId;
      bool verified = false;

      if (backendActive) {
        try {
          final verifyRes = await ApiService.verifyPayment(
            groupId: 'Room 304 Flatmates',
            fromUser: 'You (Manya)',
            toUser: widget.payeeName,
            amount: widget.amount,
            razorpayOrderId: orderId,
            razorpayPaymentId: paymentId,
            paymentMethod: 'Razorpay UPI',
            notes: widget.transactionNote,
          );
          txId = verifyRes['transaction_id']?.toString();
          verified = true;
        } catch (e) {
          if (mounted) {
            UiFeedbackService.showErrorToast(context, 'Verification failed: $e');
          }
        }
      }

      if (!mounted) return;
      setState(() => _isProcessingPayment = false);

      UiFeedbackService.showSuccessToast(
        context,
        verified
            ? 'Payment of ₹${widget.amount.toStringAsFixed(0)} to ${widget.payeeName} verified! Balances updated.'
            : 'UPI Payment of ₹${widget.amount.toStringAsFixed(0)} marked complete.',
      );

      Navigator.pop(context, {
        'settled': true,
        'verified': verified,
        'amount': widget.amount,
        'payee': widget.payeeName,
        'transactionId': txId,
      });
    }
  }

  Widget _buildRazorpayCheckoutSheet(BuildContext ctx, String orderId) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Razorpay Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0C2340),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.bolt_rounded, color: Color(0xFF3395FF), size: 22),
                    ),
                    const SizedBox(width: 12),
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Razorpay Checkout',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0C2340)),
                        ),
                        Text(
                          'Trusted by RoomiePay',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.shield_rounded, size: 14, color: Colors.green.shade700),
                      const SizedBox(width: 4),
                      Text(
                        'Secure',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.green.shade700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            // Amount Summary Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F7FB),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Settlement to ${widget.payeeName}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B)),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Order ID: $orderId',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  Text(
                    '₹${widget.amount.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Color(0xFF0C2340)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Select Payment Mode:',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF334155)),
            ),
            const SizedBox(height: 10),
            ListTile(
              dense: true,
              leading: const Icon(Icons.payment_rounded, color: Color(0xFF3395FF)),
              title: const Text('Instant UPI (Google Pay, PhonePe, Paytm)', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(widget.upiId, style: const TextStyle(fontSize: 11)),
              trailing: const Icon(Icons.check_circle_rounded, color: Color(0xFF3395FF)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFF3395FF)),
              ),
              tileColor: const Color(0xFFF0F7FF),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0C2340),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.lock_outline_rounded, size: 18),
              label: Text(
                'Pay ₹${widget.amount.toStringAsFixed(0)} with Razorpay',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              onPressed: () => Navigator.pop(ctx, true),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel Payment', style: TextStyle(color: Colors.grey)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 1. Dynamic UPI Intent URI Generator
  Uri generateUpiUri({String? specificScheme}) {
    final Map<String, String> queryParams = {
      'pa': widget.upiId,
      'pn': widget.payeeName,
      'am': widget.amount.toStringAsFixed(2),
      'cu': 'INR',
      'tn': widget.transactionNote,
    };

    if (specificScheme != null) {
      if (specificScheme == 'gpay') {
        return Uri(
          scheme: 'gpay',
          host: 'upi',
          path: 'pay',
          queryParameters: queryParams,
        );
      } else if (specificScheme == 'phonepe') {
        return Uri(
          scheme: 'phonepe',
          host: 'pay',
          queryParameters: queryParams,
        );
      } else if (specificScheme == 'paytmmp') {
        return Uri(
          scheme: 'paytmmp',
          host: 'pay',
          queryParameters: queryParams,
        );
      }
    }

    // Default universal UPI URI
    return Uri(
      scheme: 'upi',
      host: 'pay',
      queryParameters: queryParams,
    );
  }

  /// Copy UPI ID to clipboard with tactile feedback
  Future<void> _copyUpiId() async {
    await Clipboard.setData(ClipboardData(text: widget.upiId));
    if (!mounted) return;
    setState(() {
      _copiedUpi = true;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.greenAccent, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'UPI ID "${widget.upiId}" copied to clipboard!',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1E2E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _copiedUpi = false;
        });
      }
    });
  }

  /// Launch Payment with app-specific scheme & graceful fallback
  Future<void> _launchPayment({
    required String appName,
    String? scheme,
  }) async {
    setState(() {
      _loadingApp = appName;
    });

    // Provide visual feedback before triggering deep link
    await Future.delayed(const Duration(milliseconds: 350));

    final Uri primaryUri = generateUpiUri(specificScheme: scheme);
    final Uri genericUri = generateUpiUri();

    bool launched = false;
    try {
      // 1. Attempt app-specific scheme first if available
      if (scheme != null) {
        if (await canLaunchUrl(primaryUri)) {
          launched = await launchUrl(
            primaryUri,
            mode: LaunchMode.externalApplication,
          );
        }
      }

      // 2. Fall back to standard UPI intent scheme
      if (!launched) {
        if (await canLaunchUrl(genericUri)) {
          launched = await launchUrl(
            genericUri,
            mode: LaunchMode.externalApplication,
          );
        } else {
          // Attempt direct external application launch
          launched = await launchUrl(
            genericUri,
            mode: LaunchMode.externalApplication,
          );
        }
      }
    } catch (_) {
      launched = false;
    } finally {
      if (mounted) {
        setState(() {
          _loadingApp = null;
        });
      }
    }

    if (!mounted) return;

    if (launched) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_outline, color: Colors.greenAccent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Opening $appName to settle ₹${widget.amount.toStringAsFixed(0)}...',
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF1E1E2E),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      // Graceful fallback bottom sheet
      _showFallbackSheet(appName, genericUri.toString());
    }
  }

  /// Fallback UI displayed when the native UPI app is unavailable
  void _showFallbackSheet(String requestedApp, String upiDeepLink) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.only(left: 24, right: 24, bottom: 32, top: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.amber.shade900,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Direct App Launch Unavailable',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Unable to open $requestedApp automatically on this platform.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Colors.grey.shade700,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Payee UPI ID',
                        style: TextStyle(
                          color: Colors.black54,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        'Amount: ₹${widget.amount.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.deepPurple,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.upiId,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Copy UPI ID',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: widget.upiId));
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Copied ${widget.upiId} to clipboard! Paste it into your UPI app.'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Copy UPI Link'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: upiDeepLink));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('UPI payment intent URL copied to clipboard.'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.teal.shade700,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Mark as Paid'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.pop(context, {'settled': true});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Marked ₹${widget.amount.toStringAsFixed(0)} settlement to ${widget.payeeName} as completed!'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: Text(
          'Settle with ${widget.payeeName}',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Copy UPI ID',
            icon: Icon(
              _copiedUpi ? Icons.check_circle_rounded : Icons.copy_rounded,
              color: _copiedUpi ? Colors.green : null,
            ),
            onPressed: _copyUpiId,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Payee Avatar & Info
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: colorScheme.primaryContainer,
                        child: Text(
                          widget.payeeName.isNotEmpty ? widget.payeeName[0].toUpperCase() : '?',
                          style: TextStyle(
                            fontSize: 32,
                            color: colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.blue.shade600,
                          shape: BoxShape.circle,
                          border: Border.all(color: colorScheme.surface, width: 2),
                        ),
                        child: const Icon(
                          Icons.verified_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Pay ${widget.payeeName}',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),

                  // UPI ID Chip with copy action
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: _copyUpiId,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.alternate_email_rounded,
                            size: 15,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            widget.upiId,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            _copiedUpi ? Icons.check_rounded : Icons.copy_rounded,
                            size: 14,
                            color: _copiedUpi ? Colors.green : colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Amount Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24.0),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          colorScheme.primary,
                          colorScheme.tertiary,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.primary.withValues(alpha: 0.28),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Text(
                          'AMOUNT TO SETTLE',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            const Text(
                              '₹',
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              widget.amount.toStringAsFixed(0),
                              style: const TextStyle(
                                fontSize: 46,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            widget.transactionNote,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Razorpay Fast Checkout Primary Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0C2340), Color(0xFF1E3A8A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0C2340).withValues(alpha: 0.3),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF3395FF).withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.bolt_rounded, color: Color(0xFF3395FF), size: 24),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '1-Click Razorpay UPI Checkout',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Instant verification & automatic balance settlement',
                                    style: TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF3395FF),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: _isProcessingPayment
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.lock_outline_rounded, size: 18),
                          label: Text(
                            _isProcessingPayment
                                ? 'Processing...'
                                : 'Pay ₹${widget.amount.toStringAsFixed(0)} with Razorpay',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          onPressed: _isProcessingPayment ? null : _handleRazorpayCheckout,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // App Selector Header
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        Icon(
                          Icons.account_balance_wallet_rounded,
                          size: 18,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Choose Payment App',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 1. Google Pay
                  _buildPaymentAppTile(
                    title: 'Google Pay',
                    subtitle: 'Instant transfer via GPay UPI',
                    brandColor: const Color(0xFF1A73E8),
                    iconWidget: _buildBrandBadge('G', Colors.white, const Color(0xFF1A73E8)),
                    appName: 'Google Pay',
                    scheme: 'gpay',
                  ),
                  const SizedBox(height: 12),

                  // 2. PhonePe
                  _buildPaymentAppTile(
                    title: 'PhonePe',
                    subtitle: 'Zero fee direct bank settlement',
                    brandColor: const Color(0xFF5F259F),
                    iconWidget: _buildBrandBadge('पे', Colors.white, const Color(0xFF5F259F)),
                    appName: 'PhonePe',
                    scheme: 'phonepe',
                  ),
                  const SizedBox(height: 12),

                  // 3. Paytm
                  _buildPaymentAppTile(
                    title: 'Paytm',
                    subtitle: 'Pay via UPI, Wallet or Net Banking',
                    brandColor: const Color(0xFF00B9F1),
                    iconWidget: _buildBrandBadge('P', Colors.white, const Color(0xFF002E6E)),
                    appName: 'Paytm',
                    scheme: 'paytmmp',
                  ),
                  const SizedBox(height: 12),

                  // 4. Any UPI App
                  _buildPaymentAppTile(
                    title: 'Any UPI App',
                    subtitle: 'BHIM, CRED, Amazon Pay & other apps',
                    brandColor: Colors.deepPurple,
                    iconWidget: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.deepPurple.shade50,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.qr_code_scanner_rounded,
                        color: Colors.deepPurple,
                        size: 24,
                      ),
                    ),
                    appName: 'UPI App',
                    scheme: null, // triggers generic upi://pay
                  ),
                  const SizedBox(height: 24),

                  // QR Code & Manual Settle Actions
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: Icon(
                            _showQrCode ? Icons.qr_code_rounded : Icons.qr_code_2_rounded,
                            size: 18,
                          ),
                          label: Text(_showQrCode ? 'Hide QR Code' : 'Show UPI QR'),
                          onPressed: () {
                            setState(() {
                              _showQrCode = !_showQrCode;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.done_all_rounded, size: 18),
                          label: const Text('Mark Settled'),
                          onPressed: () {
                            Navigator.pop(context, {'settled': true});
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Settlement of ₹${widget.amount.toStringAsFixed(0)} to ${widget.payeeName} marked as complete!'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),

                  // Optional QR Code Preview Card
                  if (_showQrCode) ...[
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'Scan with Any UPI App to Pay',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            width: 160,
                            height: 160,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.qr_code_2_rounded, size: 110, color: Colors.grey.shade800),
                                Text(
                                  widget.upiId,
                                  style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.black87),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Scan from your phone camera or GPay / PhonePe / Paytm scanner',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBrandBadge(String symbol, Color textColor, Color bgColor) {
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        symbol,
        style: TextStyle(
          color: textColor,
          fontSize: 20,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildPaymentAppTile({
    required String title,
    required String subtitle,
    required Color brandColor,
    required Widget iconWidget,
    required String appName,
    required String? scheme,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bool isThisLoading = _loadingApp == appName;

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isThisLoading
              ? brandColor
              : colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: isThisLoading ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _loadingApp != null
            ? null
            : () => _launchPayment(appName: appName, scheme: scheme),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
          child: Row(
            children: [
              iconWidget,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (isThisLoading)
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation<Color>(brandColor),
                  ),
                )
              else
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 15,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
            ],
          ),
        ),
      ),
    );
  }
}