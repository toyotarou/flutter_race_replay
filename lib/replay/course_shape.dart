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

/// 直線2本と半円2つでできた楕円コース（右回り）
///
/// 1周の位置（lapPosition）は、4コーナーを抜けてホームストレッチに入る所が 0。
/// ホームストレッチは下側で、右から左へ走る。
class OvalCourseShape {
  const OvalCourseShape({required this.lapLength, required this.straightLength, required this.finishLapPosition});

  /// 1周の長さ（m）
  final double lapLength;

  /// 直線1本の長さ（m）
  final double straightLength;

  /// ゴール板の位置（4コーナーを抜けてからの距離・m）
  final double finishLapPosition;

  /// 京都ダート（1周 1607.6m・直線 329m）を楕円に置きかえたもの
  static const OvalCourseShape kyotoDirt = OvalCourseShape(
    lapLength: 1607.6,
    straightLength: 420,
    finishLapPosition: 329,
  );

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

    final Offset outward = Offset(math.sin(heading), -math.cos(heading));
    return CoursePoint(base + outward * laneOffset, heading);
  }

  /// レースのスタートからの距離から、コース上の点を求める
  CoursePoint pointForRace(double distanceFromStart, double raceDistance, {double laneOffset = 0}) {
    final double lapPosition = finishLapPosition - (raceDistance - distanceFromStart);
    return pointAtLap(lapPosition, laneOffset: laneOffset);
  }

  /// コースの線（ラチなど）を描くための Path
  Path buildLanePath(double laneOffset, {int samples = 400}) {
    final Path path = Path();
    for (int i = 0; i <= samples; i++) {
      final Offset point = pointAtLap(lapLength * i / samples, laneOffset: laneOffset).position;
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    return path;
  }

  /// コース全体が入る四角形（m）
  Rect bounds({double margin = 0}) {
    final double halfWidth = straightLength / 2 + turnRadius + margin;
    final double halfHeight = turnRadius + margin;
    return Rect.fromLTRB(-halfWidth, -halfHeight, halfWidth, halfHeight);
  }
}
