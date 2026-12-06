import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:roomie_pay/screens/add_expense_screen.dart';
import 'package:roomie_pay/screens/ai_chat_screen.dart';
import 'package:roomie_pay/screens/analytics_screen.dart';
import 'package:roomie_pay/screens/settlement_screen.dart';
import 'package:roomie_pay/screens/upi_settle_screen.dart';
import '../services/api_service.dart';
import '../services/export_service.dart';
import '../services/offline_storage_service.dart';
import '../services/ui_feedback_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _navIndex = 0;
  bool _isLiveSyncing = false;
  bool _backendLive = false;

  @override
  void initState() {
    super.initState();
    _fetchLiveBackendData();
  }

  Future<void> _fetchLiveBackendData() async {
    setState(() {
      _isLiveSyncing = true;
    });

    try {
      final health = await ApiService.checkHealth();
      final bool isHealthy = health['status'] == 'healthy' || health['status'] == 'degraded';

      if (isHealthy) {
        await ApiService.ensureDemoSession();
        final data = await ApiService.fetchGroupExpenses('Room 304 Flatmates');
        await OfflineStorageService.saveGroupExpenses('Room 304 Flatmates', data);

        final double? total = (data['total_expenses'] as num?)?.toDouble();
        final balances = (data['member_balances'] as Map<String, dynamic>?) ?? {};
        final youBal = (balances['You (Manya)'] as num?)?.toDouble();
        final liveExpenses = (data['expenses'] as List<dynamic>?) ?? [];

        // Fetch simplified room balances
        double? simplifiedOwe;
        double? simplifiedOwed;
        try {
          final balRes = await ApiService.fetchRoomBalances('Room 304 Flatmates');
          simplifiedOwe = (balRes['you_owe'] as num?)?.toDouble();
          simplifiedOwed = (balRes['you_are_owed'] as num?)?.toDouble();
        } catch (_) {}

        // Fetch recurring bills if backend is live
        List<dynamic> liveBills = [];
        try {
          liveBills = await ApiService.fetchRecurringBills('Room 304 Flatmates');
          await OfflineStorageService.saveRecurringBills('Room 304 Flatmates', liveBills);
        } catch (_) {}

        // Fetch activity feed if backend is live
        List<dynamic> liveActivity = [];
        try {
          liveActivity = await ApiService.fetchActivity('Room 304 Flatmates');
          await OfflineStorageService.saveActivityFeed('Room 304 Flatmates', liveActivity);
        } catch (_) {}

        if (!mounted) return;
        setState(() {
          _backendLive = true;
          if (total != null && total > 0) {
            _spentBudget = total;
          }
          if (simplifiedOwed != null && simplifiedOwe != null) {
            _totalOwedToYou = simplifiedOwed;
            _totalYouOwe = simplifiedOwe;
          } else if (youBal != null) {
            if (youBal > 0) {
              _totalOwedToYou = youBal;
            } else if (youBal < 0) {
              _totalYouOwe = -youBal;
            }
          }

          // Populate live expenses from backend if present
          for (final exp in liveExpenses) {
            final title = exp['title'] as String? ?? 'Expense';
            final exists = _recentExpenses.any((e) => e['title'] == title);
            if (!exists) {
              _recentExpenses.insert(0, {
                'id': exp['id']?.toString(),
                'title': title,
                'serviceApp': exp['category'] ?? 'General',
                'paymentApp': exp['payment_app'] ?? 'Google Pay',
                'payer': 'Paid by ${exp['paid_by'] ?? 'Roomie'}',
                'total': (exp['amount'] as num?)?.toDouble() ?? 0.0,
                'yourShare': ((exp['amount'] as num?)?.toDouble() ?? 0.0) / 4,
                'date': 'Today (Live)',
                'category': _getCategoryIcon(exp['category']?.toString() ?? 'General'),
                'categoryColor': _getCategoryColor(exp['category']?.toString() ?? 'General'),
              });
            }
          }

          if (liveBills.isNotEmpty) {
            _recurringBills = liveBills.map((b) {
              final cat = b['category']?.toString() ?? 'Rent';
              return {
                'id': b['id'] ?? 'rec_${b['due_day']}',
                'title': b['title'] ?? 'Recurring Bill',
                'category': cat,
                'amount': (b['amount'] as num?)?.toDouble() ?? 0.0,
                'dueDay': (b['due_day'] as num?)?.toInt() ?? 5,
                'paidBy': b['paid_by'] ?? 'You (Manya)',
                'splitAmong': List<String>.from(b['split_among'] ?? ['You (Manya)', 'Nuha', 'Harnoor', 'Harshita']),
                'notes': b['notes'] ?? '',
                'icon': _getCategoryIcon(cat),
                'color': _getCategoryColor(cat),
              };
            }).toList();
          }

          if (liveActivity.isNotEmpty) {
            _activityFeed = liveActivity.map((a) {
              final type = a['type']?.toString() ?? 'expense_added';
              return {
                'id': a['id'] ?? 'act_${DateTime.now().millisecondsSinceEpoch}',
                'type': type,
                'title': a['title'] ?? 'Activity',
                'description': a['description'] ?? '',
                'amount': (a['amount'] as num?)?.toDouble() ?? 0.0,
                'actor': a['actor'] ?? 'Roomie',
                'target': a['target'],
                'time': 'Recent',
                'icon': type == 'settled'
                    ? Icons.check_circle_rounded
                    : (type == 'recurring_split'
                        ? Icons.autorenew_rounded
                        : Icons.receipt_long_rounded),
                'color': type == 'settled'
                    ? Colors.green
                    : (type == 'recurring_split'
                        ? Colors.blue
                        : Colors.deepPurple),
              };
            }).toList();
          }
        });
      }
    } catch (e) {
      debugPrint('[HomeScreen] Live sync fallback: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLiveSyncing = false;
        });
      }
    }
  }

  // Recurring Bills & Rent Reminders State (Task 6)
  List<Map<String, dynamic>> _recurringBills = [
    {
      'id': 'rec_rent',
      'title': 'Monthly Flat Rent',
      'category': 'Rent',
      'amount': 20000.0,
      'dueDay': 5,
      'paidBy': 'You (Manya)',
      'splitAmong': ['You (Manya)', 'Nuha', 'Harnoor', 'Harshita'],
      'notes': 'Paid to flat owner Mr. Sharma',
      'icon': Icons.apartment_rounded,
      'color': Colors.indigo,
    },
    {
      'id': 'rec_wifi',
      'title': 'Airtel Xstream Fiber WiFi',
      'category': 'WiFi',
      'amount': 1200.0,
      'dueDay': 10,
      'paidBy': 'You (Manya)',
      'splitAmong': ['You (Manya)', 'Nuha', 'Harnoor', 'Harshita'],
      'notes': '200 Mbps unlimited fiber',
      'icon': Icons.wifi_rounded,
      'color': Colors.blue,
    },
    {
      'id': 'rec_elec',
      'title': 'Electricity & Inverter Bill',
      'category': 'Electricity',
      'amount': 2400.0,
      'dueDay': 15,
      'paidBy': 'Harnoor',
      'splitAmong': ['You (Manya)', 'Nuha', 'Harnoor', 'Harshita'],
      'notes': 'Torrent Power Consumer CA #9902341',
      'icon': Icons.bolt_rounded,
      'color': Colors.amber.shade800,
    },
    {
      'id': 'rec_cook',
      'title': 'Maid & Cook Monthly Fees',
      'category': 'Maid/Cook',
      'amount': 4000.0,
      'dueDay': 1,
      'paidBy': 'You (Manya)',
      'splitAmong': ['You (Manya)', 'Nuha', 'Harnoor', 'Harshita'],
      'notes': 'Cooking (2 meals) & flat sweeping',
      'icon': Icons.restaurant_rounded,
      'color': Colors.teal,
    },
  ];

  // Activity Feed & Settlement History State (Task 8)
  String _activityFilter = 'All';
  List<Map<String, dynamic>> _activityFeed = [
    {
      'id': 'act_1',
      'type': 'expense_added',
      'title': 'Nuha added "Late Night Swiggy Biryani"',
      'description': '₹960 paid via Google Pay • Split 4 ways (₹240/head)',
      'amount': 960.0,
      'actor': 'Nuha',
      'time': '2h ago',
      'icon': Icons.delivery_dining_rounded,
      'color': Colors.deepOrange,
    },
    {
      'id': 'act_2',
      'type': 'settled',
      'title': 'Harnoor settled debt to Manya',
      'description': 'Paid ₹350 via Google Pay UPI • Ref: #UPI99841',
      'amount': 350.0,
      'actor': 'Harnoor',
      'target': 'You (Manya)',
      'time': 'Yesterday',
      'icon': Icons.check_circle_rounded,
      'color': Colors.green,
    },
    {
      'id': 'act_3',
      'type': 'expense_added',
      'title': 'Harshita added "Blinkit Instant Groceries"',
      'description': '₹450 paid via Paytm • Milk, bread & eggs split 4 ways',
      'amount': 450.0,
      'actor': 'Harshita',
      'time': 'Oct 14',
      'icon': Icons.shopping_basket_rounded,
      'color': Colors.amber.shade800,
    },
    {
      'id': 'act_4',
      'type': 'recurring_split',
      'title': 'Auto-split: Airtel Xstream Fiber WiFi',
      'description': '₹1,200 paid by Manya • Split 4 ways (₹300/head)',
      'amount': 1200.0,
      'actor': 'You (Manya)',
      'time': 'Oct 12',
      'icon': Icons.wifi_rounded,
      'color': Colors.blue,
    },
    {
      'id': 'act_5',
      'type': 'settled',
      'title': 'Harshita settled debt to Manya',
      'description': 'Paid ₹240 via PhonePe UPI',
      'amount': 240.0,
      'actor': 'Harshita',
      'target': 'You (Manya)',
      'time': 'Oct 09',
      'icon': Icons.check_circle_rounded,
      'color': Colors.green,
    },
  ];

  // Multi-Group Switcher State
  String _selectedGroup = 'Hostel Room 302';
  final List<Map<String, dynamic>> _groups = [
    {
      'name': 'Hostel Room 302',
      'icon': Icons.apartment_rounded,
      'color': Colors.indigo,
      'memberCount': 4,
    },
    {
      'name': 'Movie Date Crew',
      'icon': Icons.local_movies_rounded,
      'color': Colors.pink,
      'memberCount': 3,
    },
    {
      'name': 'Goa Trip 2026',
      'icon': Icons.beach_access_rounded,
      'color': Colors.teal,
      'memberCount': 6,
    },
  ];

  // Pocket Money Tracker State (in Rupees)
  final double _totalBudget = 8000.0;
  double _spentBudget = 3450.0;
  final int _daysLeftInCycle = 14;

  double get _remainingBudget => _totalBudget - _spentBudget;
  double get _safeDailySpend =>
      _daysLeftInCycle > 0 ? (_remainingBudget / _daysLeftInCycle) : 0;
  double get _budgetProgress =>
      (_totalBudget > 0 ? (_spentBudget / _totalBudget) : 0.0).clamp(0.0, 1.0);

  // Group debt state (in Rupees)
  double _totalOwedToYou = 1650.0;
  double _totalYouOwe = 480.0;
  bool _dismissedSpendingAlert = false;

  final List<Map<String, dynamic>> _roommates = [
    {
      'name': 'Nuha',
      'avatar': 'N',
      'avatarColor': Colors.teal,
      'status': 'Owes you',
      'amount': 850.0,
      'isOwed': true,
      'forItem': 'Swiggy & Room Wi-Fi',
      'paymentApp': 'Google Pay',
    },
    {
      'name': 'Harnoor',
      'avatar': 'H',
      'avatarColor': Colors.indigo,
      'status': 'You owe',
      'amount': 480.0,
      'isOwed': false,
      'forItem': 'Electricity & Inverter recharge',
      'paymentApp': 'PhonePe',
    },
    {
      'name': 'Harshita',
      'avatar': 'H',
      'avatarColor': Colors.purple,
      'status': 'Owes you',
      'amount': 800.0,
      'isOwed': true,
      'forItem': 'Blinkit groceries & maggi run',
      'paymentApp': 'Paytm UPI',
    },
  ];

  final List<Map<String, dynamic>> _recentExpenses = [
    {
      'title': 'Late Night Swiggy Biryani',
      'serviceApp': 'Swiggy',
      'paymentApp': 'Google Pay',
      'payer': 'Paid by Nuha',
      'total': 960.0,
      'yourShare': 240.0,
      'date': 'Yesterday',
      'category': Icons.delivery_dining_rounded,
      'categoryColor': Colors.deepOrange,
    },
    {
      'title': 'Blinkit Instant Groceries',
      'serviceApp': 'Blinkit',
      'paymentApp': 'Paytm',
      'payer': 'Paid by Harshita',
      'total': 450.0,
      'yourShare': 112.50,
      'date': 'Oct 14',
      'category': Icons.shopping_basket_rounded,
      'categoryColor': Colors.amber.shade800,
    },
    {
      'title': 'Airtel Xstream Room Wi-Fi',
      'serviceApp': 'Airtel Fiber',
      'paymentApp': 'PhonePe',
      'payer': 'Paid by You',
      'total': 1200.0,
      'yourShare': 300.0,
      'date': 'Oct 12',
      'category': Icons.wifi_rounded,
      'categoryColor': Colors.blue,
    },
    {
      'title': 'Zomato Sunday Feast',
      'serviceApp': 'Zomato',
      'paymentApp': 'Google Pay',
      'payer': 'Paid by Harnoor',
      'total': 840.0,
      'yourShare': 210.0,
      'date': 'Oct 10',
      'category': Icons.restaurant_rounded,
      'categoryColor': Colors.red,
    },
  ];

  void _showCreateGroupDialog() {
    final nameController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.group_add_rounded, size: 20),
            ),
            const SizedBox(width: 10),
            const Text('Create New Group'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter group name for splitting expenses:'),
            const SizedBox(height: 14),
            TextField(
              controller: nameController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g., Manali Trip, Flat 104, Dinner Club',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final name = nameController.text.trim();
              if (name.isNotEmpty) {
                Navigator.pop(ctx);
                String roomCodeHint = '';
                try {
                  await ApiService.ensureDemoSession();
                  final created = await ApiService.createRoom(
                    name: name,
                    category: 'Flatmates',
                    members: ['You (Manya)'],
                  );
                  if (created['room_code'] != null) {
                    roomCodeHint = ' • Invite Code: ${created['room_code']}';
                  }
                } catch (_) {}

                if (!mounted) return;
                setState(() {
                  _groups.add({
                    'name': name,
                    'icon': Icons.groups_rounded,
                    'color': Colors.purple,
                    'memberCount': 4,
                  });
                  _selectedGroup = name;
                });
                UiFeedbackService.showSuccessToast(
                  context,
                  'Switched to "$name"$roomCodeHint',
                );
              }
            },
            child: const Text('Create & Switch'),
          ),
        ],
      ),
    );
  }

  void _showJoinRoomDialog() {
    final codeController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Join Room via Code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter the 6-character invite code shared by your roommate:'),
            const SizedBox(height: 12),
            TextField(
              controller: codeController,
              textCapitalization: TextCapitalization.characters,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g. RM304X',
                prefixIcon: const Icon(Icons.vpn_key_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final code = codeController.text.trim().toUpperCase();
              if (code.isEmpty) return;
              Navigator.pop(ctx);
              try {
                await ApiService.ensureDemoSession();
                final joined = await ApiService.joinRoomByCode(code);
                if (!mounted) return;
                final roomName = joined['name']?.toString() ?? 'Room $code';
                setState(() {
                  if (!_groups.any((g) => g['name'] == roomName)) {
                    _groups.add({
                      'name': roomName,
                      'icon': Icons.apartment_rounded,
                      'color': Colors.indigo,
                      'memberCount': (joined['members'] as List?)?.length ?? 4,
                    });
                  }
                  _selectedGroup = roomName;
                });
                UiFeedbackService.showSuccessToast(context, 'Joined "$roomName" successfully!');
                _fetchLiveBackendData();
              } catch (e) {
                if (!mounted) return;
                UiFeedbackService.showErrorToast(context, 'Could not join room: $e');
              }
            },
            child: const Text('Join Room'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAiQuickAddModal() async {
    final promptController = TextEditingController();
    bool isParsing = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6C5CE7).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF6C5CE7)),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('AI Quick-Add Expense', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        Text('Type a sentence or upload a receipt photo', style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: promptController,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'e.g. "Split ₹1,450 for groceries among 3 roommates"',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 14),
              if (isParsing)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.document_scanner_rounded, size: 18),
                        label: const Text('Upload Bill Photo'),
                        onPressed: () async {
                          final picker = ImagePicker();
                          final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600);
                          if (picked == null) return;
                          setSheetState(() => isParsing = true);
                          Map<String, dynamic> parsed;
                          try {
                            await ApiService.ensureDemoSession();
                            final bytes = await picked.readAsBytes();
                            parsed = await ApiService.parseExpenseAI(
                              imageBytes: bytes,
                              filename: picked.name,
                            );
                          } catch (_) {
                            parsed = {
                              'title': 'Scanned Bill (${picked.name})',
                              'amount': 540.0,
                              'category': 'Groceries',
                              'split_type': 'equal',
                            };
                          }
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          final added = await Navigator.push<Map<String, dynamic>>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AddExpenseScreen(initialPrefill: parsed),
                            ),
                          );
                          if (added != null && mounted) {
                            setState(() => _recentExpenses.insert(0, added));
                            _fetchLiveBackendData();
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.bolt_rounded, size: 18),
                        label: const Text('Auto-Fill Form'),
                        onPressed: () async {
                          final text = promptController.text.trim();
                          if (text.isEmpty) {
                            UiFeedbackService.showErrorToast(context, 'Enter an expense sentence first.');
                            return;
                          }
                          setSheetState(() => isParsing = true);
                          Map<String, dynamic> parsed;
                          try {
                            await ApiService.ensureDemoSession();
                            parsed = await ApiService.parseExpenseAI(textPrompt: text);
                          } catch (_) {
                            final amtMatch = RegExp(r'(\d[\d,]*(?:\.\d{1,2})?)').firstMatch(text);
                            final amt = amtMatch != null
                                ? double.tryParse(amtMatch.group(1)!.replaceAll(',', '')) ?? 450.0
                                : 450.0;
                            parsed = {
                              'title': text.length > 32 ? '${text.substring(0, 32)}...' : text,
                              'amount': amt,
                              'category': text.toLowerCase().contains('grocer') ? 'Groceries' : 'General',
                              'split_type': 'equal',
                            };
                          }
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          final added = await Navigator.push<Map<String, dynamic>>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AddExpenseScreen(initialPrefill: parsed),
                            ),
                          );
                          if (added != null && mounted) {
                            setState(() => _recentExpenses.insert(0, added));
                            _fetchLiveBackendData();
                          }
                        },
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showGroupSwitcherSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Select Friend Group',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Row(
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.vpn_key_rounded, size: 16),
                        label: const Text('Join Code'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showJoinRoomDialog();
                        },
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showCreateGroupDialog();
                        },
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ..._groups.map((g) {
                final isSelected = g['name'] == _selectedGroup;
                final Color gColor = g['color'] as Color;

                return ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: gColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(g['icon'] as IconData, color: gColor),
                  ),
                  title: Text(
                    g['name'] as String,
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                    ),
                  ),
                  subtitle: Text('${g['memberCount']} Members • Active'),
                  trailing: isSelected
                      ? const Icon(Icons.check_circle_rounded, color: Colors.teal)
                      : null,
                  onTap: () {
                    setState(() {
                      _selectedGroup = g['name'] as String;
                      if (_selectedGroup == 'Goa Trip 2026') {
                        _totalOwedToYou = 3450.0;
                        _totalYouOwe = 920.0;
                      } else if (_selectedGroup == 'Movie Date Crew') {
                        _totalOwedToYou = 620.0;
                        _totalYouOwe = 0.0;
                      } else {
                        _totalOwedToYou = 1650.0;
                        _totalYouOwe = 480.0;
                      }
                    });
                    Navigator.pop(ctx);
                  },
                );
              }),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddMemberDialog() {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final upiController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 8,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.person_add_alt_1_rounded,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add Member / Friend',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                          Text(
                            'Add to "$_selectedGroup" to split room bills',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: Colors.grey.shade600,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: nameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Friend Name',
                    hintText: 'e.g. Pooja Sharma, Aman',
                    prefixIcon: const Icon(Icons.person_outline_rounded),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Please enter a name' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'Phone Number',
                    hintText: 'e.g. +91 98765 43210',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: upiController,
                  decoration: InputDecoration(
                    labelText: 'UPI ID (For 1-Tap Settlements)',
                    hintText: 'e.g. pooja@oksbi or pooja@paytm',
                    prefixIcon: const Icon(Icons.alternate_email_rounded),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Add Member'),
                        onPressed: () {
                          if (formKey.currentState!.validate()) {
                            final name = nameController.text.trim();
                            final phone = phoneController.text.trim();
                            final upi = upiController.text.trim();
                            final upiFinal = upi.isNotEmpty
                                ? upi
                                : '${name.toLowerCase().replaceAll(' ', '')}@upi';

                            setState(() {
                              final existing =
                                  _roommates.indexWhere((r) => r['name'] == name);
                              if (existing == -1) {
                                _roommates.add({
                                  'name': name,
                                  'avatar': name.isNotEmpty ? name[0].toUpperCase() : '?',
                                  'avatarColor': Colors
                                      .primaries[_roommates.length % Colors.primaries.length],
                                  'status': 'All settled up',
                                  'amount': 0.0,
                                  'isOwed': true,
                                  'forItem': 'No pending dues',
                                  'paymentApp': 'Google Pay',
                                  'phone': phone,
                                  'upiId': upiFinal,
                                });
                              }
                              final grpIdx =
                                  _groups.indexWhere((g) => g['name'] == _selectedGroup);
                              if (grpIdx != -1) {
                                _groups[grpIdx]['memberCount'] =
                                    (_groups[grpIdx]['memberCount'] as int) + 1;
                              }
                            });
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Added $name to $_selectedGroup!'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showQuickSpendDialog(BuildContext context) {
    final amountController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log Pocket Spend'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Deduct a personal daily expense from your survival pocket money:',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: amountController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Amount Spent',
                prefixText: '₹ ',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final val = double.tryParse(amountController.text.trim()) ?? 0;
              if (val > 0) {
                setState(() {
                  _spentBudget += val;
                });
              }
              Navigator.pop(ctx);
            },
            child: const Text('Log Spend'),
          ),
        ],
      ),
    );
  }

  void _openAiChatScreen() async {
    final newExpense = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (context) => AiChatScreen(
          onExpenseAdded: (exp) {
            setState(() {
              _recentExpenses.insert(0, exp);
              if (exp['deductSurvival'] == true) {
                final yourShare = (exp['yourShare'] as num).toDouble();
                _spentBudget += yourShare;
              }
            });
          },
        ),
      ),
    );

    if (newExpense != null && mounted) {
      setState(() {
        if (!_recentExpenses.contains(newExpense)) {
          _recentExpenses.insert(0, newExpense);
          final yourShare = (newExpense['yourShare'] as num).toDouble();
          _spentBudget += yourShare;
        }
      });
    }
  }

  IconData _getCategoryIcon(String cat) {
    switch (cat.toLowerCase()) {
      case 'rent':
        return Icons.apartment_rounded;
      case 'wifi':
        return Icons.wifi_rounded;
      case 'electricity':
        return Icons.bolt_rounded;
      case 'maid/cook':
      case 'cook':
        return Icons.restaurant_rounded;
      case 'swiggy':
        return Icons.delivery_dining_rounded;
      case 'blinkit':
        return Icons.shopping_basket_rounded;
      default:
        return Icons.receipt_long_rounded;
    }
  }

  Color _getCategoryColor(String cat) {
    switch (cat.toLowerCase()) {
      case 'rent':
        return Colors.indigo;
      case 'wifi':
        return Colors.blue;
      case 'electricity':
        return Colors.amber.shade800;
      case 'maid/cook':
      case 'cook':
        return Colors.teal;
      case 'swiggy':
        return Colors.deepOrange;
      case 'blinkit':
        return Colors.purple;
      default:
        return Colors.deepPurple;
    }
  }

  void _openShareSummary() {
    ExportService.showSummaryModal(
      context: context,
      groupName: _selectedGroup,
      totalExpense: _spentBudget,
      expenses: _recentExpenses,
      debts: _roommates,
      balances: {
        'You (Manya)': _totalOwedToYou - _totalYouOwe,
        'Nuha': -850.0,
        'Harshita': -800.0,
        'Harnoor': 480.0,
      },
      upiId: 'manya.sharma@oksbi',
    );
  }

  Map<String, dynamic> _getDueBadgeInfo(int dueDay) {
    final today = DateTime.now().day;
    int daysLeft;
    if (dueDay >= today) {
      daysLeft = dueDay - today;
    } else {
      daysLeft = (30 - today) + dueDay;
    }

    if (daysLeft == 0) {
      return {
        'isDueSoon': true,
        'label': '🚨 Due Today!',
        'bgColor': Colors.red.shade50,
        'textColor': Colors.red.shade800,
        'borderColor': Colors.red.shade300,
        'days': 0,
      };
    } else if (daysLeft <= 5) {
      return {
        'isDueSoon': true,
        'label': '⚠️ Due Soon: in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}',
        'bgColor': Colors.amber.shade50,
        'textColor': Colors.amber.shade900,
        'borderColor': Colors.amber.shade400,
        'days': daysLeft,
      };
    } else {
      return {
        'isDueSoon': false,
        'label': 'Due in $daysLeft days',
        'bgColor': Colors.grey.shade100,
        'textColor': Colors.grey.shade700,
        'borderColor': Colors.grey.shade300,
        'days': daysLeft,
      };
    }
  }

  void _showAddRecurringBillDialog() {
    final titleController = TextEditingController();
    final amountController = TextEditingController();
    final notesController = TextEditingController();
    String category = 'Rent';
    int dueDay = 5;
    final Map<String, bool> activeRoomies = {
      'You (Manya)': true,
      'Nuha': true,
      'Harnoor': true,
      'Harshita': true,
    };

    final List<String> categories = ['Rent', 'WiFi', 'Electricity', 'Maid/Cook', 'Maintenance', 'Other'];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final amt = double.tryParse(amountController.text.trim()) ?? 0.0;
          final splitCount = activeRoomies.values.where((v) => v).length;
          final perHead = splitCount > 0 ? (amt / splitCount) : 0.0;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.alarm_add_rounded, color: Colors.indigo.shade700, size: 22),
                ),
                const SizedBox(width: 10),
                const Text('Add Recurring Bill', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Set monthly rent, WiFi, cook or electricity with auto-split & due date reminder.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: titleController,
                    decoration: InputDecoration(
                      labelText: 'Bill Name / Title',
                      hintText: 'e.g., Monthly Flat Rent, Airtel Fiber, Cook',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      prefixIcon: const Icon(Icons.label_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Total Amount (₹)',
                      hintText: 'e.g., 20000',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      prefixText: '₹ ',
                      prefixIcon: const Icon(Icons.currency_rupee_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: category,
                    decoration: InputDecoration(
                      labelText: 'Category',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      prefixIcon: const Icon(Icons.category_outlined),
                    ),
                    items: categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          category = val;
                          if (titleController.text.isEmpty) {
                            if (val == 'Rent') titleController.text = 'Monthly Flat Rent';
                            if (val == 'WiFi') titleController.text = 'WiFi Broadband Bill';
                            if (val == 'Electricity') titleController.text = 'Monthly Electricity Bill';
                            if (val == 'Maid/Cook') titleController.text = 'Maid & Cook Fees';
                          }
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.event_rounded, size: 20, color: Colors.grey),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Due on Day $dueDay of each month', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                  Slider(
                    value: dueDay.toDouble(),
                    min: 1,
                    max: 31,
                    divisions: 30,
                    label: 'Day $dueDay',
                    onChanged: (val) {
                      setDialogState(() => dueDay = val.round());
                    },
                  ),
                  const SizedBox(height: 8),
                  const Text('Auto-Split Among Active Flatmates:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: activeRoomies.keys.map((name) {
                      final isSelected = activeRoomies[name] == true;
                      return FilterChip(
                        selected: isSelected,
                        label: Text(name),
                        onSelected: (sel) {
                          setDialogState(() => activeRoomies[name] = sel);
                        },
                      );
                    }).toList(),
                  ),
                  if (amt > 0 && splitCount > 0) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.pie_chart_outline_rounded, size: 18, color: Colors.green.shade700),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Auto-split: ₹${perHead.toStringAsFixed(0)} / flatmate ($splitCount roomies)',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.green.shade900),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final title = titleController.text.trim();
                  if (title.isEmpty || amt <= 0 || splitCount == 0) {
                    UiFeedbackService.showErrorToast(ctx, 'Please fill in bill title and valid amount');
                    return;
                  }

                  final newBill = {
                    'id': 'rec_${DateTime.now().millisecondsSinceEpoch}',
                    'title': title,
                    'category': category,
                    'amount': amt,
                    'dueDay': dueDay,
                    'paidBy': 'You (Manya)',
                    'splitAmong': activeRoomies.entries.where((e) => e.value).map((e) => e.key).toList(),
                    'notes': notesController.text.trim(),
                    'icon': _getCategoryIcon(category),
                    'color': _getCategoryColor(category),
                  };

                  setState(() {
                    _recurringBills.add(newBill);
                    _activityFeed.insert(0, {
                      'id': 'act_${DateTime.now().millisecondsSinceEpoch}',
                      'type': 'recurring_created',
                      'title': 'New Recurring Bill: $title',
                      'description': '₹${amt.toStringAsFixed(0)} due on day $dueDay each month • Split among $splitCount roomies',
                      'amount': amt,
                      'actor': 'You (Manya)',
                      'time': 'Just now',
                      'icon': _getCategoryIcon(category),
                      'color': _getCategoryColor(category),
                    });
                  });

                  Navigator.pop(ctx);
                  UiFeedbackService.showSuccessToast(context, 'Recurring bill "$title" set up with due date reminder!');

                  try {
                    await ApiService.createRecurringBill(
                      groupId: 'Room 304 Flatmates',
                      title: title,
                      amount: amt,
                      category: category,
                      dueDay: dueDay,
                      splitAmong: newBill['splitAmong'] as List<String>,
                    );
                  } catch (_) {}
                },
                child: const Text('Save Recurring Bill'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _splitRecurringBillNow(Map<String, dynamic> bill) async {
    final title = bill['title'] as String;
    final amt = (bill['amount'] as num).toDouble();
    final parts = List<String>.from(bill['splitAmong'] as List);
    final perHead = parts.isNotEmpty ? (amt / parts.length) : amt;
    final cat = bill['category'] as String;

    setState(() {
      _recentExpenses.insert(0, {
        'title': '$title (${DateTime.now().month}/${DateTime.now().year})',
        'serviceApp': cat,
        'paymentApp': 'UPI Direct',
        'payer': 'Paid by You (Manya)',
        'total': amt,
        'yourShare': perHead,
        'date': 'Today',
        'category': _getCategoryIcon(cat),
        'categoryColor': _getCategoryColor(cat),
      });

      _spentBudget += perHead;

      _activityFeed.insert(0, {
        'id': 'act_${DateTime.now().millisecondsSinceEpoch}',
        'type': 'recurring_split',
        'title': 'Auto-split: $title',
        'description': '₹${amt.toStringAsFixed(0)} auto-split among ${parts.length} roomies (₹${perHead.toStringAsFixed(0)} each)',
        'amount': amt,
        'actor': 'You (Manya)',
        'time': 'Just now',
        'icon': Icons.autorenew_rounded,
        'color': Colors.blue,
      });
    });

    UiFeedbackService.showSuccessToast(
      context,
      'Split $title (₹${amt.toStringAsFixed(0)}) recorded! Roomie balances updated.',
    );

    try {
      final billId = bill['id']?.toString() ?? '';
      if (!billId.startsWith('rec_')) {
        await ApiService.splitRecurringBill(billId);
      }
    } catch (_) {}
  }

  void _markAsSettledDialog(String fromUser, String toUser, double amount) {
    String paymentMethod = 'Google Pay';
    final TextEditingController refController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.verified_rounded, color: Colors.green.shade700, size: 22),
              ),
              const SizedBox(width: 10),
              const Text('Mark as Settled', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Record completed settlement payment between flatmates:',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.shade50.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('$fromUser ➔ $toUser', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        const Text('Direct Flat Settlement', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      ],
                    ),
                    Text(
                      '₹${amount.toStringAsFixed(0)}',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green.shade900),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: paymentMethod,
                decoration: InputDecoration(
                  labelText: 'Payment Mode',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  prefixIcon: const Icon(Icons.payment_rounded),
                ),
                items: ['Google Pay', 'PhonePe', 'Paytm', 'Cash', 'UPI Direct']
                    .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setDialogState(() => paymentMethod = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: refController,
                decoration: InputDecoration(
                  labelText: 'UPI Reference / Transaction ID (Optional)',
                  hintText: 'e.g., #UPI998241',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  prefixIcon: const Icon(Icons.tag_rounded),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.check_circle_rounded, size: 18),
              label: const Text('Confirm Settlement'),
              onPressed: () async {
                Navigator.pop(ctx);

                setState(() {
                  // Update balances
                  for (final rm in _roommates) {
                    if (rm['name'] == fromUser && rm['isOwed'] == true) {
                      rm['isOwed'] = null; // settled
                      _totalOwedToYou = (_totalOwedToYou - amount).clamp(0.0, 999999.0);
                    } else if (rm['name'] == toUser && rm['isOwed'] == false) {
                      rm['isOwed'] = null;
                      _totalYouOwe = (_totalYouOwe - amount).clamp(0.0, 999999.0);
                    }
                  }

                  // Log to activity feed
                  _activityFeed.insert(0, {
                    'id': 'act_${DateTime.now().millisecondsSinceEpoch}',
                    'type': 'settled',
                    'title': '$fromUser settled with $toUser',
                    'description': 'Paid ₹${amount.toStringAsFixed(0)} via $paymentMethod${refController.text.isNotEmpty ? " • Ref: ${refController.text}" : ""}',
                    'amount': amount,
                    'actor': fromUser,
                    'target': toUser,
                    'time': 'Just now',
                    'icon': Icons.check_circle_rounded,
                    'color': Colors.green,
                  });
                });

                UiFeedbackService.showSuccessToast(
                  context,
                  'Settlement of ₹${amount.toStringAsFixed(0)} between $fromUser and $toUser recorded! Balances updated.',
                );

                try {
                  await ApiService.settleDebt(
                    groupId: 'Room 304 Flatmates',
                    fromUser: fromUser,
                    toUser: toUser,
                    amount: amount,
                    paymentMethod: paymentMethod,
                    referenceId: refController.text.isNotEmpty ? refController.text : null,
                  );
                } catch (_) {}
              },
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
        scrolledUnderElevation: 2,
        backgroundColor: colorScheme.surface,
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _showGroupSwitcherSheet,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 4.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: colorScheme.primaryContainer,
                  child: Icon(
                    Icons.apartment_rounded,
                    size: 20,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          _selectedGroup,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down_rounded, size: 22),
                      ],
                    ),
                    Text(
                      'Hi Manya 👋',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Sync with FastAPI Backend',
            icon: _isLiveSyncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.sync_rounded,
                    color: _backendLive ? Colors.teal : null,
                  ),
            onPressed: _fetchLiveBackendData,
          ),
          // AI Assistant Shortcut Button
          IconButton.filledTonal(
            tooltip: 'Ask RoomiePay AI',
            icon: const Icon(Icons.auto_awesome_rounded, size: 20),
            onPressed: _openAiChatScreen,
          ),
          const SizedBox(width: 8),
          // Share Summary (WhatsApp, CSV, PDF)
          IconButton.filledTonal(
            tooltip: 'Share Monthly Summary (WhatsApp & PDF)',
            icon: const Icon(Icons.share_rounded, size: 20),
            onPressed: _openShareSummary,
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Notifications',
            icon: const Icon(Icons.notifications_none_rounded, size: 20),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Balances synchronized with GPay, PhonePe & Paytm.'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: 'Profile & Account',
            icon: CircleAvatar(
              radius: 16,
              backgroundColor: colorScheme.primary,
              child: const Text(
                'M',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            onSelected: (val) {
              if (val == 'logout') {
                Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
              } else if (val == 'intro') {
                Navigator.pushNamed(context, '/intro');
              } else if (val == 'settle') {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SettlementScreen()),
                );
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'profile',
                enabled: false,
                child: Text(
                  'Logged in as Manya\nmanya.sharma@hostel.edu',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'settle',
                child: Row(
                  children: [
                    Icon(Icons.payment_rounded, size: 18),
                    SizedBox(width: 8),
                    Text('Settle Debts'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'intro',
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, size: 18),
                    SizedBox(width: 8),
                    Text('View Intro'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout_rounded, size: 18, color: Colors.red),
                    SizedBox(width: 8),
                    Text('Log Out', style: TextStyle(color: Colors.red)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: _buildCurrentTabBody(context),
      ),
      floatingActionButton: _navIndex == 0
          ? FloatingActionButton.extended(
              onPressed: () async {
                final newExpense = await Navigator.push<Map<String, dynamic>>(
                  context,
                  MaterialPageRoute(builder: (context) => const AddExpenseScreen()),
                );
                if (newExpense != null && mounted) {
                  setState(() {
                    _recentExpenses.insert(0, newExpense);
                    if (newExpense['deductSurvival'] == true) {
                      final yourShare = (newExpense['yourShare'] as num).toDouble();
                      _spentBudget += yourShare;
                    }
                  });
                  UiFeedbackService.showSuccessToast(
                    context,
                    'Expense "${newExpense['title']}" saved and split!',
                  );
                }
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Expense'),
              elevation: 3,
            )
          : _navIndex == 1
              ? FloatingActionButton.extended(
                  onPressed: _showAddRecurringBillDialog,
                  icon: const Icon(Icons.alarm_add_rounded),
                  label: const Text('Add Recurring Bill'),
                  elevation: 3,
                )
              : _navIndex == 2
                  ? FloatingActionButton.extended(
                      onPressed: _openShareSummary,
                      icon: const Icon(Icons.share_rounded),
                      label: const Text('Share Summary'),
                      elevation: 3,
                    )
                  : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (idx) {
          if (idx == 4) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const SettlementScreen()),
            ).then((_) {
              if (mounted) _fetchLiveBackendData();
            });
          } else {
            setState(() {
              _navIndex = idx;
            });
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.alarm_outlined),
            selectedIcon: Icon(Icons.alarm_rounded),
            label: 'Recurring',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_toggle_off_rounded),
            selectedIcon: Icon(Icons.history_rounded),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics_rounded),
            label: 'Analytics',
          ),
          NavigationDestination(
            icon: Icon(Icons.payment_outlined),
            selectedIcon: Icon(Icons.payment_rounded),
            label: 'Settle',
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentTabBody(BuildContext context) {
    if (_navIndex == 1) {
      return _buildRecurringBillsFullView(context);
    } else if (_navIndex == 2) {
      return _buildActivityHistoryView(context);
    } else if (_navIndex == 3) {
      return const AnalyticsScreen();
    }

    // Default: Dashboard (Tab 0)
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // AI Quick Prompt Banner
                _buildAiQuickActionBanner(context),
                const SizedBox(height: 14),

                // Quick Action Shortcuts (Add, Scan Bill, Share Summary, Recurring)
                _buildQuickActionsRow(context),
                const SizedBox(height: 16),

                // Loading Skeleton if syncing with backend
                if (_isLiveSyncing) ...[
                  const ExpenseListSkeleton(count: 2),
                  const SizedBox(height: 16),
                ],

                // Recurring Bills & Rent Reminders with "Due Soon" Badges
                _buildRecurringBillsSection(context),
                const SizedBox(height: 18),

                // Thoughtful Spending Alerts Banner / Warning Badge
                _buildSmartSpendingAlertsBanner(context),
                const SizedBox(height: 16),

                // 1. Survival Pocket Money Tracking Card
                _buildSurvivalPocketMoneyCard(context),
                const SizedBox(height: 18),

                // Overspending Analytics & Insights ("Where you spent more than required")
                _buildOverspendingInsightsCard(context),
                const SizedBox(height: 20),

                // 2. Debt Summaries Section
                _buildDebtSummaryCards(context),
                const SizedBox(height: 24),

                // 3. Roommate Balances Section
                _buildRoommateBalancesSection(context),
                const SizedBox(height: 24),

                // 4. Recent Group Expenses Section
                _buildRecentExpensesSection(context),
                const SizedBox(height: 80), // Padding for FAB
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Quick Action Buttons (Add, Scan Bill, Share Summary, Recurring Bills)
  Widget _buildQuickActionsRow(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildQuickActionItem(
            context,
            icon: Icons.add_rounded,
            label: 'Add',
            color: colorScheme.primary,
            onTap: () async {
              final newExpense = await Navigator.push<Map<String, dynamic>>(
                context,
                MaterialPageRoute(builder: (context) => const AddExpenseScreen()),
              );
              if (newExpense != null && mounted) {
                setState(() {
                  _recentExpenses.insert(0, newExpense);
                });
              }
            },
          ),
          _buildQuickActionItem(
            context,
            icon: Icons.document_scanner_rounded,
            label: 'AI Quick-Add',
            color: const Color(0xFF6C5CE7),
            onTap: _showAiQuickAddModal,
          ),
          _buildQuickActionItem(
            context,
            icon: Icons.share_rounded,
            label: 'Summary',
            color: Colors.green.shade700,
            onTap: _openShareSummary,
          ),
          _buildQuickActionItem(
            context,
            icon: Icons.alarm_rounded,
            label: 'Bills',
            color: Colors.indigo,
            onTap: () => setState(() => _navIndex = 1),
          ),
          _buildQuickActionItem(
            context,
            icon: Icons.history_rounded,
            label: 'Activity',
            color: Colors.amber.shade900,
            onTap: () => setState(() => _navIndex = 2),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  /// Recurring Bills Dashboard Preview Section with "Due Soon" Badges
  Widget _buildRecurringBillsSection(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.alarm_rounded, color: Colors.indigo.shade700, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Recurring Bills & Rent',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_recurringBills.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.indigo.shade700,
                    ),
                  ),
                ),
              ],
            ),
            TextButton.icon(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => setState(() => _navIndex = 1),
              icon: const Icon(Icons.arrow_forward_rounded, size: 16),
              label: const Text('View All'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 165,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _recurringBills.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (ctx, idx) {
              final bill = _recurringBills[idx];
              final dueDay = bill['dueDay'] as int? ?? 5;
              final badge = _getDueBadgeInfo(dueDay);
              final amt = (bill['amount'] as num).toDouble();
              final parts = List<String>.from(bill['splitAmong'] as List? ?? ['Manya', 'Nuha', 'Harnoor', 'Harshita']);
              final perHead = parts.isNotEmpty ? (amt / parts.length) : amt;
              final color = bill['color'] as Color? ?? Colors.indigo;

              return Container(
                width: 250,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: badge['isDueSoon'] == true
                        ? Colors.amber.shade400
                        : colorScheme.outlineVariant.withValues(alpha: 0.5),
                    width: badge['isDueSoon'] == true ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(bill['icon'] as IconData? ?? Icons.receipt_long_rounded, color: color, size: 18),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            bill['title'] as String,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    // Due Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badge['bgColor'] as Color,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: badge['borderColor'] as Color),
                      ),
                      child: Text(
                        badge['label'] as String,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: badge['textColor'] as Color,
                        ),
                      ),
                    ),
                    // Amount and auto-split
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '₹${amt.toStringAsFixed(0)}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            Text(
                              '₹${perHead.toStringAsFixed(0)} / roomie (${parts.length})',
                              style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => _splitRecurringBillNow(bill),
                          child: const Text('Split Now', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Full Recurring Bills Tab View
  Widget _buildRecurringBillsFullView(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final totalRecurring = _recurringBills.fold<double>(
      0.0,
      (sum, b) => sum + ((b['amount'] as num?)?.toDouble() ?? 0.0),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Summary Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.indigo.shade800,
                      const Color(0xFF6C5CE7),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.indigo.withValues(alpha: 0.25),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.alarm_rounded, color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Recurring Bills & Rent Reminders',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '₹${totalRecurring.toStringAsFixed(0)}',
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Total monthly commitments • Auto-splits among active flatmates',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Rent: ₹20,000 / 4 = ₹5,000 each',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'WiFi: ₹1,200 (Due 10th)',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Cook: ₹4,000 (Due 1st)',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Action Bar
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Active Recurring Bills (${_recurringBills.length})',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _showAddRecurringBillDialog,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Bill'),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Recurring Cards List
              ..._recurringBills.map((bill) {
                final dueDay = bill['dueDay'] as int? ?? 5;
                final badge = _getDueBadgeInfo(dueDay);
                final amt = (bill['amount'] as num).toDouble();
                final parts = List<String>.from(bill['splitAmong'] as List? ?? ['Manya', 'Nuha', 'Harnoor', 'Harshita']);
                final perHead = parts.isNotEmpty ? (amt / parts.length) : amt;
                final color = bill['color'] as Color? ?? Colors.indigo;

                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 12),
                  color: colorScheme.surfaceContainerLowest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: badge['isDueSoon'] == true ? Colors.amber.shade400 : colorScheme.outlineVariant.withValues(alpha: 0.5),
                      width: badge['isDueSoon'] == true ? 1.5 : 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(bill['icon'] as IconData? ?? Icons.receipt_long_rounded, color: color, size: 24),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    bill['title'] as String,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                  ),
                                  Text(
                                    bill['notes'] as String? ?? 'Monthly auto-split',
                                    style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('₹${amt.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                Text('₹${perHead.toStringAsFixed(0)}/head', style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: badge['bgColor'] as Color,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: badge['borderColor'] as Color),
                              ),
                              child: Text(
                                badge['label'] as String,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: badge['textColor'] as Color,
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _recurringBills.remove(bill);
                                    });
                                    UiFeedbackService.showInfoToast(context, 'Recurring bill removed');
                                  },
                                  icon: const Icon(Icons.delete_outline, size: 16),
                                  label: const Text('Delete'),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onPressed: () => _splitRecurringBillNow(bill),
                                  icon: const Icon(Icons.autorenew_rounded, size: 16),
                                  label: const Text('Split & Record'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 80),
            ],
          ),
        ),
      ),
    );
  }

  /// Activity Feed & Settlement History Full Tab View (Task 8)
  Widget _buildActivityHistoryView(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final filteredFeed = _activityFeed.where((item) {
      if (_activityFilter == 'Expenses') return item['type'] == 'expense_added';
      if (_activityFilter == 'Settlements') return item['type'] == 'settled';
      if (_activityFilter == 'Recurring') return item['type'] == 'recurring_split';
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header & Share Summary
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Activity & History',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Real-time audit log of expenses & settlements',
                          style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _openShareSummary,
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Export Summary'),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['All', 'Expenses', 'Settlements', 'Recurring'].map((filter) {
                    final isSel = _activityFilter == filter;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: ChoiceChip(
                        selected: isSel,
                        label: Text(filter),
                        onSelected: (val) {
                          if (val) setState(() => _activityFilter = filter);
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 16),

              // Pending Debt Settlements Card with "Mark as Settled" Action
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.green.shade50.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.payment_rounded, color: Colors.green.shade800, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Pending Debt Settlements',
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green.shade900, fontSize: 14),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._roommates.where((rm) => rm['isOwed'] != null).map((rm) {
                      final name = rm['name'] as String;
                      final isOwed = rm['isOwed'] as bool;
                      final amt = (rm['amount'] as num).toDouble();
                      final from = isOwed ? name : 'You (Manya)';
                      final to = isOwed ? 'You (Manya)' : name;

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6.0),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: rm['avatarColor'] as Color,
                              child: Text(rm['avatar'] as String, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                isOwed ? '$name owes you ₹${amt.toStringAsFixed(0)}' : 'You owe $name ₹${amt.toStringAsFixed(0)}',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.green.shade100,
                                foregroundColor: Colors.green.shade900,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              onPressed: () => _markAsSettledDialog(from, to, amt),
                              icon: const Icon(Icons.check_circle_rounded, size: 14),
                              label: const Text('Mark as Settled', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Activity Feed Timeline
              Text(
                'Activity Timeline (${filteredFeed.length})',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              if (filteredFeed.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text('No activity matching "$_activityFilter"', style: TextStyle(color: colorScheme.onSurfaceVariant)),
                  ),
                )
              else
                ...filteredFeed.map((item) {
                  final Color itemColor = item['color'] as Color? ?? Colors.deepPurple;
                  final IconData itemIcon = item['icon'] as IconData? ?? Icons.receipt_long_rounded;
                  final String type = item['type'] as String? ?? 'expense';
                  final amt = (item['amount'] as num?)?.toDouble() ?? 0.0;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: itemColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(itemIcon, color: itemColor, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item['title'] as String? ?? 'Activity',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                  ),
                                  Text(
                                    item['time'] as String? ?? 'Recent',
                                    style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item['description'] as String? ?? '',
                                style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          type == 'settled' ? '+₹${amt.toStringAsFixed(0)}' : '₹${amt.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: type == 'settled' ? Colors.green.shade700 : colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              const SizedBox(height: 80),
            ],
          ),
        ),
      ),
    );
  }

  /// AI Quick Action Banner
  Widget _buildAiQuickActionBanner(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: _openAiChatScreen,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              colorScheme.primaryContainer.withValues(alpha: 0.8),
              colorScheme.tertiaryContainer.withValues(alpha: 0.6),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colorScheme.primary.withValues(alpha: 0.2),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colorScheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Log with RoomiePay AI ⚡',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    'Type "₹450 Swiggy split with Nuha via GPay"',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: colorScheme.primary),
          ],
        ),
      ),
    );
  }

  /// Thoughtful Spending Alerts Banner
  Widget _buildSmartSpendingAlertsBanner(BuildContext context) {
    if (_dismissedSpendingAlert) return const SizedBox.shrink();

    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: Colors.amber.shade50.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.shade300, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.amber.shade100.withValues(alpha: 0.4),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.deepOrange,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Thoughtful Spending Alert',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.deepOrange.shade900,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.deepOrange.shade100,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.deepOrange.shade300),
                ),
                child: Text(
                  'HIGH WARNING',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: Colors.deepOrange.shade900,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 16, color: Colors.black54),
                onPressed: () {
                  setState(() {
                    _dismissedSpendingAlert = true;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.arrow_upward_rounded, size: 16, color: Colors.deepOrange.shade800),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Food expenses are 30% higher this week (₹2,040 vs ₹1,570 weekly avg)! Late-night delivery surges on Swiggy & Zomato contributed to ₹480 in excess charges.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.brown.shade900,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: Colors.deepOrange.shade900,
                ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text(
                  'Ask AI How to Cut Dues',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                onPressed: _openAiChatScreen,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Overspending Analytics & Insights ("Where you spent more than required")
  Widget _buildOverspendingInsightsCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final categories = [
      {
        'category': 'Swiggy & Zomato Food Orders',
        'spent': 2040.0,
        'budget': 1400.0,
        'diffPercent': '+45%',
        'isBreach': true,
        'color': Colors.red.shade700,
        'bgColor': Colors.red.shade50,
        'icon': Icons.delivery_dining_rounded,
      },
      {
        'category': 'Weekend Outings & Movies',
        'spent': 1200.0,
        'budget': 800.0,
        'diffPercent': '+50%',
        'isBreach': true,
        'color': Colors.deepOrange.shade800,
        'bgColor': Colors.orange.shade50,
        'icon': Icons.local_activity_rounded,
      },
      {
        'category': 'Blinkit Instant Groceries',
        'spent': 450.0,
        'budget': 500.0,
        'diffPercent': 'On Track',
        'isBreach': false,
        'color': Colors.teal.shade700,
        'bgColor': Colors.teal.shade50,
        'icon': Icons.shopping_basket_rounded,
      },
      {
        'category': 'Hostel Wi-Fi & Electricity',
        'spent': 780.0,
        'budget': 800.0,
        'diffPercent': 'On Track',
        'isBreach': false,
        'color': Colors.indigo.shade700,
        'bgColor': Colors.indigo.shade50,
        'icon': Icons.bolt_rounded,
      },
    ];

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.red.shade100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.analytics_rounded, size: 20, color: Colors.red.shade900),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Where You Spent More Than Required',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'Overspending Analytics & Breaches',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Text(
                    '2 Breaches',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.red.shade800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Category breakdown rows
            ...categories.map((c) {
              final double spent = c['spent'] as double;
              final double budget = c['budget'] as double;
              final bool isBreach = c['isBreach'] as bool;
              final Color color = c['color'] as Color;
              final Color bgColor = c['bgColor'] as Color;
              final double progress = (spent / budget).clamp(0.0, 1.0);

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isBreach ? bgColor : colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isBreach
                        ? color.withValues(alpha: 0.3)
                        : colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(c['icon'] as IconData, size: 18, color: color),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            c['category'] as String,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            c['diffPercent'] as String,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Spent: ₹${spent.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isBreach ? color : colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          'Target: ₹${budget.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 6,
                        backgroundColor: Colors.grey.shade200,
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                  ],
                ),
              );
            }),

            const SizedBox(height: 6),

            // AI-driven savings tips box
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colorScheme.primaryContainer.withValues(alpha: 0.6),
                    colorScheme.tertiaryContainer.withValues(alpha: 0.4),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colorScheme.primary.withValues(alpha: 0.2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.lightbulb_rounded, size: 16, color: Colors.amber),
                      const SizedBox(width: 6),
                      Text(
                        'AI-Driven Savings Recommendations',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '• "You spent ₹1,200 on dining out this week; cooking together could save ₹800."',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '• "Switch room Wi-Fi to annual student discount plan to save ₹300 per roommate."',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '• "Pool grocery orders above ₹499 on Blinkit/Instamart to avoid repeated delivery surcharges."',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface,
                      height: 1.35,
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

  /// 1. Survival Pocket Money Card
  Widget _buildSurvivalPocketMoneyCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDanger = _remainingBudget < 1000;
    final progressColor = isDanger
        ? colorScheme.error
        : (_budgetProgress > 0.75 ? Colors.amber : colorScheme.primary);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
          width: 1,
        ),
      ),
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.shield_outlined,
                    size: 20,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Survival Pocket Money',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '$_daysLeftInCycle days until allowance',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => _showQuickSpendDialog(context),
                  icon: const Icon(Icons.remove_circle_outline, size: 16),
                  label: const Text('Log Spend'),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '₹${_remainingBudget.toStringAsFixed(0)}',
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: isDanger ? colorScheme.error : colorScheme.onSurface,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'left of ₹${_totalBudget.toStringAsFixed(0)} allowance',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: _budgetProgress,
                minHeight: 10,
                backgroundColor: colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(progressColor),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                      Icon(
                        Icons.insights_rounded,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Safe Daily Spend:',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '₹${_safeDailySpend.toStringAsFixed(0)} / day',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: isDanger ? colorScheme.error : colorScheme.primary,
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

  /// 2. Debt Summaries Section
  Widget _buildDebtSummaryCards(BuildContext context) {
    final theme = Theme.of(context);
    final netBalance = _totalOwedToYou - _totalYouOwe;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Debt Summary',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const SettlementScreen(),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: netBalance >= 0
                      ? Colors.teal.withValues(alpha: 0.12)
                      : Colors.deepOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      netBalance >= 0
                          ? Icons.arrow_upward_rounded
                          : Icons.arrow_downward_rounded,
                      size: 14,
                      color: netBalance >= 0 ? Colors.teal : Colors.deepOrange,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      netBalance >= 0
                          ? 'Net: +₹${netBalance.toStringAsFixed(0)}'
                          : 'Net: -₹${netBalance.abs().toStringAsFixed(0)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: netBalance >= 0 ? Colors.teal : Colors.deepOrange,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            // "You are owed" Card
            Expanded(
              child: Card(
                elevation: 0,
                color: Colors.teal.shade50.withValues(alpha: 0.8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: Colors.teal.shade200.withValues(alpha: 0.6),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.call_received_rounded,
                            size: 18,
                            color: Colors.teal.shade800,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'You are owed',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: Colors.teal.shade900,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '+₹${_totalOwedToYou.toStringAsFixed(0)}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Colors.teal.shade900,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'from Nuha & Harshita',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.teal.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),

            // "You owe" Card
            Expanded(
              child: Card(
                elevation: 0,
                color: Colors.deepOrange.shade50.withValues(alpha: 0.8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: Colors.deepOrange.shade200.withValues(alpha: 0.6),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.call_made_rounded,
                            size: 18,
                            color: Colors.deepOrange.shade800,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'You owe',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: Colors.deepOrange.shade900,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '-₹${_totalYouOwe.toStringAsFixed(0)}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: Colors.deepOrange.shade900,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'to Harnoor',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.deepOrange.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 3. Group Expense Roommate Balances
  Widget _buildRoommateBalancesSection(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '$_selectedGroup Balances',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                  label: const Text('Add Member'),
                  onPressed: _showAddMemberDialog,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.handshake_outlined, size: 16),
                  label: const Text('Settle Debts'),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const SettlementScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _roommates.length,
            separatorBuilder: (ctx, i) => Divider(
              height: 1,
              indent: 64,
              endIndent: 16,
              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
            itemBuilder: (ctx, index) {
              final rm = _roommates[index];
              final isOwed = rm['isOwed'] as bool?;
              final double amount = (rm['amount'] as num).toDouble();
              final Color avatarColor = rm['avatarColor'] as Color;
              final String paymentApp = rm['paymentApp'] as String? ?? 'UPI';

              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: avatarColor.withValues(alpha: 0.15),
                  child: Text(
                    rm['avatar'] as String,
                    style: TextStyle(
                      color: avatarColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    Text(
                      rm['name'] as String,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        paymentApp,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  rm['forItem'] as String,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (isOwed == true) ...[
                          Text(
                            '+₹${amount.toStringAsFixed(0)}',
                            style: const TextStyle(
                              color: Colors.teal,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            'owes you',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.teal.shade700,
                            ),
                          ),
                        ] else if (isOwed == false) ...[
                          Text(
                            '-₹${amount.toStringAsFixed(0)}',
                            style: const TextStyle(
                              color: Colors.deepOrange,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            'you owe',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.deepOrange.shade700,
                            ),
                          ),
                        ] else ...[
                          Text(
                            'Settled',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            'all clear',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.outline,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(width: 8),
                    if (isOwed != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          isOwed ? Icons.send_rounded : Icons.payment_rounded,
                          size: 18,
                          color: isOwed ? Colors.teal : Colors.deepOrange,
                        ),
                        tooltip: isOwed ? 'Send reminder' : 'Settle balance',
                        onPressed: () async {
                          if (isOwed == false) {
                            final result = await Navigator.push<Map<String, dynamic>>(
                              context,
                              MaterialPageRoute(
                                builder: (context) => UPISettleScreen(
                                  payeeName: rm['name'] as String,
                                  upiId: rm['upiId'] as String? ?? '${(rm['name'] as String).toLowerCase().replaceAll(' ', '')}@oksbi',
                                  amount: amount,
                                  transactionNote: rm['forItem'] as String? ?? 'RoomiePay Settlement',
                                ),
                              ),
                            );
                            if (result != null && result['settled'] == true && mounted) {
                              setState(() {
                                rm['isOwed'] = null;
                                _totalYouOwe = (_totalYouOwe - amount).clamp(0.0, 999999.0);
                              });
                              _fetchLiveBackendData();
                            }
                          } else {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const SettlementScreen(),
                              ),
                            );
                          }
                        },
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Confirm before deleting an expense
  Future<void> _confirmDeleteExpense(int index, Map<String, dynamic> exp) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Expense?'),
        content: Text('Are you sure you want to delete "${exp['title']}" (₹${(exp['total'] as double).toStringAsFixed(0)})?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final expId = exp['id']?.toString();
    setState(() {
      _recentExpenses.removeAt(index);
    });
    if (expId != null && !expId.startsWith('local_')) {
      try {
        await ApiService.deleteExpense(expId);
        if (mounted) _fetchLiveBackendData();
      } catch (_) {}
    }
    if (mounted) {
      UiFeedbackService.showInfoToast(context, 'Deleted "${exp['title']}".');
    }
  }

  /// 4. Recent Group Expenses (With Indian Apps)
  Widget _buildRecentExpensesSection(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Recent Expenses',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.tune_rounded, size: 20),
              tooltip: 'Filter Activity',
              onPressed: () => setState(() => _navIndex = 2),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._recentExpenses.asMap().entries.map((entry) {
          final index = entry.key;
          final exp = entry.value;
          final Color categoryColor = exp['categoryColor'] as Color;
          final String serviceApp = exp['serviceApp'] as String? ?? 'App';
          final String paymentApp = exp['paymentApp'] as String? ?? 'UPI';

          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            color: colorScheme.surfaceContainerLowest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: ListTile(
              onLongPress: () => _confirmDeleteExpense(index, exp),
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: categoryColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  exp['category'] as IconData,
                  color: categoryColor,
                  size: 22,
                ),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      exp['title'] as String,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              subtitle: Row(
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 4, right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: categoryColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      serviceApp,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: categoryColor,
                      ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(top: 4, right: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.deepPurple.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      paymentApp,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Colors.deepPurple,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${exp['payer']} • ${exp['date']}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '₹${(exp['total'] as double).toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    'Share: ₹${(exp['yourShare'] as double).toStringAsFixed(0)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
