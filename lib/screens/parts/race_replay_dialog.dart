import 'package:flutter/material.dart';

/// アプリ共通のダイアログ（黒に近い背景・角丸）。画面の外をタップすると閉じる。
/// 馬眼力の OddsFinderDialog と同じ作り（上下左右の余白で大きさを縮められる）。
// ignore: non_constant_identifier_names
Future<void> RaceReplayDialog({
  required BuildContext context,
  required Widget widget,
  double paddingTop = 0,
  double paddingRight = 0,
  double paddingBottom = 0,
  double paddingLeft = 0,
  bool clearBarrierColor = false,
}) {
  // ignore: inference_failure_on_function_invocation
  return showDialog(
    context: context,
    barrierColor: clearBarrierColor ? Colors.transparent : Colors.black.withValues(alpha: 0.6),
    builder: (_) {
      return Container(
        padding: EdgeInsets.only(top: paddingTop, right: paddingRight, bottom: paddingBottom, left: paddingLeft),
        child: Dialog(
          backgroundColor: const Color(0xF0181818),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
          insetPadding: const EdgeInsets.all(30),
          child: widget,
        ),
      );
    },
  );
}
