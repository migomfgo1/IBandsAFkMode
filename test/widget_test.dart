import 'package:flutter_test/flutter_test.dart';
import 'package:ibsafkmode/game.dart';
import 'package:ibsafkmode/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Quest day rolls over at six, including the month boundary', () {
    expect(dayKey(DateTime(2026, 1, 1, 5, 59)), '2025-12-31');
    expect(dayKey(DateTime(2026, 1, 1, 6)), '2026-01-01');
  });
  test('Rewards, pause and break progress survive reload', () {
    final g = Game({});
    g.start();
    g.logQuest(2);
    expect(g.xp, 40);
    g.logQuest(2);
    expect(g.xp, 0);
    g.beginBreak();
    expect(g.running, false);
    final restored = Game({...g.data});
    restored.rest['tasks'][1] = true;
    restored.leaveBreak(finish: true);
    expect(restored.q[0], 1);
    expect(restored.xp, 70);
    expect(restored.running, true);
  });
  testWidgets('Log an offline game and restore it after reopening', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String stored = '{"ready":true}';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'load') return stored;
          if (call.method == 'pickPhoto') return 'selected.jpg';
          if (call.method == 'save') stored = call.arguments['state'];
          if (call.method == 'consume') return [];
          return null;
        });
    Future<void> open() async {
      await tester.pumpWidget(const AfkApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Game log'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.text('Log a game'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save session'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a game name'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Hades');
    await tester.enterText(find.byType(TextFormField).last, '85');
    await tester.tap(find.text('Save session'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await open();
    expect(find.text('Hades'), findsOneWidget);
    expect(find.text('1h 25m'), findsNWidgets(2));
    final attach = find.text('Add photo').first;
    await tester.ensureVisible(attach);
    await tester.tap(attach);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from library'));
    await tester.pumpAndSettle();
    expect(stored, contains('selected.jpg'));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Create a daily quest and restore its progress', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String stored = '{"ready":true}';
    Map<dynamic, dynamic> snapshot = {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'load') return stored;
          if (call.method == 'takePhoto') return 'captured.jpg';
          if (call.method == 'save') {
            snapshot = call.arguments;
            stored = snapshot['state'];
          }
          if (call.method == 'consume') return [];
          return null;
        });
    Future<void> open() async {
      await tester.pumpWidget(const AfkApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quests'));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.text('Create quest'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a quest name'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Take a walk');
    await tester.enterText(find.byType(TextFormField).last, '2');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a walk'));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    final attach = find.text('Add photo').first;
    await tester.ensureVisible(attach);
    await tester.tap(attach);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    expect(stored, contains('captured.jpg'));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await open();
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.text('Take a walk'));
    await tester.pumpAndSettle();
    expect(snapshot['total'], 6);
    expect(snapshot['done'], 1);
    expect(snapshot['remaining'], isNot(contains('Take a walk')));
    expect(stored, contains('"xp":50'));
    await tester.pumpWidget(const SizedBox());
  });
  test(
    'A new daily quest preserves earlier streaks and resets progress each day',
    () {
      final g = Game({});
      g.days['2001-01-01'] = [8, 6, 1, 1, 1];
      expect(g.addQuest('Walk', 2), true);
      expect(g.questCountOn('2001-01-01'), 5);
      expect(g.completed('2001-01-01'), 5);
      g.logQuest(5);
      g.logQuest(5);
      expect(g.xp, 50);
      expect(g.counts('2099-01-01')[5], 0);
      g.logQuest(5);
      expect(g.xp, 0);
      expect(g.q[5], 0);
    },
  );
  testWidgets(
    'Personal notes persist, can be edited, and replace legacy sleep data',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String stored = '{"ready":true,"sleep":410,"health":true}';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridge, (call) async {
            if (call.method == 'load') return stored;
            if (call.method == 'save') stored = call.arguments['state'];
            if (call.method == 'consume') return [];
            return null;
          });
      Future<void> openStats() async {
        await tester.pumpWidget(const AfkApp());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Analytics').last);
        await tester.pumpAndSettle();
      }

      await openStats();
      expect(stored.contains('"sleep":'), false);
      expect(stored.contains('"health":'), false);
      await tester.tap(find.text('Write a note'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'Woke up feeling rested.',
      );
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await openStats();
      expect(find.text('Woke up feeling rested.'), findsOneWidget);
      await tester.tap(find.text('Past notes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Woke up feeling rested.').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Rested and calm.');
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      expect(find.text('Rested and calm.'), findsOneWidget);
      expect(stored, contains('Rested and calm.'));
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final size in [const Size(390, 844), const Size(1024, 768)]) {
    testWidgets('Onboarding, navigation and break at $size', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            bridge,
            (call) async => call.method == "consume" ? <String>[] : null,
          );
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const AfkApp());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Get started'));
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start playing'));
      await tester.pumpAndSettle();
      for (final name in [
        'Quests',
        'Game log',
        'Warm-up',
        'Analytics',
        'Session',
      ]) {
        await tester.tap(find.text(name).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Break +50 XP'));
      await tester.pumpAndSettle();
      expect(find.text('Break time'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
