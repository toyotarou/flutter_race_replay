/// 共通で使う小さな関数・拡張をまとめる場所
library;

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
