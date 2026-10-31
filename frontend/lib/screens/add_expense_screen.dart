import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class AddExpenseScreen extends StatefulWidget {
  const AddExpenseScreen({super.key});

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  final ImagePicker _picker = ImagePicker();
  Uint8List? _receiptBytes;
  String? _receiptFileName;
  bool _isProcessingReceipt = false;

  // Selected Category with Indian Services
  String _selectedCategory = 'Swiggy';
  final List<Map<String, dynamic>> _categories = [
    {'name': 'Swiggy', 'icon': Icons.delivery_dining_rounded, 'color': Colors.deepOrange},
    {'name': 'Zomato', 'icon': Icons.restaurant_rounded, 'color': Colors.red},
    {'name': 'Blinkit', 'icon': Icons.shopping_basket_rounded, 'color': Colors.amber.shade800},
    {'name': 'Instamart', 'icon': Icons.shopping_bag_rounded, 'color': Colors.purple},
    {'name': 'Airtel Wi-Fi', 'icon': Icons.wifi_rounded, 'color': Colors.blue},
    {'name': 'Hostel Mess', 'icon': Icons.fastfood_rounded, 'color': Colors.teal},
    {'name': 'Electricity', 'icon': Icons.bolt_rounded, 'color': Colors.orange},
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

  double get _perPersonShare =>
      _selectedParticipantCount > 0 ? (_amountValue / _selectedParticipantCount) : 0.0;

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt(ImageSource source) async {
    try {
      setState(() {
        _isProcessingReceipt = true;
      });

      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );

      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        setState(() {
          _receiptBytes = bytes;
          _receiptFileName = pickedFile.name;
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_outline, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Receipt attached: ${pickedFile.name}'),
                  ),
                ],
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not access camera/gallery: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessingReceipt = false;
        });
      }
    }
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

  void _saveExpense() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (_selectedParticipantCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one roommate to split with.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final double amount = _amountValue;
    final String title = _titleController.text.trim();
    final catInfo = _categories.firstWhere((c) => c['name'] == _selectedCategory);

    final result = {
      'title': title,
      'serviceApp': _selectedCategory,
      'paymentApp': _selectedPaymentApp,
      'payer': _paidBy,
      'total': amount,
      'yourShare': _participants['You (Manya)'] == true ? _perPersonShare : 0.0,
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
                        icon: const Icon(Icons.group_add_rounded),
                        label: Text(
                          _selectedParticipantCount > 0
                              ? 'Split ₹${_amountValue.toStringAsFixed(0)} ($_selectedParticipantCount Roomies)'
                              : 'Save Expense',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        onPressed: _saveExpense,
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

  /// 1. Receipt Camera & Gallery Attachment Card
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
                    Icon(Icons.receipt_long_rounded, color: colorScheme.primary, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Bill Receipt',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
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
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isProcessingReceipt)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_receiptBytes != null)
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: colorScheme.surface,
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
                                  color: Colors.teal.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Receipt Attached',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: Colors.teal.shade800,
                                    fontWeight: FontWeight.bold,
                                  ),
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
                            'Verified proof for PG roomies',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Retake Photo',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      onPressed: _showImageSourcePicker,
                    ),
                  ],
                ),
              )
            else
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
                      onPressed: () => _pickReceipt(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_rounded),
                      label: const Text('Camera Snap'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => _pickReceipt(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Upload Bill'),
                    ),
                  ),
                ],
              ),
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
                        'Each person pays:',
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  Text(
                    '₹${_perPersonShare.toStringAsFixed(0)}',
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
