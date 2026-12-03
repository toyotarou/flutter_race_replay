import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_scene/scene.dart' as scene3d;
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../data/race_api.dart';
import '../models/race_replay.dart';
import '../models/race_search.dart';
import '../replay/course_shape.dart';
import '../replay/position_calculator.dart';
import '../utility/functions.dart';

/// 走らせる馬の3Dモデル（白馬。黒馬は色を塗りかえて作る）
const String runnerModelSourcePath = 'assets/models/WhiteHorse.glb';

/// 走らせるときに再生する動きの名前
const String runAnimationName = 'Gallop';

/// ダートの走路の見た目（Fragment Shader）
const String dirtMaterialSourcePath = 'assets/materials/dirt_track.fmat';

/// 芝の走路の見た目（Fragment Shader）。地面の芝より明るい緑で、刈り込みの縞を細かくしてある
const String turfTrackMaterialSourcePath = 'assets/materials/turf_track.fmat';

/// 芝（地面）の見た目（Fragment Shader）
const String turfMaterialSourcePath = 'assets/materials/turf_ground.fmat';

/// 空の見た目（Fragment Shader）
const String skyMaterialSourcePath = 'assets/materials/race_sky.fmat';

/// カメラの縦の視野角（ラジアン）。45度
const double cameraFovRadians = 45 * math.pi / 180;

/// お試しの桃山Sで黒馬にする馬番
const int trialBlackHorseNumber = 2;

/// 3Dのコースで馬を走らせる画面
class Race3dScreen extends HookConsumerWidget {
  const Race3dScreen({super.key, this.request});

  /// 再生するレース（ホームの一覧から選んだとき）。null ならお試しの桃山S（assets の JSON）
  final ReplayRequest? request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // レースの画面は横向きで見せる（閉じたら縦向きに戻る）
    useLandscapeOrientation();

    /// お試しの桃山Sで読み込むファイル（全データ／最低限データ）
    final ValueNotifier<String> assetPath = useState(fullRaceAssetPath);

    final ReplayRequest? apiRequest = request;

    final AsyncValue<RaceReplay> raceAsync = apiRequest != null
        ? ref.watch(apiRaceReplayProvider(apiRequest.race))
        : ref.watch(raceReplayProvider(assetPath.value));

    // 全データと最低限データの切り替え（上のバーの左に置く）。お試しの桃山Sのときだけ出す
    final Widget? dataSelector = apiRequest != null
        ? null
        : SegmentedButton<String>(
            segments: const <ButtonSegment<String>>[
              ButtonSegment<String>(value: fullRaceAssetPath, label: Text('全データ')),

              ButtonSegment<String>(value: minimumRaceAssetPath, label: Text('最低限')),
            ],

            selected: <String>{assetPath.value},

            showSelectedIcon: false,

            onSelectionChanged: (Set<String> selection) => assetPath.value = selection.first,
          );

    // 読み込み中・失敗のときも、戻るボタンと切り替えは出しておく
    Widget messageView(Widget message) {
      return Stack(
        children: <Widget>[
          Positioned.fill(child: Center(child: message)),

          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,

              child: Container(
                padding: const EdgeInsets.only(right: 8),

                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),

                  borderRadius: BorderRadius.circular(12),
                ),

                child: Row(
                  mainAxisSize: MainAxisSize.min,

                  children: <Widget>[
                    IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),

                    ?dataSelector,
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      body: raceAsync.when(
        loading: () => messageView(const CircularProgressIndicator()),

        error: (Object error, StackTrace stack) => messageView(Text('読み込みに失敗しました\n$error')),

        // レース（またはお試しのファイル）が変わったら、3Dの場面を作り直す（key を変えると新しく作られる）
        data: (RaceReplay race) => _Race3dView(
              key: ValueKey<Object>(apiRequest?.race ?? assetPath.value),
              race: race,
              dataSelector: dataSelector,
              // 馬から探したときは、その馬を黒馬にする。お試しの桃山Sは2番
              blackHorseNumber: apiRequest == null
                  ? trialBlackHorseNumber
                  : _horseNumberOf(race, apiRequest.blackHorseName),
            ),
      ),
    );
  }
}

//////////////////////////////////////

/// 3Dの場面を作って、再生・カメラ・操作パネルを受け持つ
class _Race3dView extends HookWidget {
  const _Race3dView({super.key, required this.race, this.dataSelector, this.blackHorseNumber});

  final RaceReplay race;

  /// 黒馬で走らせる馬番（null なら全頭白馬）
  final int? blackHorseNumber;

  /// 全データと最低限データの切り替え（上のバーの左に置く）。null なら出さない（API のレースのとき）
  final Widget? dataSelector;

  /// ゴール後も走らせておく時間（秒）
  static const double afterFinishSeconds = 3;

  /// コースの幅（m）。3Dでは実際に近い幅にする
  static const double trackWidthMeters = 25;

  /// 馬のモデルの体の長さ（m）。実際の馬に近い大きさに合わせる
  static const double runnerLengthMeters = 2.4;

  /// モデルの大きさが測れなかったときの縮め方
  static const double fallbackModelScale = 0.6;

  /// 頭の上の枠色の玉の高さ（m）
  static const double markerHeightMeters = 2.8;

  /// 頭の上の枠色の玉の半径（m）
  static const double markerRadiusMeters = 0.35;

  /// ゼッケンの横の長さ（m）
  static const double clothWidthMeters = 0.7;

  /// ゼッケンの縦の長さ（m）
  static const double clothHeightMeters = 0.55;

  /// ゼッケンの中心の高さを、モデルの高さの何割にするか
  static const double clothHeightRatio = 0.62;

  /// ゼッケンを体の横から少し浮かせる距離（m）。体にめり込まないように
  static const double clothGapMeters = 0.02;

  /// モデルの大きさが測れなかったときのゼッケンの位置（m）
  static const double fallbackClothSideMeters = 0.45;
  static const double fallbackClothCenterHeightMeters = 1.7;

  /// ゼッケンを付ける骨の名前（白馬のモデルの胴の真ん中の骨）
  static const String clothBoneName = 'Torso';

  /// 黒馬にするときの、部位ごとの色（モデルの中の色の名前 → 色）。ひづめと目は白馬のまま
  static final Map<String, vm.Vector4> blackHorseColors = <String, vm.Vector4>{
    // 体
    'Main': vm.Vector4(0.02, 0.02, 0.02, 1),

    // 体の明るい所
    'Main_Light': vm.Vector4(0.05, 0.05, 0.05, 1),

    // たてがみ・尾
    'Hair': vm.Vector4(0.01, 0.01, 0.01, 1),

    // 鼻先
    'Muzzle': vm.Vector4(0.08, 0.07, 0.07, 1),
  };

  /// 追走カメラ：先頭からどれだけ後ろに置くか（m）
  static const double chaseBehindMeters = 35;

  /// 追走カメラ：高さ（m）
  static const double chaseHeightMeters = 9;

  /// 追走カメラ：先頭からどれだけ先を見るか（m）
  static const double chaseLookAheadMeters = 8;

  /// 馬の視点：目の高さ（m）
  static const double riderEyeHeightMeters = 2.7;

  /// 馬の視点：馬の中心からどれだけ前に目を置くか（m）
  static const double riderEyeForwardMeters = 0.4;

  /// 馬の視点：どれだけ先を見るか（m）
  static const double riderLookAheadMeters = 25;

  /// 馬の視点：見ている先の高さ（m）
  static const double riderLookHeightMeters = 1.2;

  /// 上の操作パーツ（戻るボタンと馬番ボタン）の高さ。馬番の○・今の順位・最終順位と、黒馬の白い枠が入る高さ
  static const double topBarHeight = 96;

  /// 太陽のある向き（race_sky.fmat の sun_direction と同じ値にして、空の太陽と影の向きをそろえる）
  static final vm.Vector3 sunDirection = vm.Vector3(0.3, 0.5, -0.6);

  /// 太陽の光の色（少し黄色がかった白）
  static final vm.Vector3 sunColor = vm.Vector3(1.0, 0.95, 0.85);

  /// 太陽の光の強さ（明るすぎ・暗すぎのときはここを変える）
  static const double sunIntensity = 2.5;

  /// 影を描く範囲（カメラからの距離 m）。俯瞰の遠い所までは描かない
  static const double shadowMaxDistanceMeters = 200;

  /// 影のふちのぼかし（m）
  static const double shadowSoftnessMeters = 0.15;

  /// 俯瞰カメラ：見ている中心から、カメラがどれだけ離れているか（m）
  static final vm.Vector3 overheadCameraOffset = vm.Vector3(0, 225, -435);

  /// 俯瞰の拡大：一番小さいとき（コース全体が見える大きさ）
  static const double minimumOverheadZoom = 1;

  /// 俯瞰の拡大：一番大きいとき（40倍）
  static const double maximumOverheadZoom = 40;

  /// 俯瞰で見ている中心を動かせる範囲（地面の大きさの半分・m）
  static const double groundHalfWidthMeters = 700;
  static const double groundHalfDepthMeters = 500;

  @override
  Widget build(BuildContext context) {
    // レースの競馬場と芝・ダートから、コースの形を決める
    final OvalCourseShape course = OvalCourseShape.forRace(race.venue, race.surface);

    final double raceDistance = race.distanceMeters.toDouble();

    final int numberOfHorses = race.horses.length;

    final List<HorseTrack> tracks = useMemoized(() => RacePositionCalculator.build(race), <Object?>[race]);

    final double endSeconds = tracks.isEmpty
        ? 1.0
        : tracks.map((HorseTrack track) => track.finishTime).reduce(math.max) + afterFinishSeconds;

    // 全馬の内外の位置（進んだ距離から決める演出。最初にまとめて計算しておく）
    final RaceLanePlan lanePlan = useMemoized(
      () => RaceLanePlan.build(
        tracks: tracks,

        numberOfHorses: numberOfHorses,

        raceDistance: raceDistance,

        homeStretchMeters: course.finishLapPosition,

        trackWidthMeters: trackWidthMeters,

        endSeconds: endSeconds,
      ),
      <Object?>[tracks],
    );

    final scene3d.Scene scene = useMemoized(() => scene3d.Scene());

    final Map<int, scene3d.Node> horseNodes = useMemoized(() => <int, scene3d.Node>{});

    /// 頭の上の枠色の玉（馬の視点のときは隠す）
    final Map<int, scene3d.Node> markerNodes = useMemoized(() => <int, scene3d.Node>{});

    final List<scene3d.AnimationClip> runClips = useMemoized(() => <scene3d.AnimationClip>[]);

    final ValueNotifier<bool> ready = useState(false);

    final ValueNotifier<String?> errorMessage = useState<String?>(null);

    final ValueNotifier<bool> overheadView = useState(false);

    /// 視点にしている馬の馬番（null は先頭を追いかける）
    final ValueNotifier<int?> focusedHorseNumber = useState<int?>(null);

    /// 俯瞰の拡大の具合（1 がそのまま）
    final ValueNotifier<double> overheadZoom = useState(1.0);

    /// 俯瞰で見ている中心（地面の x と z・m）
    final ValueNotifier<vm.Vector2> overheadCenter = useState(vm.Vector2.zero());

    /// 2本指で触り始めたときの拡大の具合
    final ObjectRef<double> zoomAtGestureStart = useRef(1.0);

    // コースと馬を作る（モデルの読み込みに時間がかかるので、作り終わるまでは読み込み中を出す）
    useEffect(() {
      bool disposed = false;

      Future<void> setUp() async {
        try {
          await scene3d.Scene.initializeStaticResources();

          if (disposed) {
            return;
          }

          await _buildCourse(scene, course);

          if (disposed) {
            return;
          }

          for (final HorseTrack track in tracks) {
            final int horseNumber = track.horse.horseNumber;

            final int frame = frameNumberOf(horseNumber, numberOfHorses);

            // 位置と向きを持つ入れ物
            final scene3d.Node runner = scene3d.Node(name: 'horse_$horseNumber');

            // モデルを読み込んで、実際の馬くらいの大きさに縮める
            final scene3d.Node model = await scene3d.loadScene(runnerModelSourcePath);

            if (disposed) {
              return;
            }

            // 選ばれた馬だけ、毛の色を黒に塗りかえる
            if (horseNumber == blackHorseNumber) {
              _paintBlackHorse(model);
            }

            double modelScale = fallbackModelScale;

            double clothSide = fallbackClothSideMeters;

            double clothCenterHeight = fallbackClothCenterHeightMeters;

            double clothCenterZ = 0.0;

            final vm.Aabb3? bounds = model.combinedWorldBounds;

            if (bounds != null) {
              final vm.Vector3 size = bounds.max - bounds.min;

              final double length = math.max(size.x, size.z);

              if (length > 0) {
                modelScale = runnerLengthMeters / length;

                clothSide = size.x * modelScale / 2 + clothGapMeters;

                clothCenterHeight = (bounds.min.y + size.y * clothHeightRatio) * modelScale;

                clothCenterZ = (bounds.min.z + size.z / 2) * modelScale;
              }
            }

            // 大きさを変える入れ物（runner は位置と向き、scaler は大きさ、と役目を分ける）
            final scene3d.Node scaler = scene3d.Node(name: 'scaler_$horseNumber');

            scaler.scale = vm.Vector3.all(modelScale);

            scaler.add(model);

            runner.add(scaler);

            // 頭の上の枠色の玉
            final scene3d.PhysicallyBasedMaterial markerMaterial = scene3d.PhysicallyBasedMaterial()
              ..baseColorFactor = _colorVector(frameColorOf(frame))
              ..metallicFactor = 0
              ..roughnessFactor = 0.6;

            final scene3d.Node marker = scene3d.Node(
              name: 'marker_$horseNumber',

              localTransform: vm.Matrix4.translation(vm.Vector3(0, markerHeightMeters, 0)),

              mesh: scene3d.Mesh(scene3d.SphereGeometry(radius: markerRadiusMeters), markerMaterial),
            );

            // 宙に浮いた玉の影は地面に落とさない
            marker.castsShadows = false;

            runner.add(marker);

            markerNodes[horseNumber] = marker;

            // 胴の左右のゼッケン
            final ui.Image clothImage = await _buildNumberClothImage(horseNumber, frame);

            if (disposed) {
              return;
            }

            final scene3d.Texture2D clothTexture = await scene3d.Texture2D.fromImage(clothImage);

            if (disposed) {
              return;
            }

            final scene3d.UnlitMaterial clothMaterial = scene3d.UnlitMaterial(colorTexture: clothTexture);

            // 先に入れ物をシーンに置く（骨の位置と向きを正しく測るため）
            scene.add(runner);

            horseNodes[horseNumber] = runner;

            // ゼッケンを付ける胴の骨
            final scene3d.Node? clothBone = _findNodeByName(model, clothBoneName);

            if (clothBone == null) {
              throw StateError('ゼッケンを付ける骨「$clothBoneName」がモデルの中に見つかりません');
            }

            // 骨の「止まっている時の位置と向き」を打ち消しておく。
            // こうすると、ゼッケンは今までと同じ位置に現れて、骨が揺れた分だけ一緒に揺れる
            final vm.Matrix4 clothToBone = vm.Matrix4.inverted(clothBone.globalTransform)
                .multiplied(runner.globalTransform);

            for (final double side in <double>[1.0, -1.0]) {
              clothBone.add(
                scene3d.Node(
                  name: 'number_cloth_$horseNumber',

                  localTransform: clothToBone.clone(),

                  mesh: scene3d.Mesh(
                    _buildClothGeometry(
                      side: side,

                      sideOffset: clothSide,

                      centerHeight: clothCenterHeight,

                      centerZ: clothCenterZ,
                    ),

                    clothMaterial,
                  ),
                ),
              );
            }

            // 走る動き
            final scene3d.Animation? animation = model.findAnimationByName(runAnimationName);

            if (animation != null) {
              final scene3d.AnimationClip clip = model.createAnimationClip(animation);

              clip.loop = true;

              runClips.add(clip);
            }
          }

          ready.value = true;
        } catch (error) {
          if (!disposed) {
            errorMessage.value = '$error';
          }
        }
      }

      setUp();

      return () {
        disposed = true;
      };
    }, const <Object?>[]);

    // 再生の操作（平面の画面と同じ）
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

    // 走る動きを、再生・一時停止と速さに合わせる
    useEffect(() {
      for (final scene3d.AnimationClip clip in runClips) {
        clip.playbackTimeScale = playbackSpeed.value;

        if (playing.value) {
          clip.play();
        } else {
          clip.pause();
        }
      }

      return null;
    }, <Object?>[playing.value, playbackSpeed.value, ready.value]);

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

    // 馬番ボタンを押すとその馬の視点。視点にしている馬をもう一度押すと解除して、先頭を追いかける
    void selectHorse(int? horseNumber) {
      focusedHorseNumber.value = horseNumber == focusedHorseNumber.value ? null : horseNumber;

      if (horseNumber != null) {
        overheadView.value = false;
      }
    }

    void changeOverhead(bool overhead) {
      overheadView.value = overhead;

      if (overhead) {
        focusedHorseNumber.value = null;
      }
    }

    // 今の時刻の、各馬の位置と向き
    final double currentSeconds = progress * endSeconds;

    double leaderDistance = 0.0;

    double? focusedDistance;

    HorseResult? focusedHorse;

    final List<({double distance, HorseTrack track})> standings = <({HorseTrack track, double distance})>[];

    for (final HorseTrack track in tracks) {
      final double distance = track.distanceAt(currentSeconds);

      leaderDistance = math.max(leaderDistance, distance);

      standings.add((track: track, distance: distance));

      if (track.horse.horseNumber == focusedHorseNumber.value) {
        focusedDistance = distance;

        focusedHorse = track.horse;
      }

      final CoursePoint point = course.pointForRace(
        distance,

        raceDistance,

        laneOffset: lanePlan.laneAt(track.horse.horseNumber, currentSeconds),
      );

      final scene3d.Node? node = horseNodes[track.horse.horseNumber];

      if (node != null) {
        node.position = _toWorld(point.position, 0);

        // モデルの前を、進む向きに合わせる（このモデルは -Z が前）
        node.rotation = vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), point.headingRadians - math.pi / 2);
      }
    }

    standings.sort(
      (({double distance, HorseTrack track}) a, ({double distance, HorseTrack track}) b) =>
          b.distance.compareTo(a.distance),
    );

    // 馬の視点のときは、頭の上の玉を隠す（目の前に玉が浮いて邪魔なので）
    final bool showMarkers = focusedHorse == null;

    for (final scene3d.Node marker in markerNodes.values) {
      marker.visible = showMarkers;
    }

    // 馬番 → 今の順位
    final Map<int, int> currentRanks = <int, int>{
      for (int i = 0; i < standings.length; i++) standings[i].track.horse.horseNumber: i + 1,
    };

    // カメラの位置と見ている先
    ({vm.Vector3 eye, vm.Vector3 target}) buildCameraPose() {
      // 選んだ馬の視点
      if (focusedHorse != null && focusedDistance != null) {
        final double lane = lanePlan.laneAt(focusedHorse.horseNumber, currentSeconds);

        final CoursePoint eye = course.pointForRace(
          focusedDistance + riderEyeForwardMeters,

          raceDistance,

          laneOffset: lane,
        );

        final CoursePoint look = course.pointForRace(
          focusedDistance + riderLookAheadMeters,

          raceDistance,

          laneOffset: lane,
        );

        return (
          eye: _toWorld(eye.position, riderEyeHeightMeters),

          target: _toWorld(look.position, riderLookHeightMeters),
        );
      }

      // 俯瞰
      if (overheadView.value) {
        // 見ている中心に、拡大したぶんだけカメラを近づける
        final vm.Vector3 target = vm.Vector3(overheadCenter.value.x, 0, overheadCenter.value.y);

        return (eye: target + overheadCameraOffset / overheadZoom.value, target: target);
      }

      // 先頭を後ろから追いかける
      const double centerLane = trackWidthMeters / 2;

      final CoursePoint eye = course.pointForRace(
        leaderDistance - chaseBehindMeters,
        raceDistance,
        laneOffset: centerLane + 6,
      );

      final CoursePoint look = course.pointForRace(
        leaderDistance + chaseLookAheadMeters,
        raceDistance,
        laneOffset: centerLane,
      );

      return (eye: _toWorld(eye.position, chaseHeightMeters), target: _toWorld(look.position, 1));
    }

    final ({vm.Vector3 eye, vm.Vector3 target}) cameraPose = buildCameraPose();

    final scene3d.PerspectiveCamera camera = scene3d.PerspectiveCamera(
      position: cameraPose.eye,

      target: cameraPose.target,

      fovFar: 3000,
    );

    final List<int> horseNumbers = race.horses.map((HorseResult horse) => horse.horseNumber).toList()..sort();

    Widget sceneArea;
    if (errorMessage.value != null) {
      sceneArea = Center(child: Text('読み込みに失敗しました\n${errorMessage.value}'));
    } else if (!ready.value) {
      sceneArea = const Center(child: CircularProgressIndicator());
    } else {
      // 俯瞰のときだけ：2本指で広げると拡大、指でずらすとカメラが同じ向きに動く、2回タップで元に戻す
      final double viewHeight = MediaQuery.sizeOf(context).height;

      sceneArea = GestureDetector(
        onScaleStart: overheadView.value
            ? (ScaleStartDetails details) {
                zoomAtGestureStart.value = overheadZoom.value;
              }
            : null,

        onScaleUpdate: overheadView.value
            ? (ScaleUpdateDetails details) {
                final double zoom = (zoomAtGestureStart.value * details.scale).clamp(
                  minimumOverheadZoom,
                  maximumOverheadZoom,
                );

                // 画面の1点が、地面の何mにあたるか（大体）
                final double metersPerPixel =
                    2 * (overheadCameraOffset.length / zoom) * math.tan(cameraFovRadians / 2) / viewHeight;

                // 斜めから見ているので、縦の動きは地面の上では長くなる
                final double depthFactor = overheadCameraOffset.length / overheadCameraOffset.y;

                // 指を動かした向きに合わせて、見ている中心を動かす。
                // カメラはコースを向こう側（+z）へ見ているので、画面の左右は地面の x と逆向き、上下は z と同じ向きになる
                overheadCenter.value = vm.Vector2(
                  (overheadCenter.value.x - details.focalPointDelta.dx * metersPerPixel).clamp(
                    -groundHalfWidthMeters,
                    groundHalfWidthMeters,
                  ),
                  (overheadCenter.value.y + details.focalPointDelta.dy * metersPerPixel * depthFactor).clamp(
                    -groundHalfDepthMeters,
                    groundHalfDepthMeters,
                  ),
                );

                overheadZoom.value = zoom;
              }
            : null,

        onDoubleTap: overheadView.value
            ? () {
                overheadZoom.value = 1.0;

                overheadCenter.value = vm.Vector2.zero();
              }
            : null,

        child: scene3d.SceneView(scene, camera: camera),
      );
    }

    /// 操作パーツを乗せる半透明の板の色
    final Color panelColor = Colors.black.withValues(alpha: 0.6);

    return Stack(
      children: <Widget>[
        // レース表示部（画面いっぱい）
        Positioned.fill(child: sceneArea),

        // 操作パーツ（画面の端の切り欠きやステータスバーを避けて重ねる）
        SafeArea(
          child: Stack(
            children: <Widget>[
              // 上：戻るボタンと馬番ボタン
              Positioned(
                left: 0,

                top: 0,

                right: 0,

                child: Container(
                  height: topBarHeight,

                  decoration: BoxDecoration(color: panelColor, borderRadius: BorderRadius.circular(12)),

                  child: Row(
                    children: <Widget>[
                      IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop()),

                      ?dataSelector,

                      Expanded(
                        child: _HorseSelectBar(
                          horseNumbers: horseNumbers,

                          numberOfHorses: numberOfHorses,

                          selectedHorseNumber: focusedHorseNumber.value,

                          currentRanks: currentRanks,

                          // 最終順位（レースの結果の着順）
                          finalRanks: <int, int>{
                            for (final HorseResult horse in race.horses) horse.horseNumber: horse.finishingPosition,
                          },

                          // 馬から探したときの黒馬（白い枠で囲む）
                          blackHorseNumber: blackHorseNumber,

                          onSelected: selectHorse,
                        ),
                      ),

                      // レース情報（右端）
                      _RaceInfo(race: race),
                    ],
                  ),
                ),
              ),

              // 左：順位表
              if (ready.value)
                Positioned(
                  left: 8,

                  top: topBarHeight + 8,

                  child: _StandingsPanel(standings: standings, numberOfHorses: numberOfHorses),
                ),

              // 右：視点にしている馬
              if (ready.value && focusedHorse != null)
                Positioned(
                  right: 8,

                  top: topBarHeight + 8,

                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),

                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),

                    child: Text(
                      '${focusedHorse.horseNumber}番 ${focusedHorse.name} の視点',

                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),

              // 下：再生の操作
              Positioned(
                left: 0,

                right: 0,

                bottom: 0,

                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),

                  decoration: BoxDecoration(color: panelColor, borderRadius: BorderRadius.circular(12)),

                  child: Row(
                    children: <Widget>[
                      FilledButton(onPressed: playing.value ? pause : play, child: Text(playing.value ? '一時停止' : '再生')),

                      const SizedBox(width: 8),

                      OutlinedButton(onPressed: reset, child: const Text('最初から')),

                      const SizedBox(width: 8),

                      SegmentedButton<double>(
                        segments: const <ButtonSegment<double>>[
                          ButtonSegment<double>(value: 1, label: Text('×1')),

                          ButtonSegment<double>(value: 2, label: Text('×2')),

                          ButtonSegment<double>(value: 4, label: Text('×4')),

                          ButtonSegment<double>(value: 8, label: Text('×8')),
                        ],

                        selected: <double>{playbackSpeed.value},

                        showSelectedIcon: false,

                        onSelectionChanged: (Set<double> selection) => changeSpeed(selection.first),
                      ),

                      const SizedBox(width: 8),

                      SegmentedButton<bool>(
                        segments: const <ButtonSegment<bool>>[
                          ButtonSegment<bool>(value: false, label: Text('追走')),

                          ButtonSegment<bool>(value: true, label: Text('俯瞰')),
                        ],

                        selected: <bool>{overheadView.value},

                        showSelectedIcon: false,

                        onSelectionChanged: (Set<bool> selection) => changeOverhead(selection.first),
                      ),

                      Expanded(
                        child: Slider(value: progress, onChanged: seek),
                      ),

                      // 今の秒数と、その下にレース全体の秒数（スライダーの右端の秒数。ゴール後に走り抜ける分も入る）
                      SizedBox(
                        width: 80,

                        child: Column(
                          mainAxisSize: MainAxisSize.min,

                          crossAxisAlignment: CrossAxisAlignment.end,

                          children: <Widget>[
                            Text('${currentSeconds.toStringAsFixed(1)} 秒'),

                            Text(
                              '/ ${endSeconds.toStringAsFixed(1)} 秒',

                              style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.7)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 地面・走路・ラチ・ゴール板を作る
  Future<void> _buildCourse(scene3d.Scene scene, OvalCourseShape course) async {
    // 空（Fragment Shader で青空のグラデーション・雲・太陽を描く）
    final scene3d.PreprocessedSky sky = await scene3d.loadFmatSky(skyMaterialSourcePath);

    scene.skybox = scene3d.Skybox(sky);

    // 太陽の光（空に描いた太陽と同じ向きから当てて、馬の影を地面に落とす）
    scene.directionalLight = scene3d.DirectionalLight(
      // 光が進む向き（太陽のある向きの反対）
      direction: -sunDirection,

      color: sunColor,

      intensity: sunIntensity,

      castsShadow: true,

      shadowMaxDistance: shadowMaxDistanceMeters,

      shadowSoftness: shadowSoftnessMeters,
    );

    // 地面（芝。Fragment Shader で刈り込みの縞とまだらを描く）
    final scene3d.Material turfMaterial = await scene3d.loadFmatMaterial(turfMaterialSourcePath);

    // 走路より少し下げて、重なってちらつかないようにする
    final scene3d.Node ground = scene3d.Node(
      name: 'ground',

      localTransform: vm.Matrix4.translation(vm.Vector3(0, -0.05, 0)),

      mesh: scene3d.Mesh(scene3d.PlaneGeometry(width: 1400, depth: 1000), turfMaterial),
    );

    // 地面は影を受けるだけ（自分の影は落とさない）
    ground.castsShadows = false;

    scene.add(ground);

    // 走路。芝のレースは芝（明るい緑の縞）、ダートのレースは砂のまだらと細かい粒（どちらも Fragment Shader）
    final bool turf = race.surface == 'turf';

    final scene3d.Material trackMaterial = await scene3d.loadFmatMaterial(
      turf ? turfTrackMaterialSourcePath : dirtMaterialSourcePath,
    );

    final scene3d.Node track = scene3d.Node(
      name: turf ? 'turf_track' : 'dirt_track',

      mesh: scene3d.Mesh(_buildBandGeometry(course, 0, trackWidthMeters), trackMaterial),
    );

    // 走路も影を受けるだけ（自分の影は落とさない）
    track.castsShadows = false;

    scene.add(track);

    // 芝スタートのダート戦は、スタートから芝の区間だけ、ダートの上に芝の帯を少し浮かせて重ねる
    final double turfStartMeters = OvalCourseShape.turfStartMetersFor(race.venue, race.distanceMeters, race.surface);

    if (turfStartMeters > 0) {
      final scene3d.Material turfStartMaterial = await scene3d.loadFmatMaterial(turfTrackMaterialSourcePath);

      final scene3d.Node turfStart = scene3d.Node(
        name: 'turf_start',

        mesh: scene3d.Mesh(
          _buildBandGeometry(
            course,
            0,
            trackWidthMeters,
            height: 0.01,
            samples: 40,
            fromLap: course.startLapPosition(race.distanceMeters.toDouble()),
            lengthMeters: turfStartMeters,
          ),

          turfStartMaterial,
        ),
      );

      turfStart.castsShadows = false;

      scene.add(turfStart);
    }

    // 内ラチと外ラチ（白い帯）
    final scene3d.UnlitMaterial railMaterial = _unlitMaterial(Colors.white);

    scene.add(
      scene3d.Node(
        name: 'inner_rail',

        mesh: scene3d.Mesh(_buildBandGeometry(course, -0.6, 0, height: 0.02), railMaterial),
      ),
    );

    scene.add(
      scene3d.Node(
        name: 'outer_rail',

        mesh: scene3d.Mesh(
          _buildBandGeometry(course, trackWidthMeters, trackWidthMeters + 0.6, height: 0.02),

          railMaterial,
        ),
      ),
    );

    // ゴール板（赤い柱を内と外に1本ずつ、走路に赤い線）
    final scene3d.UnlitMaterial finishMaterial = _unlitMaterial(Colors.red);

    for (final double lane in <double>[-1.5, trackWidthMeters + 1.5]) {
      final CoursePoint point = course.pointAtLap(course.finishLapPosition, laneOffset: lane);

      scene.add(
        scene3d.Node(
          name: 'finish_post',

          localTransform: vm.Matrix4.translation(_toWorld(point.position, 2.5)),

          mesh: scene3d.Mesh(scene3d.CuboidGeometry(vm.Vector3(0.4, 5, 0.4)), finishMaterial),
        ),
      );
    }

    final CoursePoint finishCenter = course.pointAtLap(course.finishLapPosition, laneOffset: trackWidthMeters / 2);

    scene.add(
      scene3d.Node(
        name: 'finish_line',

        localTransform: vm.Matrix4.translation(_toWorld(finishCenter.position, 0.03)),

        mesh: scene3d.Mesh(scene3d.CuboidGeometry(vm.Vector3(0.5, 0.04, trackWidthMeters)), finishMaterial),
      ),
    );
  }

  /// コースに沿った帯（走路やラチ）の形を作る。
  /// [lengthMeters] を渡すと、1周の位置 [fromLap] からその長さの分だけの帯にする（芝スタートの区間など）
  scene3d.MeshGeometry _buildBandGeometry(
    OvalCourseShape course,

    double innerLane,

    double outerLane, {
    double height = 0,

    int samples = 480,

    double fromLap = 0,

    double? lengthMeters,
  }) {
    final double length = lengthMeters ?? course.lapLength;

    final List<double> positions = <double>[];

    final List<double> normals = <double>[];

    for (int i = 0; i <= samples; i++) {
      final double lapPosition = fromLap + length * i / samples;

      final ui.Offset inner = course.pointAtLap(lapPosition, laneOffset: innerLane).position;

      final ui.Offset outer = course.pointAtLap(lapPosition, laneOffset: outerLane).position;

      positions.addAll(<double>[inner.dx, height, -inner.dy, outer.dx, height, -outer.dy]);

      normals.addAll(<double>[0, 1, 0, 0, 1, 0]);
    }

    final List<int> indices = <int>[];

    for (int i = 0; i < samples; i++) {
      final int a = i * 2;

      final int b = a + 1;

      final int c = a + 2;

      final int d = a + 3;

      // 表と裏の両方を張る（どちらの向きからでも見えるように）
      indices.addAll(<int>[a, b, c, b, d, c, a, c, b, b, c, d]);
    }

    return scene3d.MeshGeometry.fromArrays(
      positions: Float32List.fromList(positions),

      normals: Float32List.fromList(normals),

      indices: indices,
    );
  }

  /// ゼッケン1枚の形（馬の入れ物から見た位置。side は 1 か -1 で左右）
  ///
  /// 外から見たときに数字が裏返らないように、左右で絵の貼り方を逆にしている。
  scene3d.MeshGeometry _buildClothGeometry({
    required double side,
    required double sideOffset,
    required double centerHeight,
    required double centerZ,
  }) {
    final double x = sideOffset * side;

    final double top = centerHeight + clothHeightMeters / 2;

    final double bottom = centerHeight - clothHeightMeters / 2;

    // 外から見て、絵の左端が来る側と右端が来る側
    final double leftZ = centerZ - clothWidthMeters / 2 * side;

    final double rightZ = centerZ + clothWidthMeters / 2 * side;

    final Float32List positions = Float32List.fromList(<double>[
      x, top, leftZ, // 0: 左上
      x, top, rightZ, // 1: 右上
      x, bottom, leftZ, // 2: 左下
      x, bottom, rightZ, // 3: 右下
    ]);

    final Float32List normals = Float32List.fromList(<double>[side, 0, 0, side, 0, 0, side, 0, 0, side, 0, 0]);

    final Float32List texCoords = Float32List.fromList(<double>[0, 0, 1, 0, 0, 1, 1, 1]);

    return scene3d.MeshGeometry.fromArrays(
      positions: positions,

      normals: normals,

      texCoords: texCoords,

      // 表と裏の両方を張る（どちらの向きからでも見えるように）
      indices: <int>[0, 1, 2, 1, 3, 2, 0, 2, 1, 1, 2, 3],
    );
  }

  /// ゼッケンの絵（枠色の四角に馬番）を作る
  Future<ui.Image> _buildNumberClothImage(int horseNumber, int frame) async {
    const int imageWidth = 160;

    const int imageHeight = 128;

    final ui.Rect rect = Rect.fromLTWH(0, 0, imageWidth.toDouble(), imageHeight.toDouble());

    final ui.PictureRecorder recorder = ui.PictureRecorder();

    final ui.Canvas canvas = Canvas(recorder);

    canvas.drawRect(rect, Paint()..color = frameColorOf(frame));

    canvas.drawRect(
      rect.deflate(4),

      Paint()
        ..color = Colors.black54
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8,
    );

    final TextPainter textPainter = TextPainter(
      text: TextSpan(
        text: '$horseNumber',

        style: TextStyle(color: frameTextColorOf(frame), fontSize: 88, fontWeight: FontWeight.bold),
      ),

      textDirection: TextDirection.ltr,
    )..layout();

    textPainter.paint(canvas, Offset((imageWidth - textPainter.width) / 2, (imageHeight - textPainter.height) / 2));

    final ui.Picture picture = recorder.endRecording();

    return picture.toImage(imageWidth, imageHeight);
  }

  /// モデルの毛の色を、黒馬の色に塗りかえる（子どものノードもすべて）
  void _paintBlackHorse(scene3d.Node node) {
    final scene3d.Mesh? mesh = node.mesh;

    if (mesh != null) {
      for (final scene3d.MeshPrimitive primitive in mesh.primitives) {
        final scene3d.Material material = primitive.material;

        if (material is! scene3d.PhysicallyBasedMaterial) {
          continue;
        }

        final vm.Vector4? color = blackHorseColors[material.name];

        if (color == null) {
          continue;
        }

        // ほかの馬と色の入れ物を共有していても白馬まで黒くならないように、新しく作って差しかえる
        primitive.material = scene3d.PhysicallyBasedMaterial()
          ..name = material.name
          ..baseColorFactor = color
          ..metallicFactor = material.metallicFactor
          ..roughnessFactor = material.roughnessFactor;
      }
    }

    node.children.forEach(_paintBlackHorse);
  }

  /// 光の当たり方に関係なく、その色のまま見える材質
  scene3d.UnlitMaterial _unlitMaterial(Color color) => scene3d.UnlitMaterial()..baseColorFactor = _colorVector(color);
}

/// 画面上部の馬番のボタン（下に今の順位、その下に最終順位）。押すとその馬の視点、もう一度押すと解除
class _HorseSelectBar extends StatelessWidget {
  const _HorseSelectBar({
    required this.horseNumbers,
    required this.numberOfHorses,
    required this.selectedHorseNumber,
    required this.currentRanks,
    required this.finalRanks,
    this.blackHorseNumber,
    required this.onSelected,
  });

  /// 黒馬を囲む白い枠の太さ
  static const double blackHorseBorderWidth = 3;

  final List<int> horseNumbers;

  final int numberOfHorses;

  final int? selectedHorseNumber;

  final Map<int, int> currentRanks;

  /// 最終順位（馬番 → 着順。0 は取消・中止など）
  final Map<int, int> finalRanks;

  /// 黒馬の馬番（null なら黒馬なし）
  final int? blackHorseNumber;

  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) {
    // 順位の文字（選んでいる馬は太字）
    TextStyle rankStyle(int horseNumber) {
      return TextStyle(
        fontSize: 12,

        fontWeight: selectedHorseNumber == horseNumber ? FontWeight.bold : FontWeight.normal,
      );
    }

    return SizedBox(
      height: _Race3dView.topBarHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,

        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),

        children: <Widget>[
          for (final int horseNumber in horseNumbers)
            Padding(
              padding: const EdgeInsets.only(right: 6),

              child: GestureDetector(
                onTap: () => onSelected(horseNumber),

                // 黒馬は「馬番の○・今の順位・最終順位」をまとめて白い枠で囲む（ほかの馬は同じ大きさの透明な枠）
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),

                  decoration: BoxDecoration(
                    border: Border.all(
                      color: horseNumber == blackHorseNumber ? Colors.white : Colors.transparent,
                      width: blackHorseBorderWidth,
                    ),

                    borderRadius: BorderRadius.circular(10),
                  ),

                  child: Column(
                    mainAxisSize: MainAxisSize.min,

                    children: <Widget>[
                      _FrameChip(
                        horseNumber: horseNumber,

                        numberOfHorses: numberOfHorses,

                        size: 40,

                        selected: selectedHorseNumber == horseNumber,
                      ),

                      const SizedBox(height: 2),

                      // 今の順位
                      Text(
                        currentRanks[horseNumber] == null ? '-' : '${currentRanks[horseNumber]}位',

                        style: rankStyle(horseNumber),
                      ),

                      // 最終順位（見出しなしで「X位」。取消・中止などは「-」）
                      Text(
                        (finalRanks[horseNumber] ?? 0) > 0 ? '${finalRanks[horseNumber]}位' : '-',

                        style: rankStyle(horseNumber),
                      ),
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

/// 上のバーの右端に出すレース情報（例：2026-05-30 京都 10R / 桃山ステークス / ダ1800m 良）
class _RaceInfo extends StatelessWidget {
  const _RaceInfo({required this.race});

  final RaceReplay race;

  @override
  Widget build(BuildContext context) {
    final String surfaceLabel = switch (race.surface) {
      'turf' => '芝',
      'dirt' => 'ダ',
      _ => '',
    };

    final TextStyle smallStyle = TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.8));

    // 馬番の列（左）を押しつぶさないように、幅に上限をつけて、長いレース名は「…」で切る
    return Container(
      constraints: const BoxConstraints(maxWidth: 200),

      padding: const EdgeInsets.symmetric(horizontal: 12),

      child: Column(
        mainAxisSize: MainAxisSize.min,

        crossAxisAlignment: CrossAxisAlignment.end,

        children: <Widget>[
          Text('${race.raceDate} ${race.venue} ${race.raceNumber}R', style: smallStyle, maxLines: 1),

          Text(
            race.raceName,
            style: const TextStyle(fontWeight: FontWeight.bold),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),

          Text('$surfaceLabel${race.distanceMeters}m ${race.trackCondition}', style: smallStyle, maxLines: 1),
        ],
      ),
    );
  }
}

//////////////////////////////////////

/// 左上に出す順位表（上位5頭）
class _StandingsPanel extends StatelessWidget {
  const _StandingsPanel({required this.standings, required this.numberOfHorses});

  final List<({HorseTrack track, double distance})> standings;

  final int numberOfHorses;

  @override
  Widget build(BuildContext context) {
    final List<({double distance, HorseTrack track})> topFive = standings.take(5).toList();

    return Container(
      padding: const EdgeInsets.all(8),

      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        mainAxisSize: MainAxisSize.min,

        children: <Widget>[
          for (int i = 0; i < topFive.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),

              child: Row(
                mainAxisSize: MainAxisSize.min,

                children: <Widget>[
                  SizedBox(
                    width: 20,

                    child: Text('${i + 1}', style: const TextStyle(color: Colors.white)),
                  ),

                  _FrameChip(horseNumber: topFive[i].track.horse.horseNumber, numberOfHorses: numberOfHorses),

                  const SizedBox(width: 6),

                  Text(topFive[i].track.horse.name, style: const TextStyle(color: Colors.white)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

//////////////////////////////////////

/// 枠色の丸に馬番を書いたもの
class _FrameChip extends StatelessWidget {
  const _FrameChip({required this.horseNumber, required this.numberOfHorses, this.size = 22, this.selected = false});

  final int horseNumber;

  final int numberOfHorses;

  final double size;

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final int frame = frameNumberOf(horseNumber, numberOfHorses);

    return Container(
      width: size,

      height: size,

      alignment: Alignment.center,

      decoration: BoxDecoration(
        color: frameColorOf(frame),

        shape: BoxShape.circle,

        border: Border.all(color: selected ? Colors.red : Colors.black54, width: selected ? 3 : 1),
      ),

      child: Text(
        '$horseNumber',

        style: TextStyle(fontSize: size * 0.55, fontWeight: FontWeight.bold, color: frameTextColorOf(frame)),
      ),
    );
  }
}

//////////////////////////////////////

/// 平面の (x, y) を3Dの位置にする。平面の下向き(+y)が3Dの手前(-z)になる
vm.Vector3 _toWorld(Offset point, double height) => vm.Vector3(point.dx, height, -point.dy);

//////////////////////////////////////

/// 馬名から、そのレースでの馬番を探す。見つからなければ null
int? _horseNumberOf(RaceReplay race, String? horseName) {
  if (horseName == null) {
    return null;
  }

  for (final HorseResult horse in race.horses) {
    if (horse.name == horseName) {
      return horse.horseNumber;
    }
  }

  return null;
}

//////////////////////////////////////

/// モデルの中から、名前の一致するノード（骨など）を探す。見つからなければ null
scene3d.Node? _findNodeByName(scene3d.Node node, String name) {
  if (node.name == name) {
    return node;
  }

  for (final scene3d.Node child in node.children) {
    final scene3d.Node? found = _findNodeByName(child, name);
    if (found != null) {
      return found;
    }
  }

  return null;
}

//////////////////////////////////////

/// 色を3Dの材質に渡す形（赤・緑・青・不透明度を 0〜1）にする
vm.Vector4 _colorVector(Color color) => vm.Vector4(color.r, color.g, color.b, color.a);
