import 'dart:async';
import 'dart:convert';

import 'package:app6/cloud/expense_repository.dart';
import 'package:app6/cloud/group_details.dart';
import 'package:app6/cloud/group_repository.dart';
import 'package:app6/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// A valid 1x1 PNG.
const photo =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

const group = SharedGroup(
  id: 'g',
  name: 'Trip',
  ownerId: 'a',
  memberIds: ['a', 'b'],
  memberNames: {'a': 'Alice', 'b': 'Bob'},
);

class Repo
    implements ExpenseRepository, ExpenseEditRepository, SettlementRepository {
  final changes = StreamController<ExpenseFeed>.broadcast();
  final expenses = <SharedExpense>[
    SharedExpense(
      id: 'e1',
      title: 'Dinner',
      amountCents: 3000,
      payerId: 'b',
      participantIds: ['a', 'b'],
      createdBy: 'b',
      receiptData: photo,
    ),
  ];
  final settlements = <Settlement>[];
  SharedExpense? updated;

  ExpenseFeed get feed =>
      ExpenseFeed(List.of(expenses), settlements: List.of(settlements));

  @override
  Stream<ExpenseFeed> watchExpenses(String groupId) async* {
    yield feed;
    yield* changes.stream;
  }

  @override
  Future<void> addExpense(String groupId, SharedExpense expense) async {}

  @override
  Future<void> addSettlement(String groupId, Settlement settlement) async {}

  @override
  Future<void> updateExpense(
    String groupId,
    SharedExpense next, {
    required SharedExpense previous,
    required String actorId,
  }) async {
    updated = next;
    expenses[0] = next;
    changes.add(feed);
  }

  @override
  Future<void> deleteExpense(
    String groupId,
    SharedExpense expense, {
    required String actorId,
  }) async {
    expenses.clear();
    changes.add(feed);
  }
}

Future<Repo> open(WidgetTester tester, {Repo? repo}) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repository = repo ?? Repo();
  await tester.pumpWidget(
    MyApp(
      home: GroupDetailsPage(
        group: group,
        userId: 'b',
        repository: repository,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

Future<void> menu(WidgetTester tester, String action) async {
  await tester.tap(find.byTooltip('Expense actions'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('editing an expense keeps its receipt photo', (tester) async {
    final repo = await open(tester);
    await menu(tester, 'Edit');
    expect(find.text('Receipt attached'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(1), '45');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(repo.updated!.amountCents, 4500);
    expect(repo.updated!.receiptData, base64Encode(base64Decode(photo)));
  });

  testWidgets('removing the receipt while editing is saved', (tester) async {
    final repo = await open(tester);
    await menu(tester, 'Edit');
    await tester.tap(find.byTooltip('Remove receipt photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(repo.updated!.receiptData, isNull);
  });

  testWidgets('tapping a row opens the receipt; the menu does not', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Expense actions'));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiptViewerPage), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiptViewerPage), findsOneWidget);
  });

  testWidgets('balances follow edits and deletes after a repayment', (
    tester,
  ) async {
    // Alice owed Bob 15.00 and has paid it back.
    final repo = Repo()
      ..settlements.add(
        const Settlement(
          id: 's',
          fromId: 'a',
          toId: 'b',
          amountCents: 1500,
          createdBy: 'a',
        ),
      );
    await open(tester, repo: repo);
    expect(find.text('Settled'), findsNWidgets(2));

    await menu(tester, 'Edit');
    await tester.enterText(find.byType(TextFormField).at(1), '50');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('+\$10.00'), findsOneWidget);
    expect(find.text('−\$10.00'), findsOneWidget);

    // With the expense gone, Bob owes the repayment back.
    await menu(tester, 'Delete');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('+\$15.00'), findsOneWidget);
    expect(find.text('−\$15.00'), findsOneWidget);
  });

  test('activity history uses teammates\' display names', () {
    const entry = ExpenseActivity(
      id: '1',
      type: ActivityType.deleted,
      expenseId: 'e1',
      title: 'Dinner',
      amountCents: 3000,
      actorId: 'a',
    );
    expect(activityLabel(group, entry, 'b'), startsWith('Alice deleted'));
  });
}
