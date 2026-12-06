import 'package:flutter/material.dart';
import 'package:roomie_pay/screens/upi_settle_screen.dart';
import '../services/export_service.dart';
import '../services/api_service.dart';

class SettlementScreen extends StatefulWidget {
  const SettlementScreen({super.key});

  @override
  State<SettlementScreen> createState() => _SettlementScreenState();
}

class _SettlementScreenState extends State<SettlementScreen> {
  // Calculated net debts across the flat in Rupees
  final List<Map<String, dynamic>> _settlementTransactions = [
    {
      'id': 'tx_1',
      'from': 'You (Manya)',
      'to': 'Harnoor',
      'toUpi': 'harnoor.kaur@okhdfcbank',
      'amount': 480.0,
      'isYouPayer': true,
      'status': 'Pending',
      'reason': 'Hostel electricity bill & snacks',
      'toAvatar': 'H',
      'toColor': Colors.indigo,
    },
    {
      'id': 'tx_2',
      'from': 'Nuha',
      'to': 'You (Manya)',
      'toUpi': 'manya.sharma@oksbi',
      'amount': 850.0,
      'isYouPayer': false,
      'status': 'Pending',
      'reason': 'Room Wi-Fi & Swiggy dinner split',
      'toAvatar': 'N',
      'toColor': Colors.teal,
    },
    {
      'id': 'tx_3',
      'from': 'Harshita',
      'to': 'You (Manya)',
      'toUpi': 'manya.sharma@oksbi',
      'amount': 800.0,
      'isYouPayer': false,
      'status': 'Pending',
      'reason': 'Blinkit grocery run & kitchen supplies',
      'toAvatar': 'H',
      'toColor': Colors.purple,
    },
  ];

  final List<Map<String, dynamic>> _settledHistory = [
    {
      'party': 'Harnoor',
      'amount': 350.0,
      'date': 'Oct 12, 2026',
      'method': 'UPI (Google Pay)',
      'note': 'Water can refilling & milk',
    },
    {
      'party': 'Harshita',
      'amount': 240.0,
      'date': 'Oct 09, 2026',
      'method': 'UPI (PhonePe)',
      'note': 'Late night Maggi & coffee',
    },
  ];

  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _refreshBalancesFromBackend();
  }

  Future<void> _refreshBalancesFromBackend() async {
    setState(() => _isRefreshing = true);
    try {
      await ApiService.ensureDemoSession();
      final res = await ApiService.fetchRoomBalances('Room 304 Flatmates');
      final debts = (res['simplified_debts'] as List<dynamic>?) ?? [];
      if (mounted && debts.isNotEmpty) {
        setState(() {
          _settlementTransactions.clear();
          int i = 1;
          for (final d in debts) {
            final from = d['from_user']?.toString() ?? 'Roomie';
            final to = d['to_user']?.toString() ?? 'You (Manya)';
            final amt = (d['amount'] as num?)?.toDouble() ?? 0.0;
            final isYou = from.toLowerCase().contains('manya') || from.toLowerCase().contains('you');
            _settlementTransactions.add({
              'id': 'tx_live_${i++}',
              'from': from,
              'to': to,
              'toUpi': d['to_upi']?.toString() ?? '${to.toLowerCase().replaceAll(' ', '')}@oksbi',
              'amount': amt,
              'isYouPayer': isYou,
              'status': 'Pending',
              'reason': 'Simplified room balance',
              'toAvatar': (isYou ? to : from)[0].toUpperCase(),
              'toColor': isYou ? Colors.indigo : Colors.teal,
            });
          }
        });
      }
    } catch (_) {
      // Keep default local balances when offline
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  void _markAsSettled(String payeeName, double amount, {bool alreadyVerified = false}) {
    setState(() {
      _settlementTransactions.removeWhere(
        (tx) => tx['to'] == payeeName && (tx['amount'] as num) == amount,
      );
      _settledHistory.insert(0, {
        'party': payeeName,
        'amount': amount,
        'date': 'Just now',
        'method': alreadyVerified ? 'Razorpay UPI (Verified)' : 'UPI Direct',
        'note': alreadyVerified ? 'Verified via Payment Gateway' : 'Manually marked settled',
      });
    });

    if (!alreadyVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Settlement with $payeeName recorded successfully!'),
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Sync manual mark-paid with backend asynchronously
      ApiService.settleDebt(
        groupId: 'Room 304 Flatmates',
        fromUser: 'You (Manya)',
        toUser: payeeName,
        amount: amount,
        paymentMethod: 'UPI Direct',
        notes: 'Settled via RoomiePay',
      ).then((_) => _refreshBalancesFromBackend()).catchError((_) {});
    } else {
      _refreshBalancesFromBackend();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final yourPayableDebts =
        _settlementTransactions.where((tx) => tx['isYouPayer'] == true).toList();
    final yourReceivableDebts = _settlementTransactions
        .where((tx) => tx['to'] == 'You (Manya)' && tx['isYouPayer'] == false)
        .toList();

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text(
          'Debt Settlements',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Share Summary (WhatsApp & PDF)',
            onPressed: () {
              ExportService.showSummaryModal(
                context: context,
                groupName: 'Room 304 Flatmates',
                totalExpense: 4200.0,
                expenses: [],
                debts: _settlementTransactions,
                balances: {
                  'You (Manya)': 1170.0,
                  'Nuha': -850.0,
                  'Harshita': -800.0,
                  'Harnoor': 480.0,
                },
                upiId: 'manya.sharma@oksbi',
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.info_outline_rounded),
            tooltip: 'About Net Simplification',
            onPressed: () {
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Net Debt Simplification'),
                  content: const Text(
                    'RoomiePay automatically resolves multi-person circular debts, minimizing the number of total transactions needed for everyone to be square.',
                  ),
                  actions: [
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Got it'),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Smart Simplification Summary Card
                  _buildSimplificationBanner(context),
                  const SizedBox(height: 20),

                  // 2. Debts You Need to Pay (With "Pay via UPI" button)
                  Text(
                    'Debts You Need to Pay',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (yourPayableDebts.isEmpty)
                    _buildAllClearCard(
                      context,
                      'You do not owe anything right now! All clear 🎉',
                    )
                  else
                    ...yourPayableDebts.map((tx) => _buildPayableDebtCard(context, tx)),

                  const SizedBox(height: 24),

                  // 3. Debts Owed to You (Request / Remind)
                  Text(
                    'Roommates Who Owe You',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (yourReceivableDebts.isEmpty)
                    _buildAllClearCard(
                      context,
                      'No flatmates currently owe you funds.',
                    )
                  else
                    ...yourReceivableDebts
                        .map((tx) => _buildReceivableDebtCard(context, tx)),

                  const SizedBox(height: 24),

                  // 4. Settled Transactions History
                  Text(
                    'Settlement History',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _buildSettlementHistoryCard(context),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 1. Net Simplification Overview Banner
  Widget _buildSimplificationBanner(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.primaryContainer.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: colorScheme.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.primary,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.auto_graph_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Optimized PG Flat Settlements',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Debts are calculated as net totals. Pay directly with UPI or record external transfers in one tap.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onPrimaryContainer.withValues(alpha: 0.85),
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

  /// 2. Card for debt user has to pay (with "Pay via UPI" button)
  Widget _buildPayableDebtCard(BuildContext context, Map<String, dynamic> tx) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final toName = tx['to'] as String;
    final toUpi = tx['toUpi'] as String;
    final amount = (tx['amount'] as num).toDouble();
    final reason = tx['reason'] as String;
    final toColor = tx['toColor'] as Color;
    final toAvatar = tx['toAvatar'] as String;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.deepOrange.shade50.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: Colors.deepOrange.shade200.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: toColor.withValues(alpha: 0.15),
                  child: Text(
                    toAvatar,
                    style: TextStyle(
                      color: toColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        toName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'UPI: $toUpi',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '-₹${amount.toStringAsFixed(0)}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: Colors.deepOrange.shade900,
                      ),
                    ),
                    Text(
                      'You Owe',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.deepOrange.shade700,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.receipt_outlined,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      reason,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => _markAsSettled(toName, amount),
                    child: const Text('Mark as Paid'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.deepPurple.shade600,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.bolt_rounded),
                    label: Text(
                      _isRefreshing ? 'Syncing...' : 'Settle Up / Pay Now',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () async {
                      final result = await Navigator.push<Map<String, dynamic>>(
                        context,
                        MaterialPageRoute(
                          builder: (context) => UPISettleScreen(
                            payeeName: toName,
                            upiId: toUpi,
                            amount: amount,
                            transactionNote: reason,
                          ),
                        ),
                      );
                      if (result != null && result['settled'] == true) {
                        _markAsSettled(
                          toName,
                          amount,
                          alreadyVerified: result['verified'] == true,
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
    );
  }

  /// 3. Card for debt roommate owes user
  Widget _buildReceivableDebtCard(BuildContext context, Map<String, dynamic> tx) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final fromName = tx['from'] as String;
    final amount = (tx['amount'] as num).toDouble();
    final reason = tx['reason'] as String;
    final toColor = tx['toColor'] as Color;
    final toAvatar = tx['toAvatar'] as String;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.teal.shade50.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: Colors.teal.shade200.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: toColor.withValues(alpha: 0.15),
                  child: Text(
                    toAvatar,
                    style: TextStyle(
                      color: toColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        fromName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        reason,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '+₹${amount.toStringAsFixed(0)}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: Colors.teal.shade900,
                      ),
                    ),
                    Text(
                      'Owes You',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.teal.shade700,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.notifications_active_outlined, size: 18),
                    label: const Text('Remind via UPI'),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'UPI payment reminder sent to $fromName.',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => _markAsSettled(fromName, amount),
                    child: const Text('Received Cash'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 4. Settlement History List
  Widget _buildSettlementHistoryCard(BuildContext context) {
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
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _settledHistory.length,
        separatorBuilder: (ctx, i) => Divider(
          height: 1,
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
        itemBuilder: (ctx, idx) {
          final item = _settledHistory[idx];
          return ListTile(
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.green,
                size: 20,
              ),
            ),
            title: Text(
              '${item['party']}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '${item['method']} • ${item['date']} • ${item['note']}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: Text(
              '+₹${(item['amount'] as num).toDouble().toStringAsFixed(0)}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.green,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAllClearCard(BuildContext context, String message) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            const Icon(Icons.task_alt_rounded, color: Colors.teal),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
