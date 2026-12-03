import 'package:flutter/foundation.dart';

import '../utility/functions.dart';

/// レースを1つ決めるための値（日付・開催回・場所・日次・レース番号）と、表示用のレース名
/// （中身を変えない値なので @immutable を付けて、== と hashCode で同じレースかを比べる）
@immutable
class RaceKey {
  const RaceKey({
    required this.date,
    required this.kaisuu,
    required this.bashoCode,
    required this.day,
    required this.race,
    required this.venue,
    required this.raceName,
    this.course = '',
  });

  /// API の1行（日付・開催回・場所・日次・レース番号が入っている行）から作る
  factory RaceKey.fromJson(Map<String, dynamic> json) {
    return RaceKey(
      date: toDateOnly(json['date']),
      kaisuu: json['kaisuu']?.toString().toInt() ?? 0,
      bashoCode: json['basho_code']?.toString() ?? '',
      day: json['day']?.toString().toInt() ?? 0,
      race: json['race']?.toString().toInt() ?? 0,
      venue: json['basho']?.toString() ?? '',
      raceName: json['race_name']?.toString() ?? '',
    );
  }

  /// 日付（例：2026-05-30）
  final String date;

  /// 開催回（例：3回京都の 3）
  final int kaisuu;

  /// 場所のコード（例：京都は 08）
  final String bashoCode;

  /// 開催日次（例：11日目の 11）
  final int day;

  /// レース番号
  final int race;

  /// 場所の名前（例：京都）
  final String venue;

  /// レース名
  final String raceName;

  /// 距離と芝・ダート（例：'1800ダ'・'1600芝'）。一覧のファイルから付ける。分からなければ空。
  /// 同じレースかどうかの比べ方（== と hashCode）には使わない
  final String course;

  /// 距離と芝・ダートを付けたものを作る
  RaceKey withCourse(String newCourse) {
    return RaceKey(
      date: date,
      kaisuu: kaisuu,
      bashoCode: bashoCode,
      day: day,
      race: race,
      venue: venue,
      raceName: raceName,
      course: newCourse,
    );
  }

  /// 一覧に出す距離の文字（例：'1800ダ' → 'ダ1800m'、障害の '2880芝ダ' → '芝ダ2880m'）。分からなければ空
  String get courseLabel {
    final String meters = RegExp(r'\d+').firstMatch(course)?.group(0) ?? '';

    final String surface = course.replaceAll(RegExp(r'\d'), '');

    return meters.isEmpty ? surface : '$surface${meters}m';
  }

  /// 一覧に出す1行の文字（例：京都 10R 桃山ステークス）
  String get label => '$venue ${race}R $raceName';

  /// API に渡すときの値
  Map<String, String> toQuery() {
    return <String, String>{
      'date': date,
      'kaisuu': '$kaisuu',
      'basho_code': bashoCode,
      'day': '$day',
      'race': '$race',
    };
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'date': date,
      'kaisuu': kaisuu,
      'basho_code': bashoCode,
      'day': day,
      'race': race,
      'basho': venue,
      'race_name': raceName,
    };
  }

  // 同じレースかどうかは、日付・開催回・場所・日次・レース番号で決める（Riverpod の family の引数に使うため）
  @override
  bool operator ==(Object other) {
    return other is RaceKey &&
        other.date == date &&
        other.kaisuu == kaisuu &&
        other.bashoCode == bashoCode &&
        other.day == day &&
        other.race == race;
  }

  @override
  int get hashCode => Object.hash(date, kaisuu, bashoCode, day, race);
}

////////////////////////////////

/// 馬から探したときの、その馬の1走分
class HorseRaceRecord {
  HorseRaceRecord({
    required this.race,
    required this.horseNumber,
    required this.finishingPosition,
    required this.course,
    required this.distanceMeters,
    required this.replayable,
  });

  /// API（その馬の戦績）の1行から作る。[replayable] はタイムがあって再生できる走かどうか
  factory HorseRaceRecord.fromJson(Map<String, dynamic> json, {required bool replayable}) {
    return HorseRaceRecord(
      race: RaceKey.fromJson(json),
      horseNumber: json['num']?.toString().toInt() ?? 0,
      finishingPosition: json['finishing_position']?.toString().toInt() ?? 0,
      course: json['course']?.toString() ?? '',
      distanceMeters: json['dist']?.toString().toInt() ?? 0,
      replayable: replayable,
    );
  }

  final RaceKey race;

  /// 馬番
  final int horseNumber;

  /// 着順（取消・除外などは 0）
  final int finishingPosition;

  /// 芝・ダートなど
  final String course;

  /// 距離（m）
  final int distanceMeters;

  /// 再生できる走か（成立レースで、この馬のタイムもある）
  final bool replayable;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...race.toJson(),
      'num': horseNumber,
      'finishing_position': finishingPosition,
      'course': course,
      'dist': distanceMeters,
      'replayable': replayable,
    };
  }
}

////////////////////////////////

/// 再生する画面（平面・3D）へ渡す値
class ReplayRequest {
  const ReplayRequest({required this.race, this.blackHorseName});

  /// 再生するレース
  final RaceKey race;

  /// 黒馬で走らせる馬の名前（馬から探したときだけ。レースから探したときは null）
  final String? blackHorseName;
}
