import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../data/race_api.dart';
import '../models/race_replay.dart';
import '../models/race_search.dart';
import '../replay/course_shape.dart';
import '../replay/position_calculator.dart';
import '../utility/functions.dart';
import 'parts/horse_rank_bar.dart';

/// 平面の楕円コースで、枠の色の丸を走らせる画面
class FlatCourseScreen extends HookConsumerWidget {
  const FlatCourseScreen({super.key, this.request});

  /// 再生するレース（ホームの一覧から選んだとき）。null ならお試しの桃山S（assets の JSON）
  final ReplayRequest? request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // レースの画面は横向きで見せる（閉じたら縦向きに戻る）
    useLandscapeOrientation();

    final ValueNotifier<String> assetPath = useState(fullRaceAssetPath);

    final ReplayRequest? apiRequest = request;

    final AsyncValue<RaceReplay> raceAsync = apiRequest != null
        ? ref.watch(apiRaceReplayProvider(apiRequest.race))
        : ref.watch(raceReplayProvider(assetPath.value));

    // 右の操作パネルに置く操作（データの切り替えと、戻るボタン）
    final Widget headerActions = Column(
      mainAxisSize: MainAxisSize.min,

      crossAxisAlignment: CrossAxisAlignment.stretch,

      children: <Widget>[
        // 全データ／最低限の切り替えは、お試しの桃山Sのときだけ
        if (apiRequest == null)
          SegmentedButton<String>(
            segments: const <ButtonSegment<String>>[
              ButtonSegment<String>(value: fullRaceAssetPath, label: Text('全データ')),

              ButtonSegment<String>(value: minimumRaceAssetPath, label: Text('最低限')),
            ],

            selected: <String>{assetPath.value},

            showSelectedIcon: false,

            style: const ButtonStyle(visualDensity: VisualDensity.compact),

            onSelectionChanged: (Set<String> selection) => assetPath.value = selection.first,
          ),

        // 前の画面（一覧）へ戻る
        Align(
          alignment: Alignment.centerLeft,

          child: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),
        ),
      ],
    );

    // 読み込み中・失敗のときも、右の操作パネルは出しておく
    Widget messageView(Widget message) {
      return SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: <Widget>[
            Expanded(
              flex: _RaceReplayView.courseFlex,

              child: Center(child: message),
            ),

            Expanded(
              child: Container(
                margin: const EdgeInsets.all(8),

                padding: const EdgeInsets.all(8),

                decoration: BoxDecoration(color: _RaceReplayView.panelColor, borderRadius: BorderRadius.circular(12)),

                child: SingleChildScrollView(child: headerActions),
              ),
            ),
          ],
        ),
      );
    }

    // 画面の縦が狭いので、上のバーはやめて、操作は右にまとめる
    return Scaffold(
      // 画面の端（ステータスバーの下など）も、コースの芝と同じ色にする
      backgroundColor: _FlatCoursePainter.infieldColor,

      body: raceAsync.when(
        loading: () => messageView(const CircularProgressIndicator()),

        error: (Object error, StackTrace stack) => messageView(Text('読み込みに失敗しました\n$error')),

        // レース（またはお試しのデータ）が変わったら、再生の状態を作り直す（key を変えると新しく作られる）
        data: (RaceReplay race) => _RaceReplayView(
              key: ValueKey<Object>(apiRequest?.race ?? assetPath.value),
              race: race,
              headerActions: headerActions,
              // 馬から探したときは、その馬の列を白い枠で囲む
              blackHorseNumber: race.horseNumberOf(apiRequest?.blackHorseName),
            ),
      ),
    );
  }
}

/////////////////////////////////////////////

class _RaceReplayView extends HookWidget {
  const _RaceReplayView({super.key, required this.race, required this.headerActions, this.blackHorseNumber});

  final RaceReplay race;

  /// 馬から探したときの馬の馬番（馬番の列で白い枠で囲む）。null なら囲まない
  final int? blackHorseNumber;

  /// 右の操作パネルに置く操作（データの切り替えと、戻るボタン）
  final Widget headerActions;

  /// 重ねる操作パネルの色（薄い黒。下のコースが透けて見える）
  static final Color panelColor = Colors.black.withValues(alpha: 0.3);

  /// ゴール後も走らせておく時間（秒）
  static const double afterFinishSeconds = 3;

  /// 画面の横幅の分け方：コース（左）
  static const int courseFlex = 3;

  /// コースの拡大：一番小さいとき（コース全体が見える大きさ）
  static const double minimumZoom = 1;

  /// コースの拡大：一番大きいとき（8倍）
  static const double maximumZoom = 8;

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

    // コースの拡大の具合（2本指で広げたとき）。拡大に合わせて、玉の大きさや線の太さを描き直す
    final TransformationController zoomController = useTransformationController();

    useListenable(zoomController);

    final double zoom = zoomController.value.getMaxScaleOnAxis();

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

    final BoxDecoration panelDecoration = BoxDecoration(color: panelColor, borderRadius: BorderRadius.circular(12));

    final TextTheme textTheme = Theme.of(context).textTheme;

    // 馬番 → 今の順位（進んだ距離の順。タイムのない馬は入らない）
    final List<HorseTrack> standings = tracks.toList()
      ..sort((HorseTrack a, HorseTrack b) => b.distanceAt(currentSeconds).compareTo(a.distanceAt(currentSeconds)));

    final Map<int, int> currentRanks = <int, int>{
      for (int i = 0; i < standings.length; i++) standings[i].horse.horseNumber: i + 1,
    };

    // 馬番 → 最終順位（着順）
    final Map<int, int> finalRanks = <int, int>{
      for (final HorseResult horse in race.horses) horse.horseNumber: horse.finishingPosition,
    };

    final List<int> horseNumbers = race.horses.map((HorseResult horse) => horse.horseNumber).toList()..sort();

    // コースは左に全部見えるように描いて、操作は右の4分の1にまとめる
    return SafeArea(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,

        children: <Widget>[
          // 左：コースを全体に描いて、上に馬番の列を半透明で重ねる
          Expanded(
            flex: courseFlex,

            child: Stack(
              children: <Widget>[
                // コース（2本指で広げると拡大、1本指でずらせる、2回タップで等倍に戻す）
                Positioned.fill(
                  child: GestureDetector(
                    onDoubleTap: () => zoomController.value = Matrix4.identity(),

                    child: InteractiveViewer(
                      transformationController: zoomController,

                      minScale: minimumZoom,

                      maxScale: maximumZoom,

                      child: SizedBox.expand(
                        child: CustomPaint(
                          painter: _FlatCoursePainter(
                            course: course,

                            tracks: tracks,

                            lanePlan: lanePlan,

                            raceDistance: race.distanceMeters.toDouble(),

                            currentSeconds: currentSeconds,

                            numberOfHorses: race.horses.length,

                            zoom: zoom,

                            turf: race.surface == 'turf',

                            turfStartMeters: OvalCourseShape.turfStartMetersFor(
                              race.venue,
                              race.distanceMeters,
                              race.surface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 馬番の列（3Dと同じ形。押しても何も起きない）
                Positioned(
                  left: 8,

                  top: 8,

                  right: 0,

                  child: Container(
                    decoration: panelDecoration,

                    child: HorseRankBar(
                      horseNumbers: horseNumbers,

                      numberOfHorses: race.horses.length,

                      currentRanks: currentRanks,

                      horseNames: <int, String>{
                        for (final HorseResult horse in race.horses) horse.horseNumber: horse.name,
                      },

                      finalRanks: finalRanks,

                      blackHorseNumber: blackHorseNumber,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 右：操作パネル
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(8),

              padding: const EdgeInsets.all(8),

              decoration: panelDecoration,

              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,

                  children: <Widget>[
                    // レース名
                    Text(
                      '${race.raceDate}\n${race.venue}${race.raceNumber}R ${race.raceName}\n'
                      '$surfaceLabel${race.distanceMeters}m$conditionLabel',
                      style: textTheme.titleSmall,
                    ),

                    const SizedBox(height: 4),

                    // 1〜3着（1頭1行）
                    for (final HorseResult horse in topThree)
                      Text(
                        '${horse.finishingPosition}着 ${horse.horseNumber} ${horse.name}（${horse.finishTime}）',
                        style: textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),

                    const SizedBox(height: 8),

                    // データの切り替えと、3D画面へ
                    headerActions,

                    const Divider(),

                    // 再生・最初から
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton(
                            onPressed: playing.value ? pause : play,
                            child: Text(playing.value ? '一時停止' : '再生'),
                          ),
                        ),

                        const SizedBox(width: 4),

                        Expanded(
                          child: OutlinedButton(onPressed: reset, child: const Text('最初から')),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // 速さ
                    SegmentedButton<double>(
                      segments: const <ButtonSegment<double>>[
                        ButtonSegment<double>(value: 1, label: Text('×1')),
                        ButtonSegment<double>(value: 2, label: Text('×2')),
                        ButtonSegment<double>(value: 4, label: Text('×4')),
                        ButtonSegment<double>(value: 8, label: Text('×8')),
                      ],

                      selected: <double>{playbackSpeed.value},

                      showSelectedIcon: false,

                      style: const ButtonStyle(visualDensity: VisualDensity.compact),

                      onSelectionChanged: (Set<double> selection) => changeSpeed(selection.first),
                    ),

                    // 再生位置
                    Slider(value: progress, onChanged: seek),

                    Text('${currentSeconds.toStringAsFixed(1)} 秒', textAlign: TextAlign.right),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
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
    required this.zoom,
    required this.turf,
    required this.turfStartMeters,
  });

  final OvalCourseShape course;

  final List<HorseTrack> tracks;

  /// 全馬の内外の位置
  final RaceLanePlan lanePlan;

  final double raceDistance;

  final double currentSeconds;

  final int numberOfHorses;

  /// コースの拡大の具合（1 がそのまま）
  final double zoom;

  /// 芝のレースなら true（走路を芝の色で塗る）。false はダート
  final bool turf;

  /// 芝スタートのダート戦で、スタートから芝の上を走る距離（m）。それ以外は 0
  final double turfStartMeters;

  /// 芝の走路の色（内馬場の芝と区別できるように、少し明るい緑）
  static const Color turfTrackColor = Color(0xFF66AD47);

  /// ダートの走路の色
  static const Color dirtTrackColor = Color(0xFFB08850);

  /// コースの幅（m）。見やすくするため実際より太くしている
  static const double trackWidthMeters = 60;

  /// 内外の位置を計算するときの走路の幅（m）。3D画面と同じ実際に近い幅
  static const double realTrackWidthMeters = 25;

  /// 内馬場の芝の色
  static const Color infieldColor = Color(0xFF3E7D3A);

  /// 馬の丸の半径（m）
  static const double horseRadiusMeters = 1.4;

  /// 馬の丸の最小の半径（画面の点の数）
  static const double minimumHorseRadiusPixels = 6;

  @override
  void paint(Canvas canvas, Size size) {
    // 内馬場の芝
    canvas.drawRect(Offset.zero & size, Paint()..color = infieldColor);

    final Rect bounds = course.bounds(margin: trackWidthMeters + 10);

    final double scale = math.min(size.width / bounds.width, size.height / bounds.height);

    // 拡大したあとの、1m が画面の点いくつになるか（線の太さや玉の大きさを、拡大しても同じ見た目にするため）
    final double screenScale = scale * zoom;

    canvas.save();

    canvas.translate(size.width / 2, size.height / 2);

    canvas.scale(scale);

    canvas.translate(-bounds.center.dx, -bounds.center.dy);

    // 走路（芝は明るい緑、ダートは砂の色）
    canvas.drawPath(
      course.buildLanePath(trackWidthMeters / 2),
      Paint()
        ..color = turf ? turfTrackColor : dirtTrackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = trackWidthMeters,
    );

    // 芝スタートのダート戦は、スタートから芝の区間だけ緑で塗り重ねる
    if (turfStartMeters > 0) {
      canvas.drawPath(
        course.buildLanePath(
          trackWidthMeters / 2,
          samples: 40,
          fromLap: course.startLapPosition(raceDistance),
          lengthMeters: turfStartMeters,
        ),
        Paint()
          ..color = turfTrackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = trackWidthMeters,
      );
    }

    // 内ラチと外ラチ
    final Paint railPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / screenScale;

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
        ..strokeWidth = 3 / screenScale,
    );

    // 馬（後ろの馬から描いて、前の馬を上に重ねる）
    final double radius = math.max(horseRadiusMeters, minimumHorseRadiusPixels / screenScale);

    final List<HorseTrack> runners = tracks.toList()
      ..sort((HorseTrack a, HorseTrack b) => a.distanceAt(currentSeconds).compareTo(b.distanceAt(currentSeconds)));

    for (final HorseTrack track in runners) {
      final int horseNumber = track.horse.horseNumber;

      // 実際に近い幅で計算した位置を、太く描いたコースの幅に合わせて広げる
      final double laneOffset = lanePlan.laneAt(horseNumber, currentSeconds) * trackWidthMeters / realTrackWidthMeters;

      final double distance = track.distanceAt(currentSeconds);

      final Offset point = course.pointForRace(distance, raceDistance, laneOffset: laneOffset).position;

      final int frame = frameNumberOf(horseNumber, numberOfHorses);

      canvas.drawCircle(point, radius, Paint()..color = frameColorOf(frame));

      canvas.drawCircle(
        point,
        radius,
        Paint()
          ..color = Colors.black54
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 / screenScale,
      );

      final TextPainter textPainter = TextPainter(
        text: TextSpan(
          text: '$horseNumber',
          style: TextStyle(color: frameTextColorOf(frame), fontSize: radius * 1.2, fontWeight: FontWeight.bold),
        ),

        textDirection: TextDirection.ltr,
      )..layout();

      textPainter.paint(canvas, point - Offset(textPainter.width / 2, textPainter.height / 2));
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FlatCoursePainter oldDelegate) =>
      oldDelegate.currentSeconds != currentSeconds || oldDelegate.tracks != tracks || oldDelegate.zoom != zoom;
}
