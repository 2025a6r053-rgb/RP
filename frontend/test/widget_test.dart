import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:roomie_pay/main.dart';
import 'package:roomie_pay/screens/settlement_screen.dart';
import 'package:roomie_pay/screens/upi_settle_screen.dart';
import 'package:roomie_pay/screens/add_expense_screen.dart';
import 'package:roomie_pay/screens/home_screen.dart';

void main() {
  testWidgets('App flow from IntroScreen to LoginScreen to HomeScreen', (WidgetTester tester) async {
    await tester.pumpWidget(const RoomiePayApp());
    await tester.pumpAndSettle();

    // 1. Verify IntroScreen
    expect(find.text('Smart expense management for hostel & PG roomies'), findsOneWidget);
    expect(find.text('Easy Bill Splitting'), findsOneWidget);
    expect(find.text('Receipt AI Scanner'), findsOneWidget);
    expect(find.text('1-Tap UPI Settlements'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);

    // 2. Navigate to LoginScreen
    await tester.ensureVisible(find.text('Get Started'));
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome Back, Manya 👋'), findsOneWidget);
    expect(find.text('Email or Phone Number'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);

    // 3. Submit Login and land on HomeScreen
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.text('Hostel Room 302'), findsWidgets);
    expect(find.text('Survival Pocket Money'), findsOneWidget);
    expect(find.text('Debt Summary'), findsOneWidget);
    expect(find.textContaining('Balances'), findsWidgets);
  });

  testWidgets('RoomiePayApp can render SimpleHomeScreen', (WidgetTester tester) async {
    await tester.pumpWidget(const RoomiePayApp(home: SimpleHomeScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Hostel Room 302'), findsWidgets);
    expect(find.text('AI Assistant'), findsOneWidget);
    expect(find.text('swiggy dinner order'), findsOneWidget);
  });

  testWidgets('Settlement Screen displays net roommate debts and Pay via UPI button', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SettlementScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Debt Settlements'), findsOneWidget);
    expect(find.text('Debts You Need to Pay'), findsOneWidget);
    expect(find.text('Settle Up / Pay Now'), findsWidgets);
    expect(find.text('Roommates Who Owe You'), findsOneWidget);
  });

  testWidgets('UPISettleScreen displays payee, amount, and payment apps (GPay, PhonePe, Paytm)', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: UPISettleScreen(
          payeeName: 'Nuha',
          upiId: 'nuha@okicici',
          amount: 850.0,
          transactionNote: 'Room Wi-Fi split',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Settle with Nuha'), findsOneWidget);
    expect(find.text('Pay Nuha'), findsOneWidget);
    expect(find.text('nuha@okicici'), findsOneWidget);
    expect(find.text('850'), findsOneWidget);
    expect(find.text('Room Wi-Fi split'), findsOneWidget);
    expect(find.text('Google Pay'), findsOneWidget);
    expect(find.text('PhonePe'), findsOneWidget);
    expect(find.text('Paytm'), findsOneWidget);
    expect(find.text('Any UPI App'), findsOneWidget);
    expect(find.text('Show UPI QR'), findsOneWidget);
    expect(find.text('Mark Settled'), findsOneWidget);
  });

  testWidgets('AddExpenseScreen has AI Receipt Scanner (OCR) button and fields', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AddExpenseScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add Expense'), findsOneWidget);
    expect(find.text('AI Receipt Scanner (OCR)'), findsOneWidget);
    expect(find.text('Scan Bill (OCR)'), findsOneWidget);
    expect(find.text('Equal'), findsOneWidget);
    expect(find.text('Exact ₹'), findsOneWidget);
    expect(find.text('Percentage %'), findsOneWidget);
  });

  testWidgets('HomeScreen displays Recurring Bills with auto-split and due soon indicators', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: HomeScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Recurring Bills & Rent'), findsOneWidget);
    expect(find.text('Monthly Flat Rent'), findsWidgets);
    expect(find.text('Airtel Xstream Fiber WiFi'), findsWidgets);
  });
}
