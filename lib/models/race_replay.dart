import '../utility/functions.dart';

/// 1レース分のデータ（assets/races/*.json の中身）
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
    // ignore: always_specify_types
    final horsesJson = json['horses'];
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

  final String raceDate;
  final String venue;
  final int raceNumber;
  final String raceName;
  final int distanceMeters;
  final String surface;
  final String trackCondition;
  final List<HorseResult> horses;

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
    // ignore: always_specify_types
    final cornersJson = json['cornerPositions'];
    final List<int> corners = <int>[];
    if (cornersJson is List) {
      // ignore: always_specify_types
      for (final corner in cornersJson) {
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
  final int finishingPosition;
  final int horseNumber;
  final int popularity;
  final String jockey;
  final String finishTime;
  final String last3f;
  final List<int> cornerPositions;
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
