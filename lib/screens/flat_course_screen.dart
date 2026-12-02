import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// ignore: implementation_imports, depend_on_referenced_packages
import 'package:riverpod/src/providers/future_provider.dart';

import '../models/race_replay.dart';
import '../replay/course_shape.dart';
import '../replay/position_calculator.dart';

/// 全データのレース
const String fullRaceAssetPath = 'assets/races/kyoto_20260530_race10.json';

/// 最低限データのレース（必須の項目＋表示用の馬名・着順だけ）
const String minimumRaceAssetPath = 'assets/races/kyoto_20260530_race10_minimum.json';

/// レースのデータを読み込む（ファイルごと）
final FutureProviderFamily<RaceReplay, String> raceReplayProvider = FutureProvider.family<RaceReplay, String>((
  Ref ref,
  String assetPath,
) async {
  final String text = await rootBundle.loadString(assetPath);

  // ignore: always_specify_types
  final json = jsonDecode(text);

  if (json is! Map<String, dynamic>) {
    throw const FormatException('レースのデータの形が正しくありません');
  }

  return RaceReplay.fromJson(json);
});

/////////////////////////////////////////////

/// A：平面の楕円コースで、色付きの丸を走らせる画面
class FlatCourseScreen extends HookConsumerWidget {
  const FlatCourseScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ValueNotifier<String> assetPath = useState(fullRaceAssetPath);

    final AsyncValue<RaceReplay> raceAsync = ref.watch(raceReplayProvider(assetPath.value));

    // 上の右側に置く操作（データの切り替えと、3D画面へ）
    final Widget headerActions = Row(
      mainAxisSize: MainAxisSize.min,

      children: <Widget>[
        SegmentedButton<String>(
          segments: const <ButtonSegment<String>>[
            // ignore: always_specify_types
            ButtonSegment(value: fullRaceAssetPath, label: Text('全データ')),

            // ignore: always_specify_types
            ButtonSegment(value: minimumRaceAssetPath, label: Text('最低限データ')),
          ],

          selected: <String>{assetPath.value},

          showSelectedIcon: false,

          onSelectionChanged: (Set<String> selection) => assetPath.value = selection.first,
        ),

        const SizedBox(width: 8),

        TextButton(onPressed: () => context.push('/race3d'), child: const Text('3D再生')),

        TextButton(onPressed: () => context.push('/model'), child: const Text('3D確認')),
      ],
    );

    // 読み込み中・失敗のときも、上の操作は出しておく
    Widget messageView(Widget message) {
      return Stack(
        children: <Widget>[
          Positioned.fill(child: Center(child: message)),

          SafeArea(
            child: Align(
              alignment: Alignment.topRight,

              child: Padding(
                padding: const EdgeInsets.all(8),

                child: Container(
                  padding: const EdgeInsets.all(4),

                  decoration: BoxDecoration(color: _RaceReplayView.panelColor, borderRadius: BorderRadius.circular(12)),

                  child: headerActions,
                ),
              ),
            ),
          ),
        ],
      );
    }

    // 画面の縦が狭いので、上のバーはやめて、操作はレースの上に重ねる
    return Scaffold(
      body: raceAsync.when(
        loading: () => messageView(const CircularProgressIndicator()),

        error: (Object error, StackTrace stack) => messageView(Text('読み込みに失敗しました\n$error')),

        data: (RaceReplay race) =>
            // ignore: always_specify_types
            _RaceReplayView(key: ValueKey(assetPath.value), race: race, headerActions: headerActions),
      ),
    );
  }
}

/////////////////////////////////////////////

class _RaceReplayView extends HookWidget {
  const _RaceReplayView({super.key, required this.race, required this.headerActions});

  final RaceReplay race;

  /// 上の右側に置く操作（データの切り替えと、3D画面へ）
  final Widget headerActions;

  /// 重ねる操作パネルの色（下のコースが少し透ける）
  static final Color panelColor = Colors.white.withValues(alpha: 0.75);

  /// ゴール後も走らせておく時間（秒）
  static const double afterFinishSeconds = 3;

  @override
  Widget build(BuildContext context) {
    final List<HorseTrack> tracks = useMemoized(() => RacePositionCalculator.build(race), <Object?>[race]);

    final double endSeconds = tracks.isEmpty
        ? 1.0
        : tracks.map((HorseTrack track) => track.finishTime).reduce(math.max) + afterFinishSeconds;

    // レースの競馬場と芝・ダートから、コースの形を決める
    final OvalCourseShape course = OvalCourseShape.forRace(race.venue, race.surface);

    // 全馬の内外の位置（3D画面と同じ計算。実際に近い幅で計算して、描くときに広げる）
    final RaceLanePlan lanePlan = useMemoized(
      () => RaceLanePlan.build(
        tracks: tracks,

        numberOfHorses: race.horses.length,

        raceDistance: race.distanceMeters.toDouble(),

        homeStretchMeters: course.finishLapPosition,

        trackWidthMeters: _FlatCoursePainter.realTrackWidthMeters,

        endSeconds: endSeconds,
      ),
      <Object?>[tracks],
    );

    final AnimationController controller = useAnimationController(
      duration: Duration(milliseconds: (endSeconds * 1000).round()),
    );

    final double progress = useAnimation(controller);

    final ValueNotifier<bool> playing = useState(false);

    final ValueNotifier<double> playbackSpeed = useState(1.0);

    useEffect(() {
      void onStatus(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          playing.value = false;
        }
      }

      controller.addStatusListener(onStatus);

      return () => controller.removeStatusListener(onStatus);
    }, <Object?>[controller]);

    void play() {
      if (controller.value >= 1) {
        controller.value = 0;
      }

      controller.forward();

      playing.value = true;
    }

    void pause() {
      controller.stop();

      playing.value = false;
    }

    void reset() {
      controller.stop();

      controller.value = 0;

      playing.value = false;
    }

    void seek(double value) {
      controller.stop();

      controller.value = value;

      playing.value = false;
    }

    void changeSpeed(double speed) {
      playbackSpeed.value = speed;

      controller.duration = Duration(milliseconds: (endSeconds * 1000 / speed).round());

      if (playing.value) {
        controller.forward();
      }
    }

    final double currentSeconds = progress * endSeconds;

    final String surfaceLabel = race.surface == 'dirt'
        ? 'ダ'
        : race.surface == 'turf'
        ? '芝'
        : '';

    final String conditionLabel = race.trackCondition.isEmpty ? '' : '・${race.trackCondition}';

    // 1〜3着
    final List<HorseResult> topThree =
        race.horses.where((HorseResult horse) => horse.finishingPosition >= 1 && horse.finishingPosition <= 3).toList()
          ..sort((HorseResult a, HorseResult b) => a.finishingPosition.compareTo(b.finishingPosition));

    final String topThreeLabel = topThree
        .map(
          (HorseResult horse) =>
              '${horse.finishingPosition}着 '
              '${horse.horseNumber} ${horse.name}（${horse.finishTime}）',
        )
        .join('　');

    final BoxDecoration panelDecoration = BoxDecoration(color: panelColor, borderRadius: BorderRadius.circular(12));

    // コースを画面いっぱいに描いて、操作は上と下に重ねる
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: CustomPaint(
            painter: _FlatCoursePainter(
              // course: OvalCourseShape.kyotoDirt,
              // course: OvalCourseShape.forRace(race.venue, race.surface),
              course: course,

              tracks: tracks,

              lanePlan: lanePlan,

              raceDistance: race.distanceMeters.toDouble(),

              currentSeconds: currentSeconds,

              numberOfHorses: race.horses.length,
            ),
          ),
        ),

        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),

            child: Column(
              children: <Widget>[
                // 上：レース名・1〜3着・操作
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),

                  decoration: panelDecoration,

                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,

                          mainAxisSize: MainAxisSize.min,

                          children: <Widget>[
                            Text(
                              '${race.raceDate} ${race.venue}${race.raceNumber}R ${race.raceName}'
                              '（$surfaceLabel${race.distanceMeters}m$conditionLabel）',
                              style: Theme.of(context).textTheme.titleSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),

                            if (topThreeLabel.isNotEmpty)
                              Text(
                                topThreeLabel,
                                style: Theme.of(context).textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(width: 8),

                      headerActions,
                    ],
                  ),
                ),

                const Spacer(),

                // 下：再生の操作
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),

                  decoration: panelDecoration,

                  child: Row(
                    children: <Widget>[
                      FilledButton(onPressed: playing.value ? pause : play, child: Text(playing.value ? '一時停止' : '再生')),

                      const SizedBox(width: 8),

                      OutlinedButton(onPressed: reset, child: const Text('最初から')),

                      const SizedBox(width: 8),

                      SegmentedButton<double>(
                        segments: const <ButtonSegment<double>>[
                          // ignore: always_specify_types
                          ButtonSegment(value: 1, label: Text('×1')),

                          // ignore: always_specify_types
                          ButtonSegment(value: 2, label: Text('×2')),

                          // ignore: always_specify_types
                          ButtonSegment(value: 4, label: Text('×4')),

                          // ignore: always_specify_types
                          ButtonSegment(value: 8, label: Text('×8')),
                        ],

                        selected: <double>{playbackSpeed.value},

                        showSelectedIcon: false,

                        onSelectionChanged: (Set<double> selection) => changeSpeed(selection.first),
                      ),

                      Expanded(
                        child: Slider(value: progress, onChanged: seek),
                      ),

                      SizedBox(
                        width: 80,
                        child: Text('${currentSeconds.toStringAsFixed(1)} 秒', textAlign: TextAlign.right),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/////////////////////////////////////////////

class _FlatCoursePainter extends CustomPainter {
  _FlatCoursePainter({
    required this.course,
    required this.tracks,
    required this.lanePlan,
    required this.raceDistance,
    required this.currentSeconds,
    required this.numberOfHorses,
  });

  final OvalCourseShape course;

  final List<HorseTrack> tracks;

  /// 全馬の内外の位置
  final RaceLanePlan lanePlan;

  final double raceDistance;

  final double currentSeconds;

  final int numberOfHorses;

  /// コースの幅（m）。見やすくするため実際より太くしている
  static const double trackWidthMeters = 60;

  /// 内外の位置を計算するときの走路の幅（m）。3D画面と同じ実際に近い幅
  static const double realTrackWidthMeters = 25;

  /// 馬の丸の半径（m）
  static const double horseRadiusMeters = 1.4;

  /// 馬の丸の最小の半径（画面の点の数）
  static const double minimumHorseRadiusPixels = 6;

  @override
  void paint(Canvas canvas, Size size) {
    // 内馬場の芝
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF3E7D3A));

    final Rect bounds = course.bounds(margin: trackWidthMeters + 10);

    final double scale = math.min(size.width / bounds.width, size.height / bounds.height);

    canvas.save();

    canvas.translate(size.width / 2, size.height / 2);

    canvas.scale(scale);

    canvas.translate(-bounds.center.dx, -bounds.center.dy);

    // ダートの走路
    canvas.drawPath(
      course.buildLanePath(trackWidthMeters / 2),
      Paint()
        ..color = const Color(0xFFB08850)
        ..style = PaintingStyle.stroke
        ..strokeWidth = trackWidthMeters,
    );

    // 内ラチと外ラチ
    final Paint railPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / scale;

    canvas.drawPath(course.buildLanePath(0), railPaint);

    canvas.drawPath(course.buildLanePath(trackWidthMeters), railPaint);

    // ゴール板
    final Offset finishInner = course.pointAtLap(course.finishLapPosition).position;

    final Offset finishOuter = course.pointAtLap(course.finishLapPosition, laneOffset: trackWidthMeters).position;

    canvas.drawLine(
      finishInner,

      finishOuter,

      Paint()
        ..color = Colors.red
        ..strokeWidth = 3 / scale,
    );

    // 馬（後ろの馬から描いて、前の馬を上に重ねる）
    final double radius = math.max(horseRadiusMeters, minimumHorseRadiusPixels / scale);

    final List<HorseTrack> runners = tracks.toList()
      ..sort((HorseTrack a, HorseTrack b) => a.distanceAt(currentSeconds).compareTo(b.distanceAt(currentSeconds)));

    for (final HorseTrack track in runners) {
      final int horseNumber = track.horse.horseNumber;

      // final double laneOffset = _laneOffsetFor(horseNumber);
      // 実際に近い幅で計算した位置を、太く描いたコースの幅に合わせて広げる
      final double laneOffset = lanePlan.laneAt(horseNumber, currentSeconds) * trackWidthMeters / realTrackWidthMeters;

      final double distance = track.distanceAt(currentSeconds);

      final Offset point = course.pointForRace(distance, raceDistance, laneOffset: laneOffset).position;

      final int frame = _frameNumber(horseNumber, numberOfHorses);

      canvas.drawCircle(point, radius, Paint()..color = _frameColor(frame));

      canvas.drawCircle(
        point,
        radius,
        Paint()
          ..color = Colors.black54
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 / scale,
      );

      final TextPainter textPainter = TextPainter(
        text: TextSpan(
          text: '$horseNumber',
          style: TextStyle(color: _frameTextColor(frame), fontSize: radius * 1.2, fontWeight: FontWeight.bold),
        ),

        textDirection: TextDirection.ltr,
      )..layout();

      textPainter.paint(canvas, point - Offset(textPainter.width / 2, textPainter.height / 2));
    }

    canvas.restore();
  }

  // 馬番ごとに走る位置（内ラチからの距離）を固定する。仮の置き方
  // （RaceLanePlan で内外の位置を決めるようにしたので、使わなくなった）
  // double _laneOffsetFor(int horseNumber) {
  //   const double innerMargin = 3.0;
  //
  //   const double outerMargin = 3.0;
  //
  //   const double usableWidth = trackWidthMeters - innerMargin - outerMargin;
  //
  //   final double step = usableWidth / math.max(numberOfHorses - 1, 1);
  //
  //   return innerMargin + (horseNumber - 1) * step;
  // }

  @override
  bool shouldRepaint(covariant _FlatCoursePainter oldDelegate) =>
      oldDelegate.currentSeconds != currentSeconds || oldDelegate.tracks != tracks;
}

/////////////////////////////////////////////

/// 馬番から枠番を求める（JRA の決め方。18頭立ては未対応）
int _frameNumber(int horseNumber, int numberOfHorses) {
  if (numberOfHorses <= 8) {
    return horseNumber.clamp(1, 8);
  }

  final int singleFrames = math.max(16 - numberOfHorses, 0);

  if (horseNumber <= singleFrames) {
    return horseNumber;
  }

  final int frame = singleFrames + ((horseNumber - singleFrames + 1) ~/ 2);

  return frame.clamp(1, 8);
}

/////////////////////////////////////////////

/// 枠の色
Color _frameColor(int frame) {
  switch (frame) {
    case 1:
      return const Color(0xFFFFFFFF);
    case 2:
      return const Color(0xFF222222);
    case 3:
      return const Color(0xFFE53935);
    case 4:
      return const Color(0xFF1E88E5);
    case 5:
      return const Color(0xFFFDD835);
    case 6:
      return const Color(0xFF43A047);
    case 7:
      return const Color(0xFFFB8C00);
    default:
      return const Color(0xFFF48FB1);
  }
}

/////////////////////////////////////////////

/// 枠の色の上に乗せる文字の色
Color _frameTextColor(int frame) {
  switch (frame) {
    case 1:
    case 5:
    case 8:
      return Colors.black;
    default:
      return Colors.white;
  }
}
