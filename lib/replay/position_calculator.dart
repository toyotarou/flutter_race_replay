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

  /// 1〜4コーナーの位置（ゴールまでの残り距離・m）。
  /// 今は京都ダートに近い仮の値を、どの競馬場・距離でも使っている（競馬場ごとの値にするのは今後）
  static const List<double> cornerMetersBeforeFinish = <double>[1450, 1250, 700, 400];

  /// 点と点の間に最低限あける時間（秒）
  static const double minimumStepSeconds = 0.05;

  /// 同タイムの馬を、着順どおりにずらす時間（秒）
  static const double tieSpacingSeconds = 0.02;

  /// 全馬の進み方を作る。タイムのない馬（取消・中止など）は入らない
  ///
  /// 使う値：走破タイム（ゴールの時刻）・上がり3ハロン（残り600m地点の時刻）・コーナー順位（道中の時刻）。
  /// 道中は「先頭は一定の速さ、ほかの馬は残り600m地点での先頭との差を、コーナー順位の順に割り当てる」とみなす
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

/////////////////////////////

/// 1頭分の、ある時刻の様子（内外の位置を決めるときに使う）
typedef _RunnerState = ({int horseNumber, double distance, double speed});

/// 全馬の「時刻（秒）→ 内ラチからの距離（m）」
///
/// 横の位置のデータはないので、各馬が進んだ距離から、それらしく見えるように決める演出。
/// 0.1秒ごとの位置を最初にまとめて計算しておき、その間をつないで使う。
class RaceLanePlan {
  RaceLanePlan._(this._lanes);

  /// 何秒ごとに位置を計算しておくか
  static const double stepSeconds = 0.1;

  /// 内ラチ沿いを走るときの、内ラチからの距離（m）
  static const double railLaneMeters = 1.5;

  /// 横に並んだときの、馬と馬の間（m）。横1頭分
  static const double laneSpacingMeters = 1.6;

  /// 前後の差がこれより小さいと、横に並んでいるとみなす（m）。約1馬身
  static const double overlapMeters = 2.5;

  /// 道中で、前の馬を抜きにかかって外へ出し始める前後の差（m）
  static const double approachMeters = 4;

  /// 最後の直線で、前の馬を抜きにかかって外へ出し始める前後の差（m）。外へ広がりやすくする
  static const double homeStretchApproachMeters = 10;

  /// スタートしてから、ゲートの位置のまま走る距離（m）
  static const double gateFormationMeters = 50;

  /// スタートしてから、内ラチ側へ寄り終わるまでの距離（m）
  static const double breakAwayMeters = 200;

  /// 内外へ動く速さ（m/秒）。一瞬で飛ばないように
  static const double lateralSpeedMetersPerSecond = 1.5;

  /// ゲートの位置：内ラチからの最初の余白（m）
  static const double gateInnerMarginMeters = 2;

  /// ゲートの位置：外ラチ側の余白（m）
  static const double gateOuterMarginMeters = 3;

  final Map<int, List<double>> _lanes;

  /// 時刻 t（秒）のときの、内ラチからの距離（m）
  double laneAt(int horseNumber, double t) {
    final List<double>? samples = _lanes[horseNumber];

    if (samples == null || samples.isEmpty) {
      return railLaneMeters;
    }

    final double position = t / stepSeconds;

    if (position <= 0) {
      return samples.first;
    }

    if (position >= samples.length - 1) {
      return samples.last;
    }

    final int index = position.floor();

    final double fraction = position - index;

    return samples[index] + (samples[index + 1] - samples[index]) * fraction;
  }

  /// ゲートの位置（馬番の順に、内から外へ並べる）
  static double gateLane(int horseNumber, int numberOfHorses, double trackWidthMeters) {
    final double usableWidth = trackWidthMeters - gateInnerMarginMeters - gateOuterMarginMeters;

    final double step = usableWidth / math.max(numberOfHorses - 1, 1);

    return gateInnerMarginMeters + (horseNumber - 1) * step;
  }

  /// 全馬の内外の位置を計算する
  ///
  /// [homeStretchMeters] は最後の直線の長さ（m）。[trackWidthMeters] は走路の幅（m）。
  static RaceLanePlan build({
    required List<HorseTrack> tracks,
    required int numberOfHorses,
    required double raceDistance,
    required double homeStretchMeters,
    required double trackWidthMeters,
    required double endSeconds,
  }) {
    final Map<int, List<double>> lanes = <int, List<double>>{
      for (final HorseTrack track in tracks) track.horse.horseNumber: <double>[],
    };

    // 今の内外の位置（最初はゲートの位置）
    final Map<int, double> current = <int, double>{
      for (final HorseTrack track in tracks)
        track.horse.horseNumber: gateLane(track.horse.horseNumber, numberOfHorses, trackWidthMeters),
    };

    final double maxLane = trackWidthMeters - railLaneMeters;

    const double maxMove = lateralSpeedMetersPerSecond * stepSeconds;

    final int stepCount = (endSeconds / stepSeconds).ceil() + 1;

    for (int step = 0; step < stepCount; step++) {
      final double t = step * stepSeconds;

      // 前を走っている馬から順に並べる
      final List<_RunnerState> states =
          tracks.map((HorseTrack track) {
            final double distance = track.distanceAt(t);

            final double speed = (track.distanceAt(t + stepSeconds) - distance) / stepSeconds;

            return (horseNumber: track.horse.horseNumber, distance: distance, speed: speed);
          }).toList()..sort((_RunnerState a, _RunnerState b) {
            final int byDistance = b.distance.compareTo(a.distance);

            return byDistance != 0 ? byDistance : a.horseNumber.compareTo(b.horseNumber);
          });

      final Map<int, double> next = <int, double>{};

      for (int i = 0; i < states.length; i++) {
        final _RunnerState runner = states[i];

        final double previous = current[runner.horseNumber]!;

        final double gate = gateLane(runner.horseNumber, numberOfHorses, trackWidthMeters);

        double target;

        if (runner.distance < gateFormationMeters) {
          // スタート直後は、ゲートの位置のまま
          target = gate;
        } else {
          // だんだん内ラチ側へ寄っていく
          final double ratio = math.min(runner.distance / breakAwayMeters, 1);

          final double base = gate * (1 - ratio) + railLaneMeters * ratio;

          final bool onHomeStretch = raceDistance - runner.distance <= homeStretchMeters;

          final double approach = onHomeStretch ? homeStretchApproachMeters : approachMeters;

          double minimum = base;

          // 横に並んでいる馬がいる所は通れない（内外の幅）
          final List<({double from, double to})> blocked = <({double from, double to})>[];

          // 前の馬（もう位置が決まっている馬）
          for (int j = 0; j < i; j++) {
            final _RunnerState ahead = states[j];

            final double aheadLane = next[ahead.horseNumber]!;

            final double gap = ahead.distance - runner.distance;

            if (gap < overlapMeters) {
              blocked.add((from: aheadLane - laneSpacingMeters, to: aheadLane + laneSpacingMeters));

              // もともと外にいたなら、抜き終わるまで外のまま
              if (previous > (current[ahead.horseNumber] ?? aheadLane)) {
                minimum = math.max(minimum, aheadLane + laneSpacingMeters);
              }
            } else if (gap < approach && runner.speed > ahead.speed) {
              // 後ろから速く迫っているときは、前の馬の外へ出す
              minimum = math.max(minimum, aheadLane + laneSpacingMeters);
            }
          }

          // 後ろの馬（まだ位置が決まっていない馬）で、横に並んでいて内側にいる馬
          for (int j = i + 1; j < states.length; j++) {
            final _RunnerState behind = states[j];

            if (runner.distance - behind.distance >= overlapMeters) {
              break;
            }

            final double behindLane = current[behind.horseNumber]!;

            // 抜いた直後は、抜いた馬の外のまま（内へ切れ込まない）
            if (previous > behindLane) {
              minimum = math.max(minimum, behindLane + laneSpacingMeters);
            }
          }

          // 通れない所を避けて、一番内の空いている所を探す
          blocked.sort((({double from, double to}) a, ({double from, double to}) b) => a.from.compareTo(b.from));

          target = minimum;

          for (final ({double from, double to}) range in blocked) {
            if (target > range.from && target < range.to) {
              target = range.to;
            }
          }
        }

        target = target.clamp(railLaneMeters, maxLane);

        // 少しずつ動かす
        final double moved = previous + (target - previous).clamp(-maxMove, maxMove);

        next[runner.horseNumber] = moved;
      }

      for (final MapEntry<int, double> entry in next.entries) {
        current[entry.key] = entry.value;

        lanes[entry.key]!.add(entry.value);
      }
    }

    return RaceLanePlan._(lanes);
  }
}
