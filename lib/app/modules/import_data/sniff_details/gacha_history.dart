import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:fl_chart/fl_chart.dart';

import 'package:chaldea/app/api/atlas.dart';
import 'package:chaldea/app/app.dart';
import 'package:chaldea/app/modules/common/builders.dart';
import 'package:chaldea/app/modules/common/filter_group.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/language.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import '../../summon/gacha/gacha_banner.dart';
import 'gacha_pull_chart_data.dart';
import 'gacha_draws_page.dart';

class SniffGachaHistory extends StatefulWidget {
  final List<UserServantEntity> userSvt;
  final List<UserServantEntity> userSvtStorage;
  final List<UserServantCollectionEntity> userSvtCollection;
  final List<UserGachaEntity> records;
  final List<UserShopEntity> userShops;
  final List<UserItemEntity> userItems;
  final Region region;

  const SniffGachaHistory({
    super.key,
    required this.records,
    required this.userSvt,
    required this.userSvtStorage,
    required this.userSvtCollection,
    required this.region,
    required this.userShops,
    required this.userItems,
  });

  @override
  State<SniffGachaHistory> createState() => _SniffGachaHistoryState();
}

class _SniffGachaHistoryState extends State<SniffGachaHistory> {
  late List<UserGachaEntity> records = widget.records.toList();
  final loading = ValueNotifier<bool>(false);
  final gachaType = FilterGroupData<GachaType>();

  Map<int, MstGacha> gachas = {};
  Map<int, MstGacha> cnGachas = {};
  final Map<int, List<MstGacha>> _imageIdMap = {};
  Map<int, MstShop> shops = {};

  @override
  void initState() {
    super.initState();
    loadMstData();
  }

  Future<List<MstGacha>?> _fetchMstGacha(Region region, Duration? expireAfter) async {
    final mstGachas = await AtlasApi.fullRawGachas(region, expireAfter: expireAfter);
    if (mstGachas == null && mounted) {
      SimpleConfirmDialog(
        title: Text(S.current.error),
        content: Text('Download Gacha Data failed, click Refresh to retry\n卡池数据下载失败，请检查网络连接或代理设置'),
        showCancel: false,
      ).showDialog(context);
    }
    return mstGachas;
  }

  Future<void> loadMstData({bool refresh = false}) async {
    final expireAfter = refresh ? Duration.zero : null;
    loading.value = true;
    _imageIdMap.clear();
    cnGachas.clear();
    final mstGachas = await _fetchMstGacha(widget.region, expireAfter);
    if (mstGachas != null) {
      gachas = {for (final v in mstGachas) v.id: v};
      if (widget.region == Region.tw) {
        // TW doesn't contain closed banners
        final dataCN = await _fetchMstGacha(Region.cn, expireAfter);
        if (dataCN != null) {
          cnGachas = {for (final v in dataCN) v.id: v};
        }
      }
      if (widget.region == Region.tw) {
        records.sort2((e) => e.gachaId <= 100 ? -1000000000000 + e.gachaId : -(e.createdAt ?? e.gachaId));
      } else {
        records.sort2(
          (e) => e.gachaId <= 100
              ? -1000000000000 + e.gachaId
              : -(gachas[e.gachaId]?.openedAt ?? e.createdAt ?? e.gachaId),
        );
      }
    }
    for (final gacha in [...gachas.values, ...cnGachas.values]) {
      if (gacha.imageId == 0) continue;
      _imageIdMap.putIfAbsent(gacha.imageId, () => []).add(gacha);
    }

    final _shops = await AtlasApi.rawShops(region: widget.region, expireAfter: expireAfter);
    if (_shops == null) {
      //
    } else {
      shops = {for (final shop in _shops) shop.id: shop};
    }

    // records = records.reversed.toList();
    loading.value = false;
    if (mounted) setState(() {});
  }

  bool isAnonymousShop(UserShopEntity userShop) {
    final shop = shops[userShop.shopId];
    if (shop == null) {
      return userShop.isSvtAnonymousShop(region: widget.region);
    } else {
      return shop.shopType == ShopType.svtAnonymous.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    final shownRecords = records.where((record) {
      if (!gachaType.matchOne(gachas[record.gachaId]?.gachaType ?? GachaType.unknown)) {
        return false;
      }
      return true;
    }).toList();

    final totalSummonCount = Maths.sum(records.where((e) => !shouldIgnore(e)).map((e) => e.num));
    final pullChartData = _buildPullChartData();
    final pullChartYears = pullChartData.years;
    final allUserSvts = [...widget.userSvt, ...widget.userSvtStorage];

    final curAnonymous = widget.userItems.firstWhereOrNull((e) => e.itemId == Items.svtAnonymousId)?.num ?? 0;
    final anonymousShops = widget.userShops.where(isAnonymousShop).toList();
    final anonymousBuyCount = Maths.sum(anonymousShops.map((e) => e.num));
    final (hasUnknownLuckyBag, luckyBagCount) = getLuckyBagCount();

    return Scaffold(
      appBar: AppBar(
        title: Text(S.current.gacha),
        actions: [
          ValueListenableBuilder(
            valueListenable: loading,
            builder: (context, v, _) => v
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: CupertinoActivityIndicator(radius: 8),
                  )
                : const SizedBox.shrink(),
          ),
          IconButton(
            onPressed: () {
              loadMstData(refresh: true);
            },
            icon: const Icon(Icons.refresh),
            tooltip: S.current.refresh,
          ),
          IconButton(
            tooltip: Language.isZH ? '抽卡统计与卡池记录' : 'Summon stats & gacha records',
            icon: const Icon(Icons.leaderboard_outlined),
            onPressed: () {
              router.pushPage(
                GachaDrawsPage(
                  region: widget.region,
                  records: records,
                  gachas: gachas,
                  userSvt: widget.userSvt,
                  userSvtStorage: widget.userSvtStorage,
                  userSvtCollection: widget.userSvtCollection,
                ),
              );
            },
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverList.list(
            children: [
              TileGroup(
                header: S.current.statistics_title,
                footerWidget: SFooter.rich(
                  TextSpan(
                    text: S.current.gacha_svt_count_hint,
                    children: [
                      const TextSpan(text: '\n'),
                      SharedBuilder.textButtonSpan(
                        context: context,
                        text: 'document',
                        onTap: () {
                          launch(ChaldeaUrl.doc('import_https/gacha_stat'));
                        },
                      ),
                    ],
                  ),
                ),
                children: [
                  ListTile(
                    dense: true,
                    title: Text(S.current.total),
                    trailing: Text('$totalSummonCount ${S.current.summon_pull_unit}'),
                  ),
                  ...<int>[5, 4].map((rarity) {
                    final countsOwned = countServantTDOwned(allUserSvts, rarity);
                    final countOwned = Maths.sum(countsOwned.values);
                    final countsAll = countServantTDAll(widget.userSvtCollection, rarity);
                    final countAll = Maths.sum(countsAll.values);
                    int? countAllNoLucky;
                    if (rarity == 5) {
                      countAllNoLucky = countAll - luckyBagCount;
                    }

                    return ListTile(
                      dense: true,
                      title: Text('$kStarChar $rarity ${S.current.servant}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text.rich(
                            TextSpan(
                              text: '${S.current.item_own} $countOwned\n',
                              children: [
                                TextSpan(
                                  text: '${(countOwned / totalSummonCount * 100).toStringAsFixed(2)}%',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                            textAlign: TextAlign.end,
                          ),
                          const SizedBox(width: 8),
                          Text.rich(
                            TextSpan(
                              text:
                                  '${S.current.summon} $countAll${countAllNoLucky == null ? "" : "($countAllNoLucky)"}\n',
                              children: [
                                TextSpan(
                                  text:
                                      '${(countAll / totalSummonCount * 100).toStringAsFixed(2)}%${countAllNoLucky == null ? "" : "(${(countAllNoLucky / totalSummonCount * 100).toStringAsFixed(2)}%)"}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                            textAlign: TextAlign.end,
                          ),
                          Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                        ],
                      ),
                      onTap: () {
                        router.pushPage(
                          _SvtTotalNumList(rarity: rarity, countsOwned: countsOwned, countsAll: countsAll),
                        );
                      },
                    );
                  }),
                ],
              ),
              if (totalSummonCount > 0)
                TileGroup(
                  header: Language.isZH ? '总抽卡次数（月度）' : 'Total pulls by month',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      child: pullChartData.monthlyCounts.isEmpty
                          ? Text(Language.isZH ? '暂无可确定日期的抽卡记录' : 'No dated pull records available')
                          : _buildPullBarChart(
                              pullChartData.allTimePoints,
                              chartId: 'all-time',
                              showYearMonthLabels: true,
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Text(
                        Language.isZH
                            ? '不含友情召唤。登录包仅提供每池累计抽数，按记录创建日期归入月份；缺少日期的 '
                                  '${pullChartData.estimatedDateRecords} 条记录按开池日期估算。'
                                  '跨月、跨年及常驻池无法还原实际逐抽时间。日期按区服时区计算。'
                                  '\n图内 ${pullChartData.datedPullCount} 抽；无法确定日期的 '
                                  '${pullChartData.undatedRecords} 条记录（${pullChartData.undatedPullCount} 抽）未计入图表。'
                                  '\n时间从左到右，左右滑动查看；点击柱形查看抽数。'
                            : 'Friend-point summons are excluded. Each banner’s cumulative count is assigned to its '
                                  'record creation month; ${pullChartData.estimatedDateRecords} records without that date '
                                  'use the banner opening date. Individual pull times, including those for banners '
                                  'spanning months or years and permanent banners, cannot be reconstructed. '
                                  'Dates use the game region’s time zone.'
                                  '\nChart: ${pullChartData.datedPullCount} pulls; '
                                  '${pullChartData.undatedRecords} undated records '
                                  '(${pullChartData.undatedPullCount} pulls) are omitted.'
                                  '\nTime runs left to right. Scroll horizontally; tap a bar for its count.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              if (pullChartYears.isNotEmpty)
                TileGroup(
                  header: Language.isZH ? '按年度（月度明细）' : 'Monthly pulls by year',
                  children: [
                    for (final year in pullChartYears)
                      ExpansionTile(
                        key: PageStorageKey('gacha-pulls-$year'),
                        initiallyExpanded: year == pullChartYears.last,
                        title: Text(year.toString()),
                        subtitle: Text(
                          '${Maths.sum(pullChartData.pointsForYear(year).map((point) => point.count))} ${S.current.summon_pull_unit}',
                        ),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                            child: _buildPullBarChart(
                              pullChartData.pointsForYear(year),
                              chartId: 'year-$year',
                              showYearMonthLabels: false,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              TileGroup(
                children: [
                  ListTile(
                    dense: true,
                    title: Text(S.current.lucky_bag),
                    trailing: Text(hasUnknownLuckyBag ? '≥$luckyBagCount' : '=$luckyBagCount'),
                  ),
                  ListTile(
                    dense: true,
                    enabled: anonymousShops.isNotEmpty,
                    title: Text(Transl.itemNames('無記名霊基').l),
                    trailing: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('$curAnonymous+10×$anonymousBuyCount'),
                        Icon(DirectionalIcons.keyboard_arrow_forward(context)),
                      ],
                    ),
                    onTap: anonymousShops.isEmpty
                        ? null
                        : () {
                            router.pushPage(_UserShopList(userShops: anonymousShops, region: widget.region));
                          },
                  ),
                ],
              ),
              const Divider(height: 2, thickness: 1),
              const SizedBox(height: 8),
              Center(
                child: FilterGroup<GachaType>(
                  combined: true,
                  options: const [GachaType.payGacha, GachaType.chargeStone, GachaType.unknown],
                  values: gachaType,
                  optionBuilder: (v) => Text(v.shownName),
                  onFilterChanged: (v, _) {
                    setState(() {});
                  },
                ),
              ),
            ],
          ),
          SliverList.separated(
            itemBuilder: (context, index) => buildGacha(context, index, shownRecords[index]),
            separatorBuilder: (context, index) => const SizedBox.shrink(),
            itemCount: shownRecords.length,
          ),
        ],
      ),
    );
  }

  GachaPullChartData _buildPullChartData() => GachaPullChartData.fromRecords(
    records.map(
      (record) => (
        count: record.num,
        createdAt: record.createdAt,
        openedAt: gachas[record.gachaId]?.openedAt,
        isFriendPoint: shouldIgnore(record),
      ),
    ),
    dateForTimestamp: widget.region.getDateTimeByOffset,
  );

  Widget _buildPullBarChart(List<GachaPullPoint> points, {required String chartId, required bool showYearMonthLabels}) {
    if (points.isEmpty) return const SizedBox.shrink();

    var maxCount = 0;
    for (final point in points) {
      if (point.count > maxCount) maxCount = point.count;
    }
    final maxY = math.max(5, ((maxCount + 4) ~/ 5) * 5).toDouble();
    final yInterval = math.max(1, (maxY / 4).ceil()).toDouble();
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final minWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
          final chartWidth = math.max(minWidth, points.length * 36.0).toDouble();
          return SingleChildScrollView(
            // Keep scroll offsets separate from the ancestor ExpansionTile's bool state.
            key: PageStorageKey<String>('gacha-pull-chart-scroll-$chartId'),
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: chartWidth,
              height: 220,
              child: BarChart(
                BarChartData(
                  minY: 0,
                  maxY: maxY,
                  alignment: BarChartAlignment.spaceAround,
                  barGroups: [
                    for (final (index, point) in points.indexed)
                      BarChartGroupData(
                        x: index,
                        barRods: [
                          BarChartRodData(
                            toY: point.count.toDouble(),
                            color: colorScheme.primary,
                            width: points.length > 12 ? 10 : 16,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ],
                      ),
                  ],
                  gridData: FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 38,
                        interval: yInterval,
                        getTitlesWidget: (value, meta) => SideTitleWidget(
                          meta: meta,
                          child: Text(value.round().toString(), style: textStyle),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 32,
                        getTitlesWidget: (value, meta) {
                          final index = value.round();
                          if (value != index.toDouble() || index < 0 || index >= points.length) {
                            return const SizedBox.shrink();
                          }
                          if (showYearMonthLabels && points.length > 18 && index % 3 != 0) {
                            return const SizedBox.shrink();
                          }
                          final point = points[index];
                          final month = point.month.toString().padLeft(2, '0');
                          final label = showYearMonthLabels ? '${point.year.toString().substring(2)}/$month' : month;
                          return SideTitleWidget(
                            meta: meta,
                            child: Text(label, style: textStyle),
                          );
                        },
                      ),
                    ),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => colorScheme.surfaceContainerHighest,
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final point = points[groupIndex];
                        final period = '${point.year}-${point.month.toString().padLeft(2, '0')}';
                        return BarTooltipItem(
                          '$period\n${point.count} ${S.current.summon_pull_unit}',
                          TextStyle(color: colorScheme.onSurface, fontWeight: FontWeight.w600),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget buildGacha(BuildContext context, int index, UserGachaEntity record) {
    final gacha = gachas[record.gachaId];
    final cnGacha = cnGachas[record.gachaId];
    final url = getHtmlUrl(record.gachaId);
    String title = gacha?.name ?? record.gachaId.toString();
    if (gacha == null && widget.region == Region.cn && record.gachaId < 1000000 && record.gachaId > 10000) {
      title += ' 剧情池？';
    }
    String subtitle = '${record.gachaId}   ';
    if (gacha != null) {
      subtitle += [gacha.openedAt, gacha.closedAt].map((e) => e.sec2date().toDateString()).join(' ~ ');
    }
    if (record.createdAt != null) {
      subtitle += '\n(${record.createdAt!.sec2date().toDateString()})';
    }

    return SimpleAccordion(
      headerBuilder: (context, _) {
        return ListTile(
          dense: true,
          selected: (_imageIdMap[gacha?.imageId]?.length ?? 0) > 1,
          title: Text.rich(
            TextSpan(
              children: [
                if (gachas[record.gachaId]?.gachaType == GachaType.chargeStone)
                  const TextSpan(
                    text: '$kStarChar2 ',
                    style: TextStyle(color: Colors.red),
                  ),
                TextSpan(text: title),
              ],
            ),
            style: TextStyle(fontStyle: gacha?.userAdded == true ? FontStyle.italic : null),
          ),
          subtitle: Text(subtitle),
          contentPadding: const EdgeInsetsDirectional.only(start: 16),
          trailing: Text(
            record.num.toString(),
            style: TextStyle(fontStyle: shouldIgnore(record) ? FontStyle.italic : null),
          ),
        );
      },
      contentBuilder: (context) {
        final _gacha = gacha ?? cnGacha;
        if (_gacha == null) return const Center(child: Text('\n....\n\n'));
        List<Widget> children = [];
        if (_gacha.imageId > 0) {
          children.add(GachaBanner(imageId: _gacha.imageId, region: widget.region));
        }
        if (gacha?.userAdded == true) {
          children.add(const Text('这是由用户标记的卡池，若存在错误请反馈。', textAlign: TextAlign.center));
        }
        final dupGachas = List<MstGacha>.of(_imageIdMap[_gacha.imageId] ?? []);
        dupGachas.remove(_gacha);
        if (dupGachas.isNotEmpty) {
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text.rich(
                TextSpan(
                  text: '${S.current.gacha_image_overridden_hint}:\n',
                  style: Theme.of(context).textTheme.bodySmall,
                  children: [
                    for (final v in dupGachas)
                      TextSpan(
                        children: [
                          TextSpan(
                            text: ' ${v.name} ',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(text: v.openedAt.sec2date().toDateString()),
                        ],
                      ),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if ((widget.region == Region.jp || widget.region == Region.na) && url != null) {
          children.add(
            IconButton(onPressed: () => launch(url, external: false), icon: const Icon(Icons.open_in_browser)),
          );
        }
        return Column(mainAxisSize: MainAxisSize.min, children: children);
      },
    );
  }

  String? getHtmlUrl(int gachaId) {
    // final page = gacha?.detailUrl;
    // if (page == null || page.trim().isEmpty) return null;
    if (const [1, 101].contains(gachaId)) return null;
    final gacha = gachas[gachaId];
    switch (widget.region) {
      case Region.jp:
        // return 'https://webview.fate-go.jp/webview$page';
        if (gacha != null && gacha.openedAt < 1640790000) {
          // ID50017991 2021-12-29 23:00+08
          return null;
        }
        return "https://static.atlasacademy.io/file/aa-fgo/GameData-uTvNN4iBTNInrYDa/JP/Banners/$gachaId/index.html";
      case Region.na:
        if (gacha != null && gacha.openedAt < 1641268800) {
          // 50010611: 2022-01-04 12:00+08
          return null;
        }
        return "https://static.atlasacademy.io/file/aa-fgo/GameData-uTvNN4iBTNInrYDa/NA/Banners/$gachaId/index.html";
      case Region.cn:
      case Region.tw:
      case Region.kr:
        return null;
    }
  }

  bool shouldIgnore(UserGachaEntity record) {
    // 1/2/3-fp, 101-newbie
    if (gachas[record.gachaId]?.gachaType == GachaType.freeGacha) return true;
    return record.gachaId < 100;
  }

  Map<int, int> countServantTDOwned(List<UserServantEntity> servants, int rarity) {
    assert(rarity == 4 || rarity == 5);
    Map<int, int> counts = {};
    for (final userSvt in servants) {
      final svt = userSvt.dbSvt;
      if (svt == null || !svt.isUserSvt || svt.rarity != rarity) continue;
      if (rarity == 4) {
        if (svt.type == SvtType.heroine ||
            const [
              SvtObtain.eventReward,
              SvtObtain.friendPoint,
              SvtObtain.clearReward,
              SvtObtain.unavailable,
            ].any((e) => svt.obtains.contains(e))) {
          continue;
        }
      }
      counts.addNum(userSvt.svtId, userSvt.treasureDeviceLv1);
    }
    return counts;
  }

  Map<int, int> countServantTDAll(List<UserServantCollectionEntity> servants, int rarity) {
    Map<int, int> counts = {};
    for (final userSvt in servants) {
      final svt = db.gameData.servantsById[userSvt.svtId];
      if (!userSvt.isGet) continue;
      if (svt == null || !svt.isUserSvt || svt.rarity != rarity) continue;
      if (rarity == 4) {
        if (svt.type == SvtType.heroine ||
            const [
              SvtObtain.eventReward,
              SvtObtain.friendPoint,
              SvtObtain.clearReward,
              SvtObtain.unavailable,
            ].any((e) => svt.obtains.contains(e))) {
          continue;
        }
      }
      counts[userSvt.svtId] = userSvt.totalGetNum;
    }
    return counts;
  }

  (bool, int) getLuckyBagCount() {
    bool hasUnknown = false;
    int count = 0;
    for (final record in records) {
      final gacha = gachas[record.gachaId];
      if (gacha == null) {
        hasUnknown = true;
      } else if (gacha.gachaType == GachaType.chargeStone) {
        count += 1;
      }
    }
    return (hasUnknown, count);
  }
}

class _UserShopList extends StatelessWidget {
  final List<UserShopEntity> userShops;
  final Region region;
  const _UserShopList({required this.userShops, required this.region});

  @override
  Widget build(BuildContext context) {
    final userShops = this.userShops.toList()..sort2((e) => -e.updatedAt);
    return Scaffold(
      appBar: AppBar(title: Text(S.current.shop)),
      body: ListView.builder(
        itemCount: userShops.length,
        itemBuilder: (context, index) {
          final userShop = userShops[index];
          final time = userShop.updatedAt > 0 ? userShop.updatedAt : userShop.createdAt;
          return ListTile(
            title: Text('No.${userShop.shopId}  ×${userShop.num}'),
            subtitle: Text(time > 0 ? time.sec2date().toStringShort() : 'Unknown Time'),
            trailing: Icon(DirectionalIcons.keyboard_arrow_forward(context)),
            onTap: () {
              router.push(url: Routes.shopI(userShop.shopId), region: region);
            },
          );
        },
      ),
    );
  }
}

class _SvtTotalNumList extends StatefulWidget {
  final int rarity;
  final Map<int, int> countsOwned;
  final Map<int, int> countsAll;

  const _SvtTotalNumList({required this.rarity, required this.countsOwned, required this.countsAll});

  @override
  State<_SvtTotalNumList> createState() => _SvtTotalNumListState();
}

class _SvtTotalNumListState extends State<_SvtTotalNumList> {
  bool diffOnly = false;
  @override
  Widget build(BuildContext context) {
    final svtIds = {...widget.countsOwned.keys, ...widget.countsAll.keys}.toList();
    svtIds.sort((a, b) => SvtFilterData.compareId(a, b, keys: SvtCompare.kClassFirstKeys));
    List<Widget> children = [];
    for (final svtId in svtIds) {
      final owned = widget.countsOwned[svtId] ?? 0;
      final all = widget.countsAll[svtId] ?? 0;
      final equal = owned == all;
      if (diffOnly && equal) continue;

      Widget child = GameCardMixin.anyCardItemBuilder(
        context: context,
        id: svtId,
        text: '$owned\n$all',
        option: ImageWithTextOption(
          padding: const EdgeInsets.only(right: 6, bottom: 6),
          shadowColor: equal ? null : Colors.white,
          textStyle: equal ? null : const TextStyle(color: Colors.red),
        ),
        padding: const EdgeInsets.all(1.5),
      );
      if (!equal) {
        child = Container(color: Colors.red, child: child);
      }
      child = Padding(padding: const EdgeInsets.all(1.5), child: child);
      children.add(child);
    }
    return Scaffold(
      appBar: AppBar(
        title: Text('$kStarChar2${widget.rarity} ${S.current.statistics_title}'),
        actions: [
          Center(
            child: Text(
              [S.current.item_own, S.current.obtain].join('\n'),
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          IconButton(
            onPressed: () {
              setState(() {
                diffOnly = !diffOnly;
              });
            },
            icon: const Icon(Icons.difference),
            tooltip: 'Difference Only',
          ),
        ],
      ),
      body: GridView.extent(maxCrossAxisExtent: 56, childAspectRatio: 132 / 144, children: children),
    );
  }
}
