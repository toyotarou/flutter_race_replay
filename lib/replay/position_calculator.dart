import 'dart:math' as math;

import '../models/race_replay.dart';

/// 1頭分の「時刻（秒）→ スタートからの距離（m）」
class HorseTrack {
  factory HorseTrack.fromCheckpoints(HorseResult horse, List<double> times, List<double> distances) {
    return HorseTrack._(horse, times, distances, _monotoneSlopes(times, distances));
  }

  HorseTrack._(this.horse, this.checkpointTimes, this.checkpointDistances, this._slopes);

  final HorseResult horse;
  final List<double> checkpointTimes;
  final List<double> checkpointDistances;
  final List<double> _slopes;

  /// ゴールした時刻（秒）
  double get finishTime => checkpointTimes.last;

  /// ゴールの距離（m）
  double get finishDistance => checkpointDistances.last;

  /// 時刻 t（秒）のときの、スタートからの距離（m）
  double distanceAt(double t) {
    if (t <= checkpointTimes.first) {
      return checkpointDistances.first;
    }

    // ゴール後は、ゴール時の速さのまま少し走り抜ける
    if (t >= finishTime) {
      return finishDistance + _slopes.last * (t - finishTime);
    }

    int i = 0;
    while (i < checkpointTimes.length - 2 && t > checkpointTimes[i + 1]) {
      i++;
    }

    final double t0 = checkpointTimes[i];
    final double t1 = checkpointTimes[i + 1];
    final double d0 = checkpointDistances[i];
    final double d1 = checkpointDistances[i + 1];
    final double h = t1 - t0;
    final double s = (t - t0) / h;
    final double s2 = s * s;
    final double s3 = s2 * s;
    final double h00 = 2 * s3 - 3 * s2 + 1;
    final double h10 = s3 - 2 * s2 + s;
    final double h01 = -2 * s3 + 3 * s2;
    final double h11 = s3 - s2;
    return h00 * d0 + h10 * h * _slopes[i] + h01 * d1 + h11 * h * _slopes[i + 1];
  }
}

/////////////////////////////

/// 点と点を、逆走しない滑らかな線でつなぐための傾き（PCHIP）
List<double> _monotoneSlopes(List<double> t, List<double> d) {
  final int n = t.length;
  final List<double> h = List<double>.generate(n - 1, (int i) => t[i + 1] - t[i]);
  final List<double> delta = List<double>.generate(n - 1, (int i) => (d[i + 1] - d[i]) / h[i]);
  final List<double> slopes = List<double>.filled(n, 0);

  // スタートは速さ0から加速する
  slopes[0] = 0;
  // ゴールは最後の区間の平均の速さ
  slopes[n - 1] = delta[n - 2];

  for (int i = 1; i < n - 1; i++) {
    if (delta[i - 1] <= 0 || delta[i] <= 0) {
      slopes[i] = 0;
    } else {
      final double w1 = 2 * h[i] + h[i - 1];
      final double w2 = h[i] + 2 * h[i - 1];
      slopes[i] = (w1 + w2) / (w1 / delta[i - 1] + w2 / delta[i]);
    }
  }

  return slopes;
}

/////////////////////////////

/// レースのデータから、全馬の HorseTrack を作る
class RacePositionCalculator {
  /// 上がり3ハロンの距離（m）
  static const double lastStretchMeters = 600;

  /// 1〜4コーナーの位置（ゴールまでの残り距離・m）。仮の値
  static const List<double> cornerMetersBeforeFinish = <double>[1450, 1250, 700, 400];

  /// 点と点の間に最低限あける時間（秒）
  static const double minimumStepSeconds = 0.05;

  /// 同タイムの馬を、着順どおりにずらす時間（秒）
  static const double tieSpacingSeconds = 0.02;

  static List<HorseTrack> build(RaceReplay race) {
    final double totalDistance = race.distanceMeters.toDouble();

    final List<HorseResult> runners = race.horses.where((HorseResult horse) => horse.finishSeconds != null).toList()
      ..sort((HorseResult a, HorseResult b) => a.finishingPosition.compareTo(b.finishingPosition));

    if (runners.isEmpty || totalDistance <= lastStretchMeters) {
      return <HorseTrack>[];
    }

    // ゴールの時刻（同タイムは着順どおりにわずかにずらす）
    final Map<HorseResult, double> finishTimes = <HorseResult, double>{};

    double? previousTime;
    for (final HorseResult horse in runners) {
      double time = horse.finishSeconds!;
      if (previousTime != null && time <= previousTime) {
        time = previousTime + tieSpacingSeconds;
      }
      finishTimes[horse] = time;
      previousTime = time;
    }

    // 残り600m地点の時刻 ＝ 走破タイム − 上がり3ハロン
    final Map<HorseResult, double> lastStretchStartTimes = <HorseResult, double>{};

    for (final HorseResult horse in runners) {
      final double? last3f = horse.last3fSeconds;
      if (last3f == null || last3f <= 0) {
        continue;
      }
      final double time = finishTimes[horse]! - last3f;
      if (time > 0) {
        lastStretchStartTimes[horse] = time;
      }
    }

    // 残り600m地点での、先頭からの遅れ（秒）を順位の順に並べたもの
    final List<double> sortedTimes = lastStretchStartTimes.values.toList()..sort();
    final double? leaderTimeAtLastStretch = sortedTimes.isEmpty ? null : sortedTimes.first;
    final List<double> gapsByRank = sortedTimes.map((double time) => time - sortedTimes.first).toList();

    final double lastStretchDistance = totalDistance - lastStretchMeters;
    final List<HorseTrack> tracks = <HorseTrack>[];

    for (final HorseResult horse in runners) {
      final List<double> times = <double>[0];
      final List<double> distances = <double>[0];
      final double? lastStretchTime = lastStretchStartTimes[horse];

      if (lastStretchTime != null && leaderTimeAtLastStretch != null) {
        // コーナー順位は右詰め（最後の値が4コーナー）で読む
        final List<int> corners = horse.cornerPositions;
        final int firstCornerIndex = 4 - corners.length;
        for (int i = 0; i < corners.length; i++) {
          final int cornerIndex = firstCornerIndex + i;

          if (cornerIndex < 0) {
            continue;
          }

          final double cornerDistance = totalDistance - cornerMetersBeforeFinish[cornerIndex];
          // 残り600mより後ろ（ゴール寄り）のコーナーは、実データを優先して使わない
          if (cornerDistance <= 0 || cornerDistance >= lastStretchDistance) {
            continue;
          }

          // 先頭はスタートから残り600mまで同じ速さで走ったとみなす
          final double leaderTime = leaderTimeAtLastStretch * cornerDistance / lastStretchDistance;
          final int rankIndex = math.min(math.max(corners[i] - 1, 0), gapsByRank.length - 1);
          final double time = leaderTime + gapsByRank[rankIndex];
          if (time <= times.last + minimumStepSeconds) {
            continue;
          }

          if (time >= lastStretchTime - minimumStepSeconds) {
            continue;
          }
          times.add(time);
          distances.add(cornerDistance);
        }
        times.add(lastStretchTime);
        distances.add(lastStretchDistance);
      }

      times.add(finishTimes[horse]!);
      distances.add(totalDistance);
      tracks.add(HorseTrack.fromCheckpoints(horse, times, distances));
    }
    return tracks;
  }
}
