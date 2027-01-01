// Run without Flutter or external packages:
// dart tool/check_gacha_pull_chart.dart
import '../lib/app/modules/import_data/sniff_details/gacha_pull_chart_data.dart';

int timestamp(int year, int month, [int day = 1]) => DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ 1000;

DateTime utcDate(int seconds) => DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

GachaPullRecord record(int count, {int? createdAt, int? openedAt, bool isFriendPoint = false}) =>
    (count: count, createdAt: createdAt, openedAt: openedAt, isFriendPoint: isFriendPoint);

GachaPullChartData aggregate(List<GachaPullRecord> records) =>
    GachaPullChartData.fromRecords(records, dateForTimestamp: utcDate);

void expectEqual(Object? actual, Object? expected, String reason) {
  if (actual != expected) throw StateError('$reason: expected $expected, got $actual');
}

void expectPoint(GachaPullPoint point, int year, int month, int count) {
  expectEqual((point.year, point.month, point.count), (year, month, count), 'calendar point');
}

void main() {
  var checks = 0;
  void check(String name, void Function() body) {
    body();
    checks++;
    print('PASS $name');
  }

  check('empty data', () {
    final data = aggregate([]);
    expectEqual(data.allTimePoints.isEmpty, true, 'no bars');
    expectEqual(data.years.isEmpty, true, 'no years');
    expectEqual(data.datedPullCount, 0, 'no dated pulls');
    expectEqual(data.undatedRecords, 0, 'no undated records');
  });

  check('friend-point pulls never enter charts or omissions', () {
    final data = aggregate([
      record(10000, createdAt: timestamp(2024, 1), isFriendPoint: true),
      record(20000, openedAt: timestamp(2023, 1), isFriendPoint: true),
      record(30000, isFriendPoint: true),
      record(30, createdAt: timestamp(2025, 2)),
    ]);
    expectEqual(data.datedPullCount, 30, 'friend-point count excluded');
    expectEqual(data.years.join(','), '2025', 'friend-point dates excluded');
    expectEqual(data.estimatedDateRecords, 0, 'friend-point fallback excluded');
    expectEqual(data.undatedPullCount, 0, 'friend-point omissions excluded');
    expectEqual(data.undatedRecords, 0, 'friend-point records excluded');
  });

  check('only friend-point records produce an empty chart', () {
    final data = aggregate([record(999, createdAt: timestamp(2025, 1), isFriendPoint: true)]);
    expectEqual(data.monthlyCounts.isEmpty, true, 'empty chart');
    expectEqual(data.years.isEmpty, true, 'empty year list');
  });

  check('zero and negative counts are ignored', () {
    final data = aggregate([record(0), record(-5), record(0, createdAt: timestamp(2025, 1))]);
    expectEqual(data.monthlyCounts.isEmpty, true, 'no bars');
    expectEqual(data.undatedRecords, 0, 'no omissions');
    expectEqual(data.undatedPullCount, 0, 'no omitted pulls');
  });

  check('same-month banner counts are added', () {
    final data = aggregate([
      record(11, createdAt: timestamp(2025, 2, 1)),
      record(22, createdAt: timestamp(2025, 2, 28)),
    ]);
    expectEqual(data.allTimePoints.length, 1, 'single month');
    expectPoint(data.allTimePoints.single, 2025, 2, 33);
    expectEqual(data.datedPullCount, 33, 'monthly sum');
  });

  check('input order does not change chronological bars and gaps are zero', () {
    final data = aggregate([record(20, createdAt: timestamp(2025, 3)), record(10, createdAt: timestamp(2024, 12))]);
    final points = data.allTimePoints;
    expectEqual(points.length, 4, 'inclusive span');
    expectPoint(points[0], 2024, 12, 10);
    expectPoint(points[1], 2025, 1, 0);
    expectPoint(points[2], 2025, 2, 0);
    expectPoint(points[3], 2025, 3, 20);
    expectEqual(data.years.join(','), '2024,2025', 'years sorted');
  });

  check('each year contains January through December', () {
    final data = aggregate([record(50, createdAt: timestamp(2025, 6))]);
    final points = data.pointsForYear(2025);
    expectEqual(points.length, 12, 'twelve months');
    for (var index = 0; index < points.length; index++) {
      expectPoint(points[index], 2025, index + 1, index == 5 ? 50 : 0);
    }
    expectEqual(data.pointsForYear(2024).every((point) => point.count == 0), true, 'missing year');
  });

  check('creation date wins over a different opening date', () {
    final data = aggregate([record(8, createdAt: timestamp(2025, 2), openedAt: timestamp(2024, 11))]);
    expectPoint(data.allTimePoints.single, 2025, 2, 8);
    expectEqual(data.estimatedDateRecords, 0, 'opening date not used');
  });

  check('null, zero and negative creation dates use opening dates', () {
    final data = aggregate([
      record(1, openedAt: timestamp(2025, 1)),
      record(2, createdAt: 0, openedAt: timestamp(2025, 2)),
      record(3, createdAt: -1, openedAt: timestamp(2025, 3)),
    ]);
    expectEqual(data.estimatedDateRecords, 3, 'fallback record count');
    expectPoint(data.allTimePoints[0], 2025, 1, 1);
    expectPoint(data.allTimePoints[1], 2025, 2, 2);
    expectPoint(data.allTimePoints[2], 2025, 3, 3);
  });

  check('undated counts reconcile with the eligible total', () {
    final data = aggregate([
      record(7, createdAt: timestamp(2025, 1)),
      record(8, openedAt: timestamp(2025, 2)),
      record(9),
      record(10, createdAt: 0, openedAt: 0),
      record(11, createdAt: -1, openedAt: -1),
      record(999, isFriendPoint: true),
    ]);
    expectEqual(data.datedPullCount, 15, 'dated sum');
    expectEqual(data.undatedRecords, 3, 'undated record count');
    expectEqual(data.undatedPullCount, 30, 'undated sum');
    expectEqual(data.datedPullCount + data.undatedPullCount, 45, 'eligible total');
  });

  check('all-undated data retains omission totals', () {
    final data = aggregate([record(20), record(30, createdAt: 0)]);
    expectEqual(data.allTimePoints.isEmpty, true, 'no fabricated date');
    expectEqual(data.undatedRecords, 2, 'omissions remain visible');
    expectEqual(data.undatedPullCount, 50, 'omitted pulls remain visible');
  });

  check('region calendar controls New Year boundaries for JP, CN, TW, NA and KR', () {
    final boundary = DateTime.utc(2024, 12, 31, 15, 30).millisecondsSinceEpoch ~/ 1000;
    for (final hours in [9, 8, 8, -8, 9]) {
      final data = GachaPullChartData.fromRecords([
        record(10, createdAt: boundary),
      ], dateForTimestamp: (seconds) => utcDate(seconds).add(Duration(hours: hours)));
      expectPoint(data.allTimePoints.single, hours == 9 ? 2025 : 2024, hours == 9 ? 1 : 12, 10);
    }
  });

  check('region calendar applies to opening-date fallback too', () {
    final boundary = DateTime.utc(2025, 1, 1, 7, 30).millisecondsSinceEpoch ~/ 1000;
    final data = GachaPullChartData.fromRecords([
      record(10, openedAt: boundary),
    ], dateForTimestamp: (seconds) => utcDate(seconds).subtract(const Duration(hours: 8)));
    expectPoint(data.allTimePoints.single, 2024, 12, 10);
    expectEqual(data.estimatedDateRecords, 1, 'fallback counted');
  });

  check('more than ten years retain every month in order', () {
    final data = aggregate([record(2, createdAt: timestamp(2026, 1)), record(1, createdAt: timestamp(2015, 1))]);
    final points = data.allTimePoints;
    expectEqual(points.length, 133, 'eleven-year inclusive span');
    for (var index = 1; index < points.length; index++) {
      final previousKey = points[index - 1].year * 12 + points[index - 1].month;
      expectEqual(points[index].year * 12 + points[index].month, previousKey + 1, 'successive month');
    }
    expectEqual(points.fold<int>(0, (sum, point) => sum + point.count), 3, 'no duplicated counts');
  });

  print('$checks pull-chart regression checks passed.');
}
