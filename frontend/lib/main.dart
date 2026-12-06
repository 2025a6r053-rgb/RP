import 'package:flutter/material.dart';
import 'screens/intro_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/add_expense_screen.dart';
import 'screens/settlement_screen.dart';
import 'screens/ai_chat_screen.dart';
import 'screens/upi_settle_screen.dart';
import 'screens/analytics_screen.dart';
import 'models/group_models.dart';
import 'services/api_service.dart';
import 'services/ui_feedback_service.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.restoreSession();
  runApp(const RoomiePayApp());
}

class RoomiePayApp extends StatefulWidget {
  final Widget? home;
  const RoomiePayApp({super.key, this.home});

  @override
  State<RoomiePayApp> createState() => _RoomiePayAppState();
}

class _RoomiePayAppState extends State<RoomiePayApp> {
  @override
  void initState() {
    super.initState();
    ApiService.onUnauthorized = () {
      final ctx = rootNavigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        UiFeedbackService.showErrorToast(ctx, 'Session expired. Please sign in again.');
        rootNavigatorKey.currentState?.pushNamedAndRemoveUntil('/login', (r) => false);
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'RoomiePay',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6C5CE7),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: widget.home ?? const IntroScreen(),
      routes: {
        '/intro': (context) => const IntroScreen(),
        '/login': (context) => const LoginScreen(),
        '/home': (context) => const HomeScreen(),
        '/add-expense': (context) => const AddExpenseScreen(),
        '/settlement': (context) => const SettlementScreen(),
        '/ai-chat': (context) => const AiChatScreen(),
        '/analytics': (context) => const AnalyticsScreen(),
      },
    );
  }
}

// Alias for backwards compatibility and tests
typedef MyApp = RoomiePayApp;

class SimpleHomeScreen extends StatefulWidget {
  const SimpleHomeScreen({super.key});

  @override
  State<SimpleHomeScreen> createState() => _SimpleHomeScreenState();
}

class _SimpleHomeScreenState extends State<SimpleHomeScreen> {
  final List<Group> groups = [
    Group(
      id: '1',
      name: 'Hostel Room 302',
      category: 'Hostel',
      members: ['Manya', 'Nuha', 'Harnoor', 'Harshita'],
      totalExpense: 2490.0,
    ),
    Group(
      id: '2',
      name: 'Movie Date Crew',
      category: 'Outing',
      members: ['Manya', 'Nuha'],
      totalExpense: 1200.0,
    ),
    Group(
      id: '3',
      name: 'Goa Trip 2026',
      category: 'Trip',
      members: ['Manya', 'Harnoor', 'Harshita'],
      totalExpense: 8500.0,
    ),
  ];

  late Group selectedGroup;
  bool _isLoadingLive = false;
  String _backendStatus = 'FastAPI: Checking...';
  bool _isBackendConnected = false;
  double _youReceive = 420.0;
  double _youOwe = 150.0;

  @override
  void initState() {
    super.initState();
    selectedGroup = groups[0];
    _fetchLiveGroupData();
  }

  Future<void> _fetchLiveGroupData() async {
    setState(() {
      _isLoadingLive = true;
    });

    try {
      final health = await ApiService.checkHealth();
      final bool connected = health['status'] == 'healthy' || health['status'] == 'degraded';

      if (connected) {
        final data = await ApiService.fetchGroupExpenses('Room 304 Flatmates');
        final double? total = (data['total_expenses'] as num?)?.toDouble();
        final balances = (data['member_balances'] as Map<String, dynamic>?) ?? {};
        final youBal = (balances['You (Manya)'] as num?)?.toDouble();

        if (!mounted) return;
        setState(() {
          _isBackendConnected = true;
          _backendStatus = 'FastAPI Server: Live Connected (${ApiService.baseUrl})';
          if (total != null) {
            selectedGroup = Group(
              id: selectedGroup.id,
              name: selectedGroup.name,
              category: selectedGroup.category,
              members: selectedGroup.members,
              totalExpense: total,
            );
          }
          if (youBal != null) {
            if (youBal > 0) {
              _youReceive = youBal;
            } else if (youBal < 0) {
              _youOwe = -youBal;
            }
          }
        });
      } else {
        if (!mounted) return;
        setState(() {
          _isBackendConnected = false;
          _backendStatus = 'FastAPI Server: Offline (Local Mode)';
        });
      }
    } catch (e) {
      debugPrint('[SimpleHomeScreen] Live fetch fallback: $e');
      if (!mounted) return;
      setState(() {
        _isBackendConnected = false;
        _backendStatus = 'FastAPI Server: Offline (Local Mode)';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingLive = false;
        });
      }
    }
  }

  void _showCreateGroupDialog() {
    final TextEditingController groupNameController = TextEditingController();
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('create new group'),
          content: TextField(
            controller: groupNameController,
            decoration: const InputDecoration(
              hintText: 'e.g. coffee hangout, picnic...',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (groupNameController.text.trim().isNotEmpty) {
                  setState(() {
                    final newGroup = Group(
                      id: DateTime.now().toString(),
                      name: groupNameController.text.trim(),
                      category: 'Outing',
                      members: ['Manya', 'Nuha'],
                      totalExpense: 0.0,
                    );
                    groups.add(newGroup);
                    selectedGroup = newGroup;
                  });
                  Navigator.pop(context);
                }
              },
              child: const Text('create'),
            ),
          ],
        );
      },
    );
  }

  void _showAddMemberDialog() {
    final TextEditingController nameController = TextEditingController();
    final TextEditingController phoneController = TextEditingController();
    final TextEditingController upiController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.deepPurple.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.person_add_alt_1_rounded, color: Colors.deepPurple, size: 22),
              ),
              const SizedBox(width: 10),
              const Text('Add Member / Friend', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add a new roommate to "${selectedGroup.name}":',
                    style: const TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: 'Friend Name',
                      hintText: 'e.g. Pooja, Aman',
                      prefixIcon: const Icon(Icons.person_outline),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Please enter friend name' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Phone Number',
                      hintText: 'e.g. +91 98765 43210',
                      prefixIcon: const Icon(Icons.phone_outlined),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: upiController,
                    decoration: InputDecoration(
                      labelText: 'UPI ID',
                      hintText: 'e.g. pooja@oksbi',
                      prefixIcon: const Icon(Icons.alternate_email_rounded),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.deepPurple),
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  final newName = nameController.text.trim();
                  setState(() {
                    if (!selectedGroup.members.contains(newName)) {
                      selectedGroup.members.add(newName);
                    }
                  });
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Added $newName to ${selectedGroup.name}!'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: const Text('Add Member'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        backgroundColor: Colors.deepPurple,
        title: DropdownButton<Group>(
          value: selectedGroup,
          dropdownColor: Colors.deepPurple,
          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
          icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white),
          underline: const SizedBox(),
          onChanged: (Group? newGroup) {
            if (newGroup != null) {
              setState(() {
                selectedGroup = newGroup;
              });
            }
          },
          items: groups.map((Group group) {
            return DropdownMenuItem<Group>(
              value: group,
              child: Text(group.name),
            );
          }).toList(),
        ),
        actions: [
          IconButton(
            tooltip: 'Sync with Backend Server',
            icon: _isLoadingLive
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.sync_rounded, color: Colors.white),
            onPressed: _fetchLiveGroupData,
          ),
          IconButton(
            tooltip: 'Add Member / Friend',
            icon: const Icon(Icons.person_add_alt_1_rounded, color: Colors.white),
            onPressed: _showAddMemberDialog,
          ),
          IconButton(
            tooltip: 'Create Group',
            icon: const Icon(Icons.add_circle_outline, color: Colors.white),
            onPressed: _showCreateGroupDialog,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchLiveGroupData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Live backend status badge
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _isBackendConnected ? Colors.green.shade50 : Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _isBackendConnected ? Colors.green.shade300 : Colors.amber.shade300,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 8,
                      color: _isBackendConnected ? Colors.green : Colors.amber.shade800,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _backendStatus,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _isBackendConnected ? Colors.green.shade900 : Colors.amber.shade900,
                      ),
                    ),
                  ],
                ),
              ),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                color: Colors.deepPurple.shade700,
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${selectedGroup.name} total',
                        style: const TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '₹${selectedGroup.totalExpense.toStringAsFixed(0)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Divider(color: Colors.white24),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'you receive: ₹${_youReceive.toStringAsFixed(0)}',
                            style: const TextStyle(
                              color: Colors.greenAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          InkWell(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => UPISettleScreen(
                                    payeeName: 'Nuha',
                                    upiId: 'nuha@okicici',
                                    amount: _youOwe,
                                  ),
                                ),
                              );
                            },
                            child: Text(
                              'you owe: ₹${_youOwe.toStringAsFixed(0)} (settle)',
                              style: const TextStyle(
                                color: Colors.orangeAccent,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'group members',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                  label: const Text('Add Member / Friend'),
                  onPressed: _showAddMemberDialog,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8.0,
              runSpacing: 8.0,
              children: [
                ...selectedGroup.members.map((member) {
                  return Chip(
                    avatar: CircleAvatar(
                      backgroundColor: Colors.deepPurple.shade100,
                      child: Text(member[0], style: const TextStyle(fontSize: 12, color: Colors.deepPurple)),
                    ),
                    label: Text(member),
                    backgroundColor: Colors.white,
                  );
                }),
                ActionChip(
                  avatar: const Icon(Icons.person_add_alt_1_rounded, size: 16, color: Colors.deepPurple),
                  label: const Text('Add Member'),
                  backgroundColor: Colors.deepPurple.shade50,
                  onPressed: _showAddMemberDialog,
                ),
              ],
            ),
            const SizedBox(height: 20),

            const Text(
              'recent expenses',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: const ListTile(
                leading: CircleAvatar(
                  backgroundColor: Color(0xFFEDE7F6),
                  child: Icon(Icons.fastfood, color: Colors.deepPurple),
                ),
                title: Text('swiggy dinner order', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('paid by Manya via GPay'),
                trailing: Text('₹450', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: const ListTile(
                leading: CircleAvatar(
                  backgroundColor: Color(0xFFEDE7F6),
                  child: Icon(Icons.local_activity, color: Colors.deepPurple),
                ),
                title: Text('pvr movie tickets', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('paid by Nuha via Paytm'),
                trailing: Text('₹800', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Colors.deepPurple,
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const AiChatScreen()),
          );
        },
        icon: const Icon(Icons.auto_awesome, color: Colors.white),
        label: const Text('AI Assistant', style: TextStyle(color: Colors.white)),
      ),
    );
  }
}