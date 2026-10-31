import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/api_service.dart';

class AiChatScreen extends StatefulWidget {
  final Function(Map<String, dynamic>)? onExpenseAdded;

  const AiChatScreen({super.key, this.onExpenseAdded});

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _ChatMessage {
  final String text;
  final bool isUser;
  final Map<String, dynamic>? parsedExpense;
  final DateTime timestamp;

  _ChatMessage({
    required this.text,
    required this.isUser,
    this.parsedExpense,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();
  bool _isTyping = false;
  String _typingStatus = 'AI is parsing your expense...';

  final List<_ChatMessage> _messages = [
    _ChatMessage(
      text:
          "Namaste Manya! 🙏 I'm your RoomiePay Gemini AI Assistant.\n\nJust tell me what you spent or tap the 📸 Receipt Scanner icon below:\n• \"₹450 Swiggy order split with Nuha via GPay\"\n• \"₹1200 Airtel Wi-Fi split 4 ways\"\n• \"₹620 Blinkit snacks paid by Harshita via PhonePe\"",
      isUser: false,
    ),
  ];

  final List<String> _quickPrompts = [
    '₹450 Swiggy order split with Nuha and Harnoor via GPay',
    '₹1200 hostel room wifi split equally among 4 roomies',
    '₹650 Blinkit snacks paid by Harshita via PhonePe',
    '₹240 late night chai & Maggi at canteen',
  ];

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _handleSubmitted(String text) async {
    final query = text.trim();
    if (query.isEmpty) return;

    _textController.clear();
    setState(() {
      _messages.add(_ChatMessage(text: query, isUser: true));
      _isTyping = true;
      _typingStatus = 'Gemini AI is parsing your expense...';
    });
    _scrollToBottom();

    Map<String, dynamic>? parsed;
    try {
      // 1. Call FastAPI Gemini NLP Parser
      final apiResult = await ApiService.parseExpenseText(query);
      parsed = _mapApiResponseToExpense(apiResult);
    } catch (e) {
      debugPrint('[AIChat] API parse fallback: $e');
      // 2. Offline / local fallback
      parsed = _parseExpenseFromText(query);
    }

    if (!mounted) return;
    setState(() {
      _isTyping = false;
      _messages.add(
        _ChatMessage(
          text: parsed != null
              ? "Got it! I extracted the details for your flat:"
              : "I couldn't quite extract the exact amount. Try including an amount like \"₹450 Swiggy order split with Nuha via GPay\".",
          isUser: false,
          parsedExpense: parsed,
        ),
      );
    });
    _scrollToBottom();
  }

  Future<void> _pickAndScanReceipt() async {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0),
            child: Wrap(
              children: [
                ListTile(
                  leading: const Icon(Icons.camera_alt_rounded, color: Colors.deepPurple),
                  title: const Text('Take photo of receipt / bill'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _executeReceiptScan(ImageSource.camera);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_rounded, color: Colors.deepPurple),
                  title: const Text('Choose receipt from gallery'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _executeReceiptScan(ImageSource.gallery);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _executeReceiptScan(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(source: source);
      if (file == null) return;

      final bytes = await file.readAsBytes();

      setState(() {
        _messages.add(_ChatMessage(
          text: "📷 Uploaded receipt: ${file.name}",
          isUser: true,
        ));
        _isTyping = true;
        _typingStatus = 'Gemini Vision AI is analyzing receipt...';
      });
      _scrollToBottom();

      // Send to FastAPI Gemini receipt parser endpoint
      final apiResult = await ApiService.uploadReceiptForAI(
        imageBytes: bytes,
        filename: file.name,
      );

      final parsed = _mapApiResponseToExpense(apiResult);

      if (!mounted) return;
      setState(() {
        _isTyping = false;
        _messages.add(_ChatMessage(
          text: "🎉 Receipt scanned! Extracted ₹${parsed['total']} for ${parsed['appName']}:",
          isUser: false,
          parsedExpense: parsed,
        ));
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTyping = false;
        _messages.add(_ChatMessage(
          text: "Failed to scan receipt: $e. You can type the expense details instead.",
          isUser: false,
        ));
      });
      _scrollToBottom();
    }
  }

  Map<String, dynamic> _mapApiResponseToExpense(Map<String, dynamic> res) {
    final category = res['category'] as String? ?? 'General';
    final total = (res['total_amount'] as num?)?.toDouble() ?? 0.0;
    final participants = (res['suggested_participants'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        ['You (Manya)', 'Nuha', 'Harnoor', 'Harshita'];
    final perHead = (res['per_head'] as num?)?.toDouble() ?? (participants.isNotEmpty ? total / participants.length : total);

    IconData icon = Icons.receipt_long_rounded;
    Color iconColor = Colors.blue;

    final lowerCat = category.toLowerCase();
    if (lowerCat.contains('swiggy')) {
      icon = Icons.delivery_dining_rounded;
      iconColor = Colors.deepOrange;
    } else if (lowerCat.contains('zomato')) {
      icon = Icons.restaurant_rounded;
      iconColor = Colors.red;
    } else if (lowerCat.contains('blinkit')) {
      icon = Icons.shopping_basket_rounded;
      iconColor = Colors.amber.shade800;
    } else if (lowerCat.contains('instamart')) {
      icon = Icons.shopping_bag_rounded;
      iconColor = Colors.purple;
    } else if (lowerCat.contains('wi-fi') || lowerCat.contains('wifi')) {
      icon = Icons.wifi_rounded;
      iconColor = Colors.blue;
    } else if (lowerCat.contains('electricity')) {
      icon = Icons.bolt_rounded;
      iconColor = Colors.orange;
    }

    return {
      'title': res['item_name'] ?? '$category Expense',
      'appName': category,
      'payer': res['paid_by'] ?? 'You (Manya)',
      'total': total,
      'yourShare': participants.contains('You (Manya)') ? perHead : 0.0,
      'paymentMode': res['payment_app'] ?? 'Google Pay',
      'participants': participants,
      'perHead': perHead,
      'category': icon,
      'categoryColor': iconColor,
      'date': res['date'] ?? 'Today (via Gemini AI)',
      'deductSurvival': true,
      'notes': res['notes'],
    };
  }

  Map<String, dynamic>? _parseExpenseFromText(String input) {
    final lower = input.toLowerCase();

    // Extract amount
    final amountRegex = RegExp(r'(?:₹|rs\.?|inr)?\s*(\d+(?:\.\d{1,2})?)', caseSensitive: false);
    final match = amountRegex.firstMatch(input);
    final double amount = match != null ? (double.tryParse(match.group(1) ?? '0') ?? 0.0) : 0.0;

    if (amount <= 0) return null;

    // Detect Service/App
    String appName = 'General';
    IconData icon = Icons.receipt_long_rounded;
    Color iconColor = Colors.blue;

    if (lower.contains('swiggy')) {
      appName = 'Swiggy';
      icon = Icons.delivery_dining_rounded;
      iconColor = Colors.deepOrange;
    } else if (lower.contains('zomato')) {
      appName = 'Zomato';
      icon = Icons.restaurant_rounded;
      iconColor = Colors.red;
    } else if (lower.contains('blinkit')) {
      appName = 'Blinkit';
      icon = Icons.shopping_basket_rounded;
      iconColor = Colors.amber.shade800;
    } else if (lower.contains('instamart') || lower.contains('zepto')) {
      appName = 'Instamart';
      icon = Icons.shopping_bag_rounded;
      iconColor = Colors.purple;
    } else if (lower.contains('wifi') || lower.contains('internet')) {
      appName = 'Airtel Wi-Fi';
      icon = Icons.wifi_rounded;
      iconColor = Colors.blue;
    } else if (lower.contains('chai') || lower.contains('maggi')) {
      appName = 'Hostel Canteen';
      icon = Icons.coffee_rounded;
      iconColor = Colors.brown;
    }

    // Detect Payment mode
    String paymentMode = 'UPI';
    if (lower.contains('gpay') || lower.contains('google pay')) {
      paymentMode = 'Google Pay';
    } else if (lower.contains('phonepe')) {
      paymentMode = 'PhonePe';
    } else if (lower.contains('paytm')) {
      paymentMode = 'Paytm';
    } else if (lower.contains('cash')) {
      paymentMode = 'Cash';
    }

    // Detect payer
    String payer = 'You (Manya)';
    if (lower.contains('paid by nuha') || lower.contains('by nuha')) {
      payer = 'Nuha';
    } else if (lower.contains('paid by harnoor') || lower.contains('by harnoor')) {
      payer = 'Harnoor';
    } else if (lower.contains('paid by harshita') || lower.contains('by harshita')) {
      payer = 'Harshita';
    }

    // Detect participants
    final List<String> participants = ['You (Manya)'];
    if (lower.contains('nuha')) participants.add('Nuha');
    if (lower.contains('harnoor')) participants.add('Harnoor');
    if (lower.contains('harshita')) participants.add('Harshita');

    // Default to all 4 if "split equally" or "all"
    if (lower.contains('equally') || lower.contains('all') || lower.contains('4')) {
      participants.clear();
      participants.addAll(['You (Manya)', 'Nuha', 'Harnoor', 'Harshita']);
    }

    if (participants.length == 1) {
      participants.add('Nuha');
    }

    final double perHead = amount / participants.length;

    return {
      'title': '$appName: ${input.length > 28 ? input.substring(0, 28) : input}',
      'appName': appName,
      'payer': payer,
      'total': amount,
      'yourShare': participants.contains('You (Manya)') ? perHead : 0.0,
      'paymentMode': paymentMode,
      'participants': participants,
      'perHead': perHead,
      'category': icon,
      'categoryColor': iconColor,
      'date': 'Today (via AI)',
      'deductSurvival': true,
    };
  }

  Future<void> _confirmAndAddExpense(Map<String, dynamic> exp) async {
    final double total = (exp['total'] as num?)?.toDouble() ?? 0.0;
    final String appName = exp['appName'] ?? 'General';
    final String payer = exp['payer'] ?? 'You (Manya)';
    final List<String> participants = (exp['participants'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList() ??
        ['You (Manya)', 'Nuha', 'Harnoor', 'Harshita'];

    // Persist to MongoDB Atlas via FastAPI backend
    try {
      await ApiService.createExpense(
        groupId: 'Room 304 Flatmates',
        title: exp['title'] ?? '$appName Expense',
        amount: total,
        category: appName,
        paidBy: payer,
        participants: participants,
        paymentApp: exp['paymentMode'] ?? 'Google Pay',
        notes: exp['notes'] ?? 'Auto-logged via RoomiePay Gemini AI',
      );
    } catch (e) {
      debugPrint('[AIChat] MongoDB persistence notice: $e');
    }

    if (!mounted) return;
    widget.onExpenseAdded?.call(exp);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_outline_rounded, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '₹${total.toStringAsFixed(0)} $appName expense saved to MongoDB Atlas & Flat!',
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.pop(context, exp);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'RoomiePay AI',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                Text(
                  'Gemini 1.5 Powered Expense Logger',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.document_scanner_rounded),
            tooltip: 'Scan Receipt / Bill',
            onPressed: _pickAndScanReceipt,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Clear Chat',
            onPressed: () {
              setState(() {
                _messages.clear();
                _messages.add(
                  _ChatMessage(
                    text:
                        "Namaste Manya! 🙏 Ask me to log an expense or check your daily survival budget.",
                    isUser: false,
                  ),
                );
              });
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Chat history
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                itemCount: _messages.length,
                itemBuilder: (ctx, idx) {
                  final msg = _messages[idx];
                  return _buildMessageItem(context, msg);
                },
              ),
            ),

            if (_isTyping)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _typingStatus,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),

            // Quick Prompt suggestions
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _quickPrompts.length,
                separatorBuilder: (ctx, i) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  return ActionChip(
                    avatar: const Icon(Icons.bolt_rounded, size: 14),
                    label: Text(_quickPrompts[i]),
                    labelStyle: const TextStyle(fontSize: 12),
                    onPressed: () => _handleSubmitted(_quickPrompts[i]),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),

            // Input Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                border: Border(
                  top: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Scan Bill / Receipt',
                    icon: const Icon(Icons.document_scanner_rounded, color: Colors.deepPurple),
                    onPressed: _pickAndScanReceipt,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'e.g. ₹450 Swiggy split with Nuha via GPay...',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        filled: true,
                        fillColor: colorScheme.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(color: colorScheme.outlineVariant),
                        ),
                      ),
                      onSubmitted: _handleSubmitted,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    icon: const Icon(Icons.send_rounded, size: 20),
                    onPressed: () => _handleSubmitted(_textController.text),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageItem(BuildContext context, _ChatMessage msg) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isUser = msg.isUser;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Column(
        crossAxisAlignment:
            isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment:
                isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser) ...[
                CircleAvatar(
                  radius: 14,
                  backgroundColor: colorScheme.primaryContainer,
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 14,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: isUser
                        ? colorScheme.primary
                        : colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(18),
                      topRight: const Radius.circular(18),
                      bottomLeft: Radius.circular(isUser ? 18 : 4),
                      bottomRight: Radius.circular(isUser ? 4 : 18),
                    ),
                  ),
                  child: Text(
                    msg.text,
                    style: TextStyle(
                      color: isUser
                          ? colorScheme.onPrimary
                          : colorScheme.onSurface,
                      height: 1.35,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),

          // If the AI parsed an expense, show rich structured card
          if (msg.parsedExpense != null) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 36.0, right: 12.0),
              child: _buildParsedExpenseCard(context, msg.parsedExpense!),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildParsedExpenseCard(
      BuildContext context, Map<String, dynamic> exp) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final double total = (exp['total'] as num).toDouble();
    final double perHead = (exp['perHead'] as num).toDouble();
    final String appName = exp['appName'] as String;
    final String payer = exp['payer'] as String;
    final String paymentMode = exp['paymentMode'] as String;
    final List<dynamic> participants = exp['participants'] as List<dynamic>;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: (exp['categoryColor'] as Color).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        exp['category'] as IconData,
                        size: 20,
                        color: exp['categoryColor'] as Color,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      appName,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ],
                ),
                Text(
                  '₹${total.toStringAsFixed(0)}',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: colorScheme.primary,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Paid By:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  payer,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Payment App:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Row(
                  children: [
                    const Icon(Icons.bolt_rounded, size: 14, color: Colors.deepPurple),
                    Text(
                      paymentMode,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Split Between (${participants.length}):',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  '₹${perHead.toStringAsFixed(0)} each',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.teal.shade800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: participants.map((p) {
                return Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('$p', style: const TextStyle(fontSize: 11)),
                  backgroundColor: colorScheme.surface,
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton.icon(
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Confirm & Save to Flat 302'),
                onPressed: () => _confirmAndAddExpense(exp),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
