import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_scene/scene.dart' as scene3d;
import 'package:go_router/go_router.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// 試しに表示する3Dモデル（キツネで確かめたあと、白馬に切り替え）
const String testModelSourcePath = 'assets/models/WhiteHorse.glb';

/// 最初に再生する動きの名前
const String preferredAnimationName = 'Gallop';

/// B：3Dモデルを1つ表示して回す画面
class ModelViewerScreen extends HookWidget {
  const ModelViewerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scene3d.Scene scene = useMemoized(() => scene3d.Scene());

    final scene3d.Node turntable = useMemoized(() => scene3d.Node(name: 'turntable'));

    final ValueNotifier<scene3d.Camera?> camera = useState<scene3d.Camera?>(null);

    final ValueNotifier<Map<String, scene3d.AnimationClip>> clips = useState<Map<String, scene3d.AnimationClip>>(
      <String, scene3d.AnimationClip>{},
    );

    final ValueNotifier<String?> activeClipName = useState<String?>(null);

    final ValueNotifier<String?> errorMessage = useState<String?>(null);

    final ValueNotifier<bool> rotating = useState<bool>(true);

    /// 読み込んだモデルの大きさ（確かめる用）
    final ValueNotifier<String> boundsLabel = useState<String>('');

    /// モデルの中の名前の一覧（骨を探す用）
    final ValueNotifier<List<String>> nodeNames = useState<List<String>>(<String>[]);

    // 動きを1つだけ再生して、ほかは止める
    void playClip(String name) {
      for (final MapEntry<String, scene3d.AnimationClip> entry in clips.value.entries) {
        if (entry.key == name) {
          entry.value.weight = 1;

          entry.value.play();
        } else {
          entry.value.weight = 0;

          entry.value.stop();
        }
      }

      activeClipName.value = name;
    }

    // モデルの読み込み
    useEffect(() {
      bool disposed = false;

      Future<void> load() async {
        try {
          await scene3d.Scene.initializeStaticResources();

          final scene3d.Node model = await scene3d.loadScene(testModelSourcePath);

          if (disposed) {
            return;
          }

          // モデルを回転台に乗せて、回転台の方を回す
          turntable.add(model);

          scene.add(turntable);

          // モデルの中の名前を、親子の深さ付きで一覧にする
          final List<String> lines = <String>[];

          _collectNodeNames(model, 0, lines);

          nodeNames.value = lines;

          for (final String line in lines) {
            debugPrint('NODE: $line');
          }

          final vm.Aabb3? bounds = model.combinedWorldBounds;

          if (bounds != null) {
            final vm.Vector3 size = bounds.max - bounds.min;

            boundsLabel.value =
                '大きさ（横×高さ×奥行き）: '
                '${size.x.toStringAsFixed(3)} × '
                '${size.y.toStringAsFixed(3)} × '
                '${size.z.toStringAsFixed(3)}';
          } else {
            boundsLabel.value = '大きさ: 測れませんでした（null）';
          }

          // 大きさが測れないとき（骨で動くモデル）は、馬の大きさに合わせた位置から見る
          camera.value = bounds != null
              ? scene3d.PerspectiveCamera.framing(bounds)
              : scene3d.PerspectiveCamera(position: vm.Vector3(0, 3, -12), target: vm.Vector3(0, 2, 0));

          final Map<String, scene3d.AnimationClip> created = <String, scene3d.AnimationClip>{};

          for (final scene3d.Animation animation in model.parsedAnimations) {
            // 「AnimalArmature|Gallop」のような重複は使わない
            if (animation.name.contains('|')) {
              continue;
            }

            final scene3d.AnimationClip clip = model.createAnimationClip(animation);

            clip.loop = true;

            created[animation.name] = clip;
          }

          clips.value = created;

          if (created.isNotEmpty) {
            playClip(created.containsKey(preferredAnimationName) ? preferredAnimationName : created.keys.first);
          }
        } catch (error) {
          if (!disposed) {
            errorMessage.value = '$error';
          }
        }
      }

      load();

      return () {
        disposed = true;
      };
    }, const <Object?>[]);

    // 回転台を回す（8秒で1周）
    final AnimationController rotationController = useAnimationController(duration: const Duration(seconds: 8));

    useEffect(() {
      void onTick() {
        final double angle = rotationController.value * 2 * math.pi;

        turntable.rotation = vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), angle);
      }

      rotationController.addListener(onTick);

      return () => rotationController.removeListener(onTick);
    }, <Object?>[rotationController]);

    useEffect(() {
      if (rotating.value) {
        rotationController.repeat();
      } else {
        rotationController.stop();
      }

      return null;
    }, <Object?>[rotating.value]);

    // 重ねる操作パネルの色（下の3Dが少し透ける）
    final BoxDecoration panelDecoration = BoxDecoration(
      color: Colors.white.withValues(alpha: 0.75),
      borderRadius: BorderRadius.circular(12),
    );

    const BoxDecoration darkPanelDecoration = BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );

    /// 右側の名前の一覧の幅
    const double nodeListWidth = 260;

    Widget sceneArea;
    if (errorMessage.value != null) {
      sceneArea = Center(child: Text('読み込みに失敗しました\n${errorMessage.value}'));
    } else if (camera.value == null) {
      sceneArea = const Center(child: CircularProgressIndicator());
    } else {
      sceneArea = scene3d.SceneView(scene, camera: camera.value);
    }

    // 3Dを画面いっぱいに出して、操作は上に重ねる
    return Scaffold(
      body: Stack(
        children: <Widget>[
          Positioned.fill(child: sceneArea),

          SafeArea(
            child: Stack(
              children: <Widget>[
                // 左上：戻るボタンと大きさ
                Positioned(
                  left: 8,

                  top: 8,

                  child: Row(
                    children: <Widget>[
                      Container(
                        decoration: panelDecoration,

                        child: IconButton(onPressed: () => context.pop(), icon: const Icon(Icons.arrow_back)),
                      ),

                      if (boundsLabel.value.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.all(8),

                          decoration: darkPanelDecoration,

                          child: Text(boundsLabel.value, style: const TextStyle(color: Colors.white, fontSize: 12)),
                        ),
                      ],
                    ],
                  ),
                ),

                // 右側：モデルの中の名前の一覧（スクロールできる）
                if (nodeNames.value.isNotEmpty)
                  Positioned(
                    right: 8,

                    top: 8,

                    bottom: 8,

                    width: nodeListWidth,

                    child: Container(
                      padding: const EdgeInsets.all(8),

                      decoration: darkPanelDecoration,

                      child: SingleChildScrollView(
                        child: Text(
                          nodeNames.value.join('\n'),

                          style: const TextStyle(color: Colors.white, fontSize: 11),
                        ),
                      ),
                    ),
                  ),

                // 下：回転と動きの切り替え（右の一覧に重ならないようにする）
                Positioned(
                  left: 8,

                  right: 8 + nodeListWidth + 8,

                  bottom: 8,

                  child: Container(
                    padding: const EdgeInsets.all(8),

                    decoration: panelDecoration,

                    child: Wrap(
                      spacing: 8,

                      runSpacing: 8,

                      alignment: WrapAlignment.center,

                      children: <Widget>[
                        FilledButton.tonal(
                          onPressed: () => rotating.value = !rotating.value,

                          child: Text(rotating.value ? '回転停止' : '回転'),
                        ),

                        for (final String name in clips.value.keys)
                          // ignore: prefer_if_elements_to_conditional_expressions
                          name == activeClipName.value
                              ? FilledButton(onPressed: () => playClip(name), child: Text(name))
                              : OutlinedButton(onPressed: () => playClip(name), child: Text(name)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// モデルの中の名前を、親子の深さ（字下げ）付きで集める
void _collectNodeNames(scene3d.Node node, int depth, List<String> lines) {
  final String indent = '  ' * depth;

  final String name = node.name.isEmpty ? '(名前なし)' : node.name;

  lines.add('$indent$name');

  for (final scene3d.Node child in node.children) {
    _collectNodeNames(child, depth + 1, lines);
  }
}
