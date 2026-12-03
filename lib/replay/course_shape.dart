import 'dart:math' as math;
import 'dart:ui';

/// コース上の1点（位置と進む向き）
class CoursePoint {
  const CoursePoint(this.position, this.headingRadians);

  /// 位置（m）。コースの中心が (0, 0)、画面と同じく下が +y
  final Offset position;

  /// 進む向き（ラジアン）。0 が右向き、π が左向き
  final double headingRadians;
}

/// 競馬場ごとのコースの大きさ（大体の値・m）
typedef VenueCourseSize = ({
  double turfLapLength,
  double turfHomeStraight,
  double dirtLapLength,
  double dirtHomeStraight,
  bool clockwise,
});

/// 直線2本と半円2つでできた楕円コース
///
/// 1周の位置（lapPosition）は、4コーナーを抜けてホームストレッチに入る所が 0。
/// 右回りのときは、ホームストレッチは下側で、右から左へ走る。
/// 左回りのときは、左右を入れかえて、左から右へ走る。
class OvalCourseShape {
  const OvalCourseShape({
    required this.lapLength,
    required this.straightLength,
    required this.finishLapPosition,
    this.clockwise = true,
  });

  /// 1周の長さ（m）
  final double lapLength;

  /// 直線1本の長さ（m）
  final double straightLength;

  /// ゴール板の位置（4コーナーを抜けてからの距離・m）
  final double finishLapPosition;

  /// 右回りなら true、左回りなら false
  final bool clockwise;

  /// 京都ダート（1周 1607.6m・直線 329m）を楕円に置きかえたもの
  static const OvalCourseShape kyotoDirt = OvalCourseShape(
    lapLength: 1607.6,
    straightLength: 420,
    finishLapPosition: 329,
  );

  /// ゴール板を過ぎてから1コーナーに入るまでの距離（m）。
  /// 京都ダート（直線 329m → 楕円の直線 420m）に合わせた値
  static const double runOutAfterFinishMeters = 91;

  /// 芝スタートのダート戦：競馬場 → 距離（m）→ スタートから芝の上を走る距離（m）。
  /// どのコースが芝スタートかは JRA のコース紹介による。芝の長さは枠で違うので、だいたいの値（外枠ほど長い）
  static const Map<String, Map<int, double>> dirtTurfStartMeters = <String, Map<int, double>>{
    '東京': <int, double>{1600: 150},
    '中山': <int, double>{1200: 150},
    '阪神': <int, double>{1400: 120, 2000: 100},
    '京都': <int, double>{1400: 100},
    '中京': <int, double>{1400: 100},
    '新潟': <int, double>{1200: 100},
    '福島': <int, double>{1150: 100},
  };

  /// スタートから芝の上を走る距離（m）。芝スタートのダート戦でなければ 0
  static double turfStartMetersFor(String venue, int distanceMeters, String surface) {
    if (surface != 'dirt') {
      return 0;
    }

    return dirtTurfStartMeters[venue]?[distanceMeters] ?? 0;
  }

  /// 競馬場ごとのコースの大きさ（大体の値。芝は A コース、内回り・外回りがある所は外回り）
  static const Map<String, VenueCourseSize> venueSizes = <String, VenueCourseSize>{
    '札幌': (
      turfLapLength: 1640.9,
      turfHomeStraight: 266.1,
      dirtLapLength: 1487.0,
      dirtHomeStraight: 264.3,
      clockwise: true,
    ),
    '函館': (
      turfLapLength: 1626.6,
      turfHomeStraight: 262.1,
      dirtLapLength: 1475.8,
      dirtHomeStraight: 260.3,
      clockwise: true,
    ),
    '福島': (
      turfLapLength: 1600.0,
      turfHomeStraight: 292.0,
      dirtLapLength: 1444.6,
      dirtHomeStraight: 295.7,
      clockwise: true,
    ),
    '新潟': (
      turfLapLength: 2223.0,
      turfHomeStraight: 658.7,
      dirtLapLength: 1472.5,
      dirtHomeStraight: 353.9,
      clockwise: false,
    ),
    '東京': (
      turfLapLength: 2083.1,
      turfHomeStraight: 525.9,
      dirtLapLength: 1899.0,
      dirtHomeStraight: 501.6,
      clockwise: false,
    ),
    '中山': (
      turfLapLength: 1840.0,
      turfHomeStraight: 310.0,
      dirtLapLength: 1493.0,
      dirtHomeStraight: 308.0,
      clockwise: true,
    ),
    '中京': (
      turfLapLength: 1705.9,
      turfHomeStraight: 412.5,
      dirtLapLength: 1530.0,
      dirtHomeStraight: 410.7,
      clockwise: false,
    ),
    '京都': (
      turfLapLength: 1894.3,
      turfHomeStraight: 403.7,
      dirtLapLength: 1607.6,
      dirtHomeStraight: 329.1,
      clockwise: true,
    ),
    '阪神': (
      turfLapLength: 2089.0,
      turfHomeStraight: 473.6,
      dirtLapLength: 1517.6,
      dirtHomeStraight: 352.7,
      clockwise: true,
    ),
    '小倉': (
      turfLapLength: 1615.1,
      turfHomeStraight: 293.0,
      dirtLapLength: 1445.4,
      dirtHomeStraight: 291.3,
      clockwise: true,
    ),
  };

  /// 競馬場と芝・ダートから、楕円コースを作る。知らない競馬場のときは京都ダート
  static OvalCourseShape forRace(String venue, String surface) {
    final VenueCourseSize? size = venueSizes[venue];

    if (size == null) {
      return kyotoDirt;
    }

    final bool turf = surface == 'turf';

    final double lapLength = turf ? size.turfLapLength : size.dirtLapLength;

    final double homeStraight = turf ? size.turfHomeStraight : size.dirtHomeStraight;

    return OvalCourseShape(
      lapLength: lapLength,
      straightLength: homeStraight + runOutAfterFinishMeters,
      finishLapPosition: homeStraight,
      clockwise: size.clockwise,
    );
  }

  /// カーブの半径（m）
  double get turnRadius => (lapLength - 2 * straightLength) / (2 * math.pi);

  /// カーブ1つ分の長さ（m）
  double get _turnLength => math.pi * turnRadius;

  /// 1周の位置から、コース上の点を求める
  /// laneOffset は内ラチからの外側への距離（m）
  CoursePoint pointAtLap(double lapPosition, {double laneOffset = 0}) {
    final double p = lapPosition % lapLength;
    final double halfStraight = straightLength / 2;
    final double r = turnRadius;

    Offset base;
    double heading;

    if (p < straightLength) {
      // ホームストレッチ（下・右から左）
      base = Offset(halfStraight - p, r);
      heading = math.pi;
    } else if (p < straightLength + _turnLength) {
      // 1〜2コーナー（左のカーブ）
      final double theta = math.pi / 2 + (p - straightLength) / r;
      base = Offset(-halfStraight + r * math.cos(theta), r * math.sin(theta));
      heading = theta + math.pi / 2;
    } else if (p < 2 * straightLength + _turnLength) {
      // 向こう正面（上・左から右）
      final double s = p - straightLength - _turnLength;
      base = Offset(-halfStraight + s, -r);
      heading = 0;
    } else {
      // 3〜4コーナー（右のカーブ）
      final double theta = 3 * math.pi / 2 + (p - 2 * straightLength - _turnLength) / r;
      base = Offset(halfStraight + r * math.cos(theta), r * math.sin(theta));
      heading = theta + math.pi / 2;
    }

    // 進む向きに対して外側（コースの外）を向く向き。内ラチから laneOffset だけ外へずらす
    final Offset outward = Offset(math.sin(heading), -math.cos(heading));

    final Offset position = base + outward * laneOffset;

    if (clockwise) {
      return CoursePoint(position, heading);
    }

    // 左回りは、右回りの形を左右に裏返す（向きも左右に裏返す）
    return CoursePoint(Offset(-position.dx, position.dy), math.pi - heading);
  }

  /// レースのスタートからの距離から、コース上の点を求める
  CoursePoint pointForRace(double distanceFromStart, double raceDistance, {double laneOffset = 0}) {
    final double lapPosition = finishLapPosition - (raceDistance - distanceFromStart);
    return pointAtLap(lapPosition, laneOffset: laneOffset);
  }

  /// コースの線（ラチなど）を描くための Path。
  /// [lengthMeters] を渡すと、1周の位置 [fromLap] からその長さの分だけの線にする（芝スタートの区間など）
  Path buildLanePath(double laneOffset, {int samples = 400, double fromLap = 0, double? lengthMeters}) {
    final double length = lengthMeters ?? lapLength;
    final Path path = Path();
    for (int i = 0; i <= samples; i++) {
      final Offset point = pointAtLap(fromLap + length * i / samples, laneOffset: laneOffset).position;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    if (lengthMeters == null) {
      path.close();
    }
    return path;
  }

  /// レースのスタート地点の、1周の位置（m）
  double startLapPosition(double raceDistance) => finishLapPosition - raceDistance;

  /// コース全体が入る四角形（m）
  Rect bounds({double margin = 0}) {
    final double halfWidth = straightLength / 2 + turnRadius + margin;
    final double halfHeight = turnRadius + margin;
    return Rect.fromLTRB(-halfWidth, -halfHeight, halfWidth, halfHeight);
  }
}
