import 'package:flutter/material.dart';
import 'package:roomie_pay/screens/add_expense_screen.dart';
import 'package:roomie_pay/screens/ai_chat_screen.dart';
import 'package:roomie_pay/screens/settlement_screen.dart';
import '../services/api_service.dart';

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
        final data = await ApiService.fetchGroupExpenses('Room 304 Flatmates');
        final double? total = (data['total_expenses'] as num?)?.toDouble();
        final balances = (data['member_balances'] as Map<String, dynamic>?) ?? {};
        final youBal = (balances['You (Manya)'] as num?)?.toDouble();
        final liveExpenses = (data['expenses'] as List<dynamic>?) ?? [];

        if (!mounted) return;
        setState(() {
          _backendLive = true;
          if (total != null && total > 0) {
            _spentBudget = total;
          }
          if (youBal != null) {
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
                'title': title,
                'serviceApp': exp['category'] ?? 'General',
                'paymentApp': exp['payment_app'] ?? 'Google Pay',
                'payer': 'Paid by ${exp['paid_by'] ?? 'Roomie'}',
                'total': (exp['amount'] as num?)?.toDouble() ?? 0.0,
                'yourShare': ((exp['amount'] as num?)?.toDouble() ?? 0.0) / 4,
                'date': 'Today (Live)',
                'category': Icons.receipt_long_rounded,
                'categoryColor': Colors.deepPurple,
              });
            }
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
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isNotEmpty) {
                setState(() {
                  _groups.add({
                    'name': name,
                    'icon': Icons.groups_rounded,
                    'color': Colors.purple,
                    'memberCount': 4,
                  });
                  _selectedGroup = name;
                });
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Switched to new group "$name"!'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Create & Switch'),
          ),
        ],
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
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                        label: const Text('Add Friend'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showAddMemberDialog();
                        },
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New Group'),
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
        child: SingleChildScrollView(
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
                    const SizedBox(height: 16),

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
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final newExpense = await Navigator.push<Map<String, dynamic>>(
            context,
            MaterialPageRoute(
              builder: (context) => const AddExpenseScreen(),
            ),
          );
          if (newExpense != null) {
            setState(() {
              _recentExpenses.insert(0, newExpense);
              if (newExpense['deductSurvival'] == true) {
                final yourShare = (newExpense['yourShare'] as num).toDouble();
                _spentBudget += yourShare;
              }
            });
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Expense "${newExpense['title']}" saved and split!'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          }
        },
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Expense'),
        elevation: 3,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (idx) async {
          setState(() {
            _navIndex = idx;
          });
          if (idx == 1) {
            final newExpense = await Navigator.push<Map<String, dynamic>>(
              context,
              MaterialPageRoute(
                builder: (context) => const AddExpenseScreen(),
              ),
            );
            if (newExpense != null && mounted) {
              setState(() {
                _recentExpenses.insert(0, newExpense);
                if (newExpense['deductSurvival'] == true) {
                  final yourShare = (newExpense['yourShare'] as num).toDouble();
                  _spentBudget += yourShare;
                }
              });
            }
            if (mounted) setState(() => _navIndex = 0);
          } else if (idx == 2) {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const SettlementScreen(),
              ),
            );
            if (mounted) setState(() => _navIndex = 0);
          } else if (idx == 3) {
            _openAiChatScreen();
            if (mounted) setState(() => _navIndex = 0);
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'Expenses',
          ),
          NavigationDestination(
            icon: Icon(Icons.group_outlined),
            selectedIcon: Icon(Icons.group_rounded),
            label: 'Roomies',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome_rounded),
            label: 'AI Chat',
          ),
        ],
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
              );
            },
          ),
        ),
      ],
    );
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
              onPressed: () {},
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._recentExpenses.map((exp) {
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
