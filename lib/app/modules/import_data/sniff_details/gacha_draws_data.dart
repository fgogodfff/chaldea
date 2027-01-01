import 'dart:math' as math;

import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';

/// Builds the `/api/gachas/draws` payload consumed by the bundled
/// `draws-stats.js` workbench (summon boards + all gacha records).
class GachaDrawsData {
  GachaDrawsData._();

  static String regionCode(Region region) => region == Region.jp ? 'JP' : 'CN';

  static String kindOf(UserGachaEntity record, MstGacha? gacha) {
    if (gacha == null) return 'unknown';
    return switch (gacha.gachaType) {
      GachaType.chargeStone => 'lucky',
      GachaType.freeGacha => 'friend',
      GachaType.ticketGacha => 'ticket',
      GachaType.payGacha => 'stone',
      _ => 'unknown',
    };
  }

  /// Copies owned per servant, mirroring the exporter:
  /// held NP from cards, then collection's get counters (owned only).
  static Map<int, int> copiesByServant({
    required List<UserServantEntity> userSvt,
    required List<UserServantEntity> userSvtStorage,
    required List<UserServantCollectionEntity> userSvtCollection,
  }) {
    final heldNp = <int, int>{};
    for (final card in [...userSvt, ...userSvtStorage]) {
      final sid = card.svtId;
      if (sid <= 0) continue;
      final td = card.treasureDeviceLv1;
      heldNp[sid] = (heldNp[sid] ?? 0) + (td > 0 ? td : 1);
    }
    final copies = <int, int>{};
    for (final row in userSvtCollection) {
      final sid = row.svtId;
      if (sid <= 0) continue;
      final held = heldNp[sid] ?? 0;
      if (!row.isGet) {
        copies[sid] = held;
        continue;
      }
      var c = math.max(1, held);
      for (final v in [row.totalGetNum, row.getNum, row.treasureDeviceLv1]) {
        if (v > c) c = v;
      }
      copies[sid] = c;
    }
    heldNp.forEach((sid, held) {
      if (held > (copies[sid] ?? 0)) copies[sid] = held;
    });
    return copies;
  }

  static Map<String, Object?> servantInfo(Servant svt, int? copies) {
    final obtains = svt.obtains;
    final limited = obtains.contains(SvtObtain.limited);
    final story = obtains.contains(SvtObtain.story);
    final pending = !limited && !story && (obtains.isEmpty || obtains.contains(SvtObtain.unknown));
    return {
      'name': svt.lName.l,
      'class_id': svt.classId,
      'limited': limited,
      'story': story,
      'pending': pending,
      'copies': copies,
    };
  }

  static Map<String, Object?> buildPayload({
    required Region region,
    required List<UserGachaEntity> records,
    required Map<int, MstGacha> gachas,
    required List<UserServantEntity> userSvt,
    required List<UserServantEntity> userSvtStorage,
    required List<UserServantCollectionEntity> userSvtCollection,
    String? masterName,
    DateTime? now,
  }) {
    final copies = copiesByServant(
      userSvt: userSvt,
      userSvtStorage: userSvtStorage,
      userSvtCollection: userSvtCollection,
    );
    final servants = <String, Object?>{};
    for (final svt in db.gameData.servantsById.values) {
      if (svt.rarity != 5 || !svt.isUserSvt) continue;
      if (svt.id <= 0) continue;
      servants['${svt.id}'] = servantInfo(svt, copies[svt.id]);
    }
    final rows = <Map<String, Object?>>[];
    for (final record in records) {
      final gacha = gachas[record.gachaId];
      final openedAt = gacha?.openedAt ?? 0;
      final closedAt = gacha?.closedAt ?? 0;
      final createdAt = record.createdAt ?? 0;
      rows.add({
        'id': record.gachaId,
        'name': gacha?.name ?? '',
        'kind': kindOf(record, gacha),
        'pulls': record.num,
        'opened_at': openedAt > 0 ? openedAt : null,
        'closed_at': closedAt > 0 ? closedAt : null,
        'image_id': gacha?.imageId ?? 0,
        'banner_kind': null,
        if (createdAt > 0) 'recorded_at': createdAt,
      });
    }
    return {
      'region': regionCode(region),
      'as_of_year': (now ?? DateTime.now()).year,
      'master_name': masterName ?? '',
      'available': records.isNotEmpty,
      'records': rows,
      'servants': servants,
    };
  }
}
