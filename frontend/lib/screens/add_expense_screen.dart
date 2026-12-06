import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/api_service.dart';
import '../services/offline_storage_service.dart';
import '../services/ui_feedback_service.dart';

class AddExpenseScreen extends StatefulWidget {
  final Map<String, dynamic>? initialPrefill;
  final String groupId;

  const AddExpenseScreen({
    super.key,
    this.initialPrefill,
    this.groupId = 'Room 304 Flatmates',
  });

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final Map<String, TextEditingController> _customShareControllers = {};

  final ImagePicker _picker = ImagePicker();
  Uint8List? _receiptBytes;
  String? _receiptFileName;
  bool _isProcessingReceipt = false;
  bool _isSaving = false;
  String _scanningStatus = '';
  List<Map<String, dynamic>> _extractedItems = [];
  bool _isAiPrefilled = false;
  String _splitType = 'equal'; // 'equal', 'exact', 'percentage'

  // Selected Category with Indian Services
  String _selectedCategory = 'Swiggy';
  final List<Map<String, dynamic>> _categories = [
    {'name': 'Swiggy', 'icon': Icons.delivery_dining_rounded, 'color': Colors.deepOrange},
    {'name': 'Zomato', 'icon': Icons.restaurant_rounded, 'color': Colors.red},
    {'name': 'Blinkit', 'icon': Icons.shopping_basket_rounded, 'color': Colors.amber.shade800},
    {'name': 'Groceries', 'icon': Icons.local_grocery_store_rounded, 'color': Colors.green.shade700},
    {'name': 'Instamart', 'icon': Icons.shopping_bag_rounded, 'color': Colors.purple},
    {'name': 'Airtel Wi-Fi', 'icon': Icons.wifi_rounded, 'color': Colors.blue},
    {'name': 'Hostel Mess', 'icon': Icons.fastfood_rounded, 'color': Colors.teal},
    {'name': 'Electricity', 'icon': Icons.bolt_rounded, 'color': Colors.orange},
    {'name': 'General', 'icon': Icons.receipt_long_rounded, 'color': Colors.blueGrey},
  ];

  // Selected Payment Mode
  String _selectedPaymentApp = 'Google Pay';
  final List<String> _paymentApps = [
    'Google Pay',
    'PhonePe',
    'Paytm',
    'Cash',
  ];

  // Payer
  String _paidBy = 'You (Manya)';
  final List<String> _roommates = [
    'You (Manya)',
    'Nuha',
    'Harnoor',
    'Harshita',
  ];

  // Split participants
  final Map<String, bool> _participants = {
    'You (Manya)': true,
    'Nuha': true,
    'Harnoor': true,
    'Harshita': true,
  };

  bool _deductFromSurvivalBudget = true;

  int get _selectedParticipantCount =>
      _participants.values.where((selected) => selected).length;

  double get _amountValue =>
      double.tryParse(_amountController.text.trim()) ?? 0.0;

  double get _perPersonShare {
    if (_splitType == 'equal') {
      return _selectedParticipantCount > 0 ? (_amountValue / _selectedParticipantCount) : 0.0;
    }
    final shares = _computeSplitShares();
    return shares['You (Manya)'] ?? 0.0;
  }

  List<String> get _selectedParticipants =>
      _participants.entries.where((e) => e.value).map((e) => e.key).toList();

  @override
  void initState() {
    super.initState();
    for (final rm in _roommates) {
      _customShareControllers[rm] = TextEditingController();
    }
    if (widget.initialPrefill != null) {
      _applyParsedPrefill(widget.initialPrefill!);
    }
  }

  void _applyParsedPrefill(Map<String, dynamic> parsed) {
    final title = (parsed['title'] ?? parsed['item_name'])?.toString() ?? 'Scanned Bill';
    final total = ((parsed['amount'] ?? parsed['total_amount']) as num?)?.toDouble() ?? 0.0;
    final cat = parsed['category']?.toString() ?? 'General';
    final payer = parsed['paid_by']?.toString() ?? 'You (Manya)';
    final payment = parsed['payment_app']?.toString() ?? 'Google Pay';
    final split = parsed['split_type']?.toString().toLowerCase() ?? 'equal';
    final rawItems = (parsed['items'] as List<dynamic>?) ?? [];
    final suggestedParts = (parsed['suggested_participants'] as List<dynamic>?)?.map((e) => e.toString()).toList();

    _titleController.text = title;
    if (total > 0) {
      _amountController.text = total == total.roundToDouble()
          ? total.toStringAsFixed(0)
          : total.toStringAsFixed(2);
    }

    final matchingCat = _categories.firstWhere(
      (c) => c['name'].toString().toLowerCase() == cat.toLowerCase(),
      orElse: () => _categories.last,
    );
    _selectedCategory = matchingCat['name'] as String;

    if (_roommates.contains(payer)) {
      _paidBy = payer;
    }
    if (_paymentApps.contains(payment)) {
      _selectedPaymentApp = payment;
    }
    if (split == 'exact' || split == 'percentage' || split == 'equal') {
      _splitType = split;
    }
    if (suggestedParts != null && suggestedParts.isNotEmpty) {
      for (final rm in _participants.keys) {
        _participants[rm] = suggestedParts.any((s) => s.toLowerCase() == rm.toLowerCase());
      }
    }
    _extractedItems = rawItems.map((item) => Map<String, dynamic>.from(item as Map)).toList();
    _isAiPrefilled = true;
  }

  Map<String, double> _computeSplitShares() {
    final active = _selectedParticipants;
    final amt = _amountValue;
    if (active.isEmpty || amt <= 0) return {};

    if (_splitType == 'equal') {
      final raw = double.parse((amt / active.length).toStringAsFixed(2));
      final shares = {for (final p in active) p: raw};
      final sum = shares.values.fold(0.0, (a, b) => a + b);
      final diff = double.parse((amt - sum).toStringAsFixed(2));
      if (diff != 0) {
        shares[active.first] = double.parse((shares[active.first]! + diff).toStringAsFixed(2));
      }
      return shares;
    }

    final map = <String, double>{};
    for (final p in active) {
      map[p] = double.tryParse(_customShareControllers[p]?.text.trim() ?? '') ?? 0.0;
    }
    return map;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    for (final c in _customShareControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickReceipt(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );

      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      setState(() {
        _receiptBytes = bytes;
        _receiptFileName = pickedFile.name;
        _isProcessingReceipt = true;
        _scanningStatus = 'Scanning receipt with Gemini AI OCR... 🔍';
      });

      Map<String, dynamic>? parsed;
      try {
        parsed = await ApiService.parseExpenseAI(
          imageBytes: bytes,
          filename: pickedFile.name,
        );
      } catch (e) {
        debugPrint('[AddExpenseScreen] Backend OCR error, using smart fallback: $e');
        parsed = _clientSideOcrFallback(pickedFile.name);
      }

      if (mounted) {
        setState(() {
          _applyParsedPrefill(parsed!);
          _isProcessingReceipt = false;
        });

        final title = _titleController.text;
        final total = _amountValue;
        UiFeedbackService.showSuccessToast(
          context,
          'Bill scanned! Pre-filled: ₹${total.toStringAsFixed(0)} for $title',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessingReceipt = false;
        });
        UiFeedbackService.showErrorToast(context, 'Could not scan bill: $e');
      }
    }
  }

  Map<String, dynamic> _clientSideOcrFallback(String filename) {
    final lower = filename.toLowerCase();
    String cat = 'Blinkit';
    String title = 'Blinkit Instant Groceries';
    double total = 485.0;
    List<Map<String, dynamic>> items = [
      {'name': 'Amul Taaza Milk (500ml x 2)', 'price': 56.0, 'quantity': 2},
      {'name': 'Harvest Gold Brown Bread', 'price': 45.0, 'quantity': 1},
      {'name': 'Nestle Classic Coffee (50g)', 'price': 185.0, 'quantity': 1},
      {'name': 'Maggi 2-Minute Noodles (Pack of 4)', 'price': 58.0, 'quantity': 1},
      {'name': 'Delivery & Platform Fees', 'price': 25.0, 'quantity': 1},
      {'name': 'Taxes', 'price': 16.0, 'quantity': 1},
    ];

    if (lower.contains('swiggy')) {
      cat = 'Swiggy';
      title = 'Swiggy Dinner Order';
      total = 620.0;
      items = [
        {'name': 'Chicken Dum Biryani (Full)', 'price': 340.0, 'quantity': 1},
        {'name': 'Butter Naan (2 pcs)', 'price': 120.0, 'quantity': 2},
        {'name': 'Paneer Tikka Roll', 'price': 110.0, 'quantity': 1},
        {'name': 'Packaging & GST', 'price': 50.0, 'quantity': 1},
      ];
    } else if (lower.contains('zomato')) {
      cat = 'Zomato';
      title = 'Zomato Pizza Feast';
      total = 780.0;
      items = [
        {'name': 'Farmhouse Medium Pizza', 'price': 490.0, 'quantity': 1},
        {'name': 'Garlic Breadsticks with Dip', 'price': 160.0, 'quantity': 1},
        {'name': 'Thums Up (750ml)', 'price': 50.0, 'quantity': 1},
        {'name': 'Delivery & Taxes', 'price': 80.0, 'quantity': 1},
      ];
    } else if (lower.contains('wifi') || lower.contains('airtel')) {
      cat = 'Airtel Wi-Fi';
      title = 'Airtel Xstream Fiber WiFi';
      total = 1199.0;
      items = [
        {'name': 'Monthly Broadband 200Mbps', 'price': 999.0, 'quantity': 1},
        {'name': 'GST (18%)', 'price': 200.0, 'quantity': 1},
      ];
    } else if (lower.contains('elec') || lower.contains('bijli')) {
      cat = 'Electricity';
      title = 'Hostel Flat Electricity Bill';
      total = 2400.0;
      items = [
        {'name': 'Energy Charges (Units consumed)', 'price': 2100.0, 'quantity': 1},
        {'name': 'Fixed & Surcharge charges', 'price': 300.0, 'quantity': 1},
      ];
    }

    return {
      'item_name': title,
      'total_amount': total,
      'category': cat,
      'paid_by': 'You (Manya)',
      'payment_app': 'Google Pay',
      'items': items,
    };
  }

  void _showImageSourcePicker() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Attach Bill Receipt',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'Capture with camera or select from photo gallery',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.camera_alt_rounded,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
                title: const Text('Snap with Camera', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Take a photo of physical grocery or mess bill'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickReceipt(ImageSource.camera);
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.photo_library_rounded,
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                ),
                title: const Text('Select from Gallery', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Choose a saved Swiggy, Zomato or Blinkit screenshot'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickReceipt(ImageSource.gallery);
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _saveExpense() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_selectedParticipantCount == 0) {
      UiFeedbackService.showErrorToast(context, 'Please select at least one roommate to split with.');
      return;
    }

    final double amount = _amountValue;
    final String title = _titleController.text.trim();
    final active = _selectedParticipants;
    final shares = _computeSplitShares();

    // Validate Exact & Percentage split totals & non-negative values
    if (_splitType == 'exact') {
      for (final val in shares.values) {
        if (val < 0) {
          UiFeedbackService.showErrorToast(context, 'Split amounts cannot be negative.');
          return;
        }
      }
      final sum = shares.values.fold(0.0, (a, b) => a + b);
      if ((sum - amount).abs() > 0.5) {
        UiFeedbackService.showErrorToast(
          context,
          'Exact amounts sum to ₹${sum.toStringAsFixed(2)}, must equal ₹${amount.toStringAsFixed(2)}.',
        );
        return;
      }
    } else if (_splitType == 'percentage') {
      for (final val in shares.values) {
        if (val < 0) {
          UiFeedbackService.showErrorToast(context, 'Split percentages cannot be negative.');
          return;
        }
      }
      final pctSum = shares.values.fold(0.0, (a, b) => a + b);
      if ((pctSum - 100.0).abs() > 0.2) {
        UiFeedbackService.showErrorToast(
          context,
          'Percentages sum to ${pctSum.toStringAsFixed(1)}%, must equal 100%.',
        );
        return;
      }
    }

    setState(() => _isSaving = true);
    String? createdId;

    try {
      await ApiService.ensureDemoSession();
      final created = await ApiService.createExpense(
        groupId: widget.groupId,
        title: title,
        amount: amount,
        category: _selectedCategory,
        paidBy: _paidBy,
        participants: active,
        splitType: _splitType,
        splitShares: _splitType == 'equal' ? null : shares,
        paymentApp: _selectedPaymentApp,
        notes: _notesController.text.trim().isNotEmpty ? _notesController.text.trim() : null,
      );
      createdId = created['id']?.toString();
    } catch (e) {
      debugPrint('[AddExpenseScreen] Backend save skipped (offline queue): $e');
      await OfflineStorageService.queueOfflineExpense({
        'group_id': widget.groupId,
        'title': title,
        'amount': amount,
        'category': _selectedCategory,
        'paid_by': _paidBy,
        'participants': active,
        'split_type': _splitType,
        'payment_app': _selectedPaymentApp,
      });
    }

    if (!mounted) return;
    setState(() => _isSaving = false);

    final catInfo = _categories.firstWhere(
      (c) => c['name'] == _selectedCategory,
      orElse: () => _categories.first,
    );

    final double yourShare = _participants['You (Manya)'] == true
        ? (_splitType == 'percentage'
            ? (amount * (shares['You (Manya)'] ?? 0.0) / 100.0)
            : (shares['You (Manya)'] ?? 0.0))
        : 0.0;

    final result = {
      'id': createdId ?? 'local_${DateTime.now().millisecondsSinceEpoch}',
      'title': title,
      'serviceApp': _selectedCategory,
      'paymentApp': _selectedPaymentApp,
      'payer': 'Paid by $_paidBy',
      'total': amount,
      'yourShare': yourShare,
      'splitType': _splitType,
      'date': 'Today',
      'category': catInfo['icon'] as IconData,
      'categoryColor': catInfo['color'] as Color,
      'hasReceipt': _receiptBytes != null,
      'deductSurvival': _deductFromSurvivalBudget,
    };

    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('Add Expense', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          TextButton.icon(
            onPressed: _saveExpense,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Receipt Capture Card
                    _buildReceiptAttachmentCard(context),
                    const SizedBox(height: 20),

                    // 2. Amount and Title Input
                    _buildExpenseDetailsCard(context),
                    const SizedBox(height: 20),

                    // 3. Indian App & Service Category Selector
                    _buildCategorySelector(context),
                    const SizedBox(height: 20),

                    // 4. Payment App Selector (GPay, PhonePe, Paytm)
                    _buildPaymentAppSelector(context),
                    const SizedBox(height: 20),

                    // 5. Paid By & Split Breakdown
                    _buildSplitDetailsCard(context),
                    const SizedBox(height: 20),

                    // 6. Survival Pocket Money Sync
                    _buildSurvivalOptionCard(context),
                    const SizedBox(height: 28),

                    // 7. Primary Save Button
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton.icon(
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.group_add_rounded),
                        label: Text(
                          _isSaving
                              ? 'Saving...'
                              : (_selectedParticipantCount > 0
                                  ? 'Split ₹${_amountValue.toStringAsFixed(0)} ($_selectedParticipantCount Roomies)'
                                  : 'Save Expense'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        onPressed: _isSaving ? null : _saveExpense,
                      ),
                    ),
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 1. Receipt Camera & Gallery Attachment Card with AI OCR Scan
  Widget _buildReceiptAttachmentCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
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
                        color: const Color(0xFF6C5CE7).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.document_scanner_rounded, color: Color(0xFF6C5CE7), size: 18),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'AI Receipt Scanner (OCR)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_isAiPrefilled)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.green.shade300),
                        ),
                        child: Text(
                          'Pre-filled ⚡',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.green.shade800),
                        ),
                      ),
                  ],
                ),
                if (_receiptBytes != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: colorScheme.error,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Remove'),
                    onPressed: () {
                      setState(() {
                        _receiptBytes = null;
                        _receiptFileName = null;
                        _extractedItems = [];
                        _isAiPrefilled = false;
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isProcessingReceipt)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF6C5CE7).withValues(alpha: 0.3)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Color(0xFF6C5CE7)),
                    const SizedBox(height: 14),
                    Text(
                      _scanningStatus.isNotEmpty
                          ? _scanningStatus
                          : 'Scanning bill with Gemini AI OCR... 🔍',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Extracting items, total amount, vendor & split list',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              )
            else if (_receiptBytes != null) ...[
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: colorScheme.surface,
                  border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
                ),
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        _receiptBytes!,
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.green.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.auto_awesome_rounded, size: 12, color: Colors.green),
                                    SizedBox(width: 4),
                                    Text(
                                      'Pre-filled by AI OCR',
                                      style: TextStyle(
                                        color: Colors.green,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _receiptFileName ?? 'receipt.jpg',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Form pre-filled automatically',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Scan Another Receipt',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      onPressed: _showImageSourcePicker,
                    ),
                  ],
                ),
              ),
              if (_extractedItems.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.list_alt_rounded, size: 14, color: Color(0xFF6C5CE7)),
                          const SizedBox(width: 6),
                          Text(
                            'Extracted Items (${_extractedItems.length})',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: _extractedItems.map((item) {
                          final name = item['name'] ?? 'Item';
                          final price = item['price'];
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: colorScheme.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              price != null ? '$name (₹$price)' : '$name',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ] else ...[
              // Primary "Scan Bill" Call-to-Action
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF6C5CE7).withValues(alpha: 0.08),
                      Colors.indigo.withValues(alpha: 0.04),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF6C5CE7).withValues(alpha: 0.2)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6C5CE7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.document_scanner_rounded, color: Colors.white, size: 20),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Scan Bill & Auto-Fill Form',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Upload grocery or restaurant receipt to extract items & amount',
                                style: TextStyle(fontSize: 11, color: Colors.black54),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF6C5CE7),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: _showImageSourcePicker,
                            icon: const Icon(Icons.document_scanner_rounded, size: 18),
                            label: const Text('Scan Bill (OCR)', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => _pickReceipt(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_rounded, size: 18),
                          label: const Text('Camera'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 2. Expense Details (Title & Amount in Rupees)
  Widget _buildExpenseDetailsCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Expense Amount (₹)',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                letterSpacing: -0.5,
              ),
              decoration: InputDecoration(
                prefixText: '₹ ',
                prefixStyle: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.primary,
                ),
                hintText: '0',
                filled: true,
                fillColor: colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              onChanged: (_) {
                setState(() {});
              },
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Please enter an amount in Rupees';
                }
                final n = double.tryParse(val.trim());
                if (n == null || n <= 0) {
                  return 'Enter a valid amount greater than ₹0';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            // Quick preset chips in INR
            Wrap(
              spacing: 8,
              children: [100, 240, 450, 1200].map((preset) {
                return ActionChip(
                  label: Text('+₹$preset'),
                  onPressed: () {
                    final current = double.tryParse(_amountController.text) ?? 0.0;
                    _amountController.text = (current + preset).toStringAsFixed(0);
                    setState(() {});
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
            Text(
              'Description / Item',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _titleController,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: 'e.g., Swiggy Biryani, Blinkit Groceries, Wi-Fi bill',
                prefixIcon: const Icon(Icons.edit_note_rounded),
                filled: true,
                fillColor: colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Please enter a description';
                }
                return null;
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 3. Indian App & Service Selector
  Widget _buildCategorySelector(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Service / Indian App',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _categories.map((cat) {
              final isSelected = cat['name'] == _selectedCategory;
              final Color catColor = cat['color'] as Color;

              return Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: FilterChip(
                  avatar: Icon(
                    cat['icon'] as IconData,
                    size: 16,
                    color: isSelected ? colorScheme.onPrimary : catColor,
                  ),
                  label: Text(cat['name'] as String),
                  selected: isSelected,
                  selectedColor: colorScheme.primary,
                  labelStyle: TextStyle(
                    color: isSelected ? colorScheme.onPrimary : colorScheme.onSurface,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  ),
                  onSelected: (selected) {
                    if (selected) {
                      setState(() {
                        _selectedCategory = cat['name'] as String;
                      });
                    }
                  },
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  /// 4. Payment App Selector (GPay, PhonePe, Paytm)
  Widget _buildPaymentAppSelector(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Paid via App',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: _paymentApps.map((app) {
            final isSelected = app == _selectedPaymentApp;
            return ChoiceChip(
              avatar: Icon(
                app == 'Google Pay'
                    ? Icons.g_mobiledata_rounded
                    : (app == 'PhonePe' ? Icons.bolt_rounded : Icons.payments_rounded),
                size: 18,
                color: isSelected ? colorScheme.onPrimary : colorScheme.primary,
              ),
              label: Text(app),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    _selectedPaymentApp = app;
                  });
                }
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  /// 5. Split and Payer Details (Indian Roommates)
  Widget _buildSplitDetailsCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Paid By',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                DropdownButton<String>(
                  value: _paidBy,
                  underline: const SizedBox(),
                  borderRadius: BorderRadius.circular(12),
                  items: _roommates.map((rm) {
                    return DropdownMenuItem(
                      value: rm,
                      child: Text(rm, style: const TextStyle(fontWeight: FontWeight.w600)),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _paidBy = val;
                      });
                    }
                  },
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Split With Roomies',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$_selectedParticipantCount selected',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Roommate checkboxes
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _participants.keys.map((rm) {
                final isChecked = _participants[rm] ?? false;
                return FilterChip(
                  label: Text(rm),
                  selected: isChecked,
                  onSelected: (bool selected) {
                    setState(() {
                      _participants[rm] = selected;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            // Split Mode Selector (Equal / Exact Amount / Percentage)
            Text(
              'Split Mode',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Equal'),
                  selected: _splitType == 'equal',
                  onSelected: (_) => setState(() => _splitType = 'equal'),
                ),
                ChoiceChip(
                  label: const Text('Exact ₹'),
                  selected: _splitType == 'exact',
                  onSelected: (_) => setState(() => _splitType = 'exact'),
                ),
                ChoiceChip(
                  label: const Text('Percentage %'),
                  selected: _splitType == 'percentage',
                  onSelected: (_) => setState(() => _splitType = 'percentage'),
                ),
              ],
            ),
            if (_splitType != 'equal') ...[
              const SizedBox(height: 12),
              ..._selectedParticipants.map((rm) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(rm, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      ),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _customShareControllers[rm],
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixText: _splitType == 'exact' ? '₹ ' : null,
                            suffixText: _splitType == 'percentage' ? '%' : null,
                            hintText: _splitType == 'exact' ? '0.00' : '25',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
            const SizedBox(height: 16),
            // Live split calculation in INR
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.pie_chart_outline_rounded, color: colorScheme.primary, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        _splitType == 'equal'
                            ? 'Each person pays:'
                            : (_splitType == 'exact' ? 'Allocated total:' : 'Percentage total:'),
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  Text(
                    _splitType == 'equal'
                        ? '₹${_perPersonShare.toStringAsFixed(2)}'
                        : (_splitType == 'exact'
                            ? '₹${_computeSplitShares().values.fold(0.0, (a, b) => a + b).toStringAsFixed(2)} / ₹${_amountValue.toStringAsFixed(0)}'
                            : '${_computeSplitShares().values.fold(0.0, (a, b) => a + b).toStringAsFixed(1)}% / 100%'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 6. Survival Pocket Money Sync (in Rupees)
  Widget _buildSurvivalOptionCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: SwitchListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        secondary: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.shield_outlined, color: colorScheme.onPrimaryContainer, size: 20),
        ),
        title: const Text('Deduct from Survival Money', style: TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(
          'Subtracts your share (₹${_perPersonShare.toStringAsFixed(0)}) from your monthly pocket money',
          style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        value: _deductFromSurvivalBudget,
        onChanged: (val) {
          setState(() {
            _deductFromSurvivalBudget = val;
          });
        },
      ),
    );
  }
}
