// Reduced Flutter reproduction of the annual chart's storage hierarchy.
// This exercises Flutter state restoration, not the full network-backed page.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget chart(String id, {required bool isolated}) => SingleChildScrollView(
  key: isolated ? PageStorageKey('gacha-pull-chart-scroll-$id') : null,
  scrollDirection: Axis.horizontal,
  child: const SizedBox(width: 1600, height: 100),
);

Widget harness(PageStorageBucket bucket, {required bool isolated, bool visible = true}) => MaterialApp(
  home: Scaffold(
    body: PageStorage(
      bucket: bucket,
      child: visible
          ? Column(
              children: [
                chart('all-time', isolated: isolated),
                for (final year in [2025, 2026])
                  ExpansionTile(
                    key: PageStorageKey('gacha-pulls-$year'),
                    title: Text('$year'),
                    initiallyExpanded: year == 2026,
                    children: [chart('year-$year', isolated: isolated)],
                  ),
              ],
            )
          : const SizedBox.shrink(),
    ),
  ),
);

ScrollableState scrollState(WidgetTester tester, String id) => tester.state<ScrollableState>(
  find.descendant(of: find.byKey(PageStorageKey('gacha-pull-chart-scroll-$id')), matching: find.byType(Scrollable)),
);

void main() {
  testWidgets('unkeyed chart reproduces bool read as double after re-expansion', (tester) async {
    final bucket = PageStorageBucket();
    await tester.pumpWidget(harness(bucket, isolated: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026'));
    await tester.pumpAndSettle();
    final error = tester.takeException();
    expect(error, isA<TypeError>());
    expect(error.toString(), contains("type 'bool' is not a subtype of type 'double?'"));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('isolated keys survive repeated collapse and preserve scroll offset', (tester) async {
    final bucket = PageStorageBucket();
    await tester.pumpWidget(harness(bucket, isolated: true));
    await tester.pumpAndSettle();
    final state = scrollState(tester, 'year-2026');
    state.position.jumpTo(170);
    // A real drag ends scrolling and writes the offset into PageStorage.
    await tester.drag(find.byKey(const PageStorageKey('gacha-pull-chart-scroll-year-2026')), const Offset(-80, 0));
    await tester.pumpAndSettle();
    final offset = state.position.pixels;
    expect(offset, greaterThan(170));
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('2026'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('2026'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(scrollState(tester, 'year-2026').position.pixels, closeTo(offset, 0.01));
    }
  });

  testWidgets('all-time and two years restore independent state after remount', (tester) async {
    final bucket = PageStorageBucket();
    await tester.pumpWidget(harness(bucket, isolated: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025'));
    await tester.pumpAndSettle();
    final offsets = <String, double>{};
    for (final entry in {'all-time': 70.0, 'year-2025': 150.0, 'year-2026': 260.0}.entries) {
      final key = PageStorageKey('gacha-pull-chart-scroll-${entry.key}');
      await tester.drag(find.byKey(key), Offset(-entry.value, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      offsets[entry.key] = scrollState(tester, entry.key).position.pixels;
      expect(offsets[entry.key], greaterThan(0));
    }
    await tester.pumpWidget(harness(bucket, isolated: true, visible: false));
    await tester.pumpAndSettle();
    await tester.pumpWidget(harness(bucket, isolated: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final entry in offsets.entries) {
      expect(scrollState(tester, entry.key).position.pixels, closeTo(entry.value, 0.01));
    }
    // 2025 was initially collapsed: finding its scrollable proves its bool restored, too.
    expect(find.byKey(const PageStorageKey('gacha-pull-chart-scroll-year-2025')), findsOneWidget);
  });
}
