import '../utility/functions.dart';

/// 1レース分の再生用データ（お試しの assets/races/*.json の中身か、API から作ったもの）
class RaceReplay {
  RaceReplay({
    required this.raceDate,
    required this.venue,
    required this.raceNumber,
    required this.raceName,
    required this.distanceMeters,
    required this.surface,
    required this.trackCondition,
    required this.horses,
  });

  factory RaceReplay.fromJson(Map<String, dynamic> json) {
    final Object? horsesJson = json['horses'];
    return RaceReplay(
      raceDate: json['raceDate']?.toString() ?? '',
      venue: json['venue']?.toString() ?? '',
      raceNumber: json['raceNumber']?.toString().toInt() ?? 0,
      raceName: json['raceName']?.toString() ?? '',
      distanceMeters: json['distanceMeters']?.toString().toInt() ?? 0,
      surface: json['surface']?.toString() ?? '',
      trackCondition: json['trackCondition']?.toString() ?? '',
      horses: horsesJson is List
          ? horsesJson.whereType<Map<String, dynamic>>().map(HorseResult.fromJson).toList()
          : <HorseResult>[],
    );
  }

  /// 日付（例：2026-05-30）
  final String raceDate;

  /// 競馬場（例：京都）
  final String venue;

  final int raceNumber;

  final String raceName;

  final int distanceMeters;

  /// 'turf'（芝）か 'dirt'（ダート）。分からなければ空
  final String surface;

  /// 馬場状態（例：良）
  final String trackCondition;

  /// 全出走馬（タイムのない馬も入る）
  final List<HorseResult> horses;

  /// 馬名から、このレースでの馬番を探す。見つからなければ（または馬名が null なら）null
  int? horseNumberOf(String? horseName) {
    for (final HorseResult horse in horses) {
      if (horseName != null && horse.name == horseName) {
        return horse.horseNumber;
      }
    }

    return null;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'raceDate': raceDate,
      'venue': venue,
      'raceNumber': raceNumber,
      'raceName': raceName,
      'distanceMeters': distanceMeters,
      'surface': surface,
      'trackCondition': trackCondition,
      'horses': horses.map((HorseResult horse) => horse.toJson()).toList(),
    };
  }
}

////////////////////////////////

/// 1頭分の結果
class HorseResult {
  HorseResult({
    required this.name,
    required this.finishingPosition,
    required this.horseNumber,
    required this.popularity,
    required this.jockey,
    required this.finishTime,
    required this.last3f,
    required this.cornerPositions,
    required this.marginSeconds,
  });

  factory HorseResult.fromJson(Map<String, dynamic> json) {
    final Object? cornersJson = json['cornerPositions'];
    final List<int> corners = <int>[];
    if (cornersJson is List) {
      for (final Object? corner in cornersJson) {
        final int? position = corner?.toString().toInt();
        if (position != null) {
          corners.add(position);
        }
      }
    }
    return HorseResult(
      name: json['name']?.toString() ?? '',
      finishingPosition: json['finishingPosition']?.toString().toInt() ?? 0,
      horseNumber: json['horseNumber']?.toString().toInt() ?? 0,
      popularity: json['popularity']?.toString().toInt() ?? 0,
      jockey: json['jockey']?.toString() ?? '',
      finishTime: json['finishTime']?.toString() ?? '',
      last3f: json['last3f']?.toString() ?? '',
      cornerPositions: corners,
      marginSeconds: json['marginSeconds']?.toString() ?? '',
    );
  }

  final String name;

  /// 着順（取消・中止などは 0）
  final int finishingPosition;

  final int horseNumber;

  final int popularity;

  final String jockey;

  /// 走破タイム（例：1:51.4）。タイムのない馬は空
  final String finishTime;

  /// 上がり3ハロン（例：38.4）
  final String last3f;

  /// コーナーの通過順位（入っている分だけ前から。短い距離は2つだけのこともある）
  final List<int> cornerPositions;

  /// 1着との差（秒）
  final String marginSeconds;

  /// 走破タイム（秒）。読めなければ null
  double? get finishSeconds => finishTime.toRaceSeconds();

  /// 上がり3ハロン（秒）。読めなければ null
  double? get last3fSeconds => last3f.toDouble();

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'name': name,
      'finishingPosition': finishingPosition,
      'horseNumber': horseNumber,
      'popularity': popularity,
      'jockey': jockey,
      'finishTime': finishTime,
      'last3f': last3f,
      'cornerPositions': cornerPositions,
      'marginSeconds': marginSeconds,
    };
  }
}
