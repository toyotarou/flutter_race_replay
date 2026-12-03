/// 共通で使う小さな関数・拡張をまとめる場所
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// 文字列を数値に変換する拡張（変換できなければ null）
extension StringToNumber on String? {
  ////////////////////////

  /// "12" → 12
  int? toInt() {
    final String? value = this?.trim();

    if (value == null || value.isEmpty) {
      return null;
    }

    return int.tryParse(value);
  }

  ////////////////////////

  /// "35.1" → 35.1
  double? toDouble() {
    final String? value = this?.trim();

    if (value == null || value.isEmpty) {
      return null;
    }

    return double.tryParse(value);
  }

  ////////////////////////

  /// 走破タイムを秒にする。"1:51.4" → 111.4、"59.1" → 59.1
  double? toRaceSeconds() {
    final String? value = this?.trim();

    if (value == null || value.isEmpty) {
      return null;
    }

    final List<String> parts = value.split(':');

    if (parts.length == 1) {
      return double.tryParse(parts[0]);
    }

    if (parts.length == 2) {
      final int? minutes = int.tryParse(parts[0]);

      final double? seconds = double.tryParse(parts[1]);

      if (minutes == null || seconds == null) {
        return null;
      }

      return minutes * 60 + seconds;
    }

    return null;
  }

  ////////////////////////
}

/////////////////////////////////////////////

/// 日付の部分だけを取り出す（"2026-05-30 00:00:00" → "2026-05-30"）。空なら空文字
String toDateOnly(Object? value) {
  final String text = value?.toString().trim() ?? '';

  return text.length >= 10 ? text.substring(0, 10) : text;
}

/////////////////////////////////////////////

/// 縦向き（基本の向き）
const List<DeviceOrientation> portraitOrientations = <DeviceOrientation>[DeviceOrientation.portraitUp];

/// 横向き（レースの画面。左右どちらに倒しても横長のまま）
const List<DeviceOrientation> landscapeOrientations = <DeviceOrientation>[
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

/// 横向きで開いているレースの画面の数（平面から3Dを開くと2つ重なるので数える）
int _landscapeScreenCount = 0;

/// この画面を開いている間だけ横向きにする（レースの画面が全部閉じたら縦向きに戻す）
void useLandscapeOrientation() {
  useEffect(() {
    _landscapeScreenCount++;

    SystemChrome.setPreferredOrientations(landscapeOrientations);

    return () {
      _landscapeScreenCount--;

      if (_landscapeScreenCount <= 0) {
        _landscapeScreenCount = 0;

        SystemChrome.setPreferredOrientations(portraitOrientations);
      }
    };
  }, const <Object?>[]);
}

/////////////////////////////////////////////

/// 馬番から枠番を求める（JRA の決め方。18頭立ては未対応）
///
/// 16頭立てまでは、頭数が足りない分だけ前の枠が1頭ずつになり、残りを2頭ずつ入れる
int frameNumberOf(int horseNumber, int numberOfHorses) {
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

/// 枠の色（1枠 白・2枠 黒・3枠 赤・4枠 青・5枠 黄・6枠 緑・7枠 橙・8枠 桃）
Color frameColorOf(int frame) {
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

/// 枠の色の上に乗せる文字の色（明るい枠は黒文字、暗い枠は白文字）
Color frameTextColorOf(int frame) {
  switch (frame) {
    case 1:
    case 5:
    case 8:
      return Colors.black;
    default:
      return Colors.white;
  }
}
