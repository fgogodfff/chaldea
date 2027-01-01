/// A banner's cumulative pull count and the dates available in the login data.
typedef GachaPullRecord = ({int count, int? createdAt, int? openedAt, bool isFriendPoint});

/// Calendar buckets for display, not a reconstruction of individual pull times.
class GachaPullChartData {
  final Map<int, int> monthlyCounts;
  final int estimatedDateRecords;
  final int undatedRecords;
  final int undatedPullCount;

  const GachaPullChartData._({
    required this.monthlyCounts,
    required this.estimatedDateRecords,
    required this.undatedRecords,
    required this.undatedPullCount,
  });

  /// Friend-point banners and non-positive counts are excluded.
  /// [dateForTimestamp] converts epoch seconds to the game region's calendar.
  factory GachaPullChartData.fromRecords(
    Iterable<GachaPullRecord> records, {
    required DateTime Function(int) dateForTimestamp,
  }) {
    final monthlyCounts = <int, int>{};
    var estimatedDateRecords = 0;
    var undatedRecords = 0;
    var undatedPullCount = 0;
    for (final record in records) {
      if (record.isFriendPoint || record.count <= 0) continue;
      final createdAt = record.createdAt ?? 0;
      final timestamp = createdAt > 0 ? createdAt : (record.openedAt ?? 0);
      if (timestamp <= 0) {
        undatedRecords++;
        undatedPullCount += record.count;
        continue;
      }
      if (createdAt <= 0) estimatedDateRecords++;
      final date = dateForTimestamp(timestamp);
      final monthKey = date.year * 12 + date.month - 1;
      monthlyCounts.update(monthKey, (count) => count + record.count, ifAbsent: () => record.count);
    }
    return GachaPullChartData._(
      monthlyCounts: Map.unmodifiable(monthlyCounts),
      estimatedDateRecords: estimatedDateRecords,
      undatedRecords: undatedRecords,
      undatedPullCount: undatedPullCount,
    );
  }

  List<int> get years {
    final result = monthlyCounts.keys.map((key) => key ~/ 12).toSet().toList()..sort();
    return result;
  }

  int get datedPullCount => monthlyCounts.values.fold(0, (sum, count) => sum + count);

  List<GachaPullPoint> get allTimePoints {
    if (monthlyCounts.isEmpty) return const [];
    final keys = monthlyCounts.keys.toList()..sort();
    return List.generate(keys.last - keys.first + 1, (index) {
      final key = keys.first + index;
      return GachaPullPoint(year: key ~/ 12, month: key % 12 + 1, count: monthlyCounts[key] ?? 0);
    });
  }

  List<GachaPullPoint> pointsForYear(int year) => List.generate(
    12,
    (index) => GachaPullPoint(year: year, month: index + 1, count: monthlyCounts[year * 12 + index] ?? 0),
  );
}

class GachaPullPoint {
  final int year;
  final int month;
  final int count;

  const GachaPullPoint({required this.year, required this.month, required this.count});
}
