import 'package:flutter/material.dart';

import '../../utility/functions.dart';

/// 馬番の列（○の上に馬名、○の下に今の順位、その下に最終順位）。3Dと平面のレース画面の上に出す。
/// 3Dでは押すとその馬の視点、もう一度押すと解除。平面では押せない（onSelected が null）
class HorseRankBar extends StatelessWidget {
  const HorseRankBar({
    super.key,
    required this.horseNumbers,
    required this.numberOfHorses,
    this.selectedHorseNumber,
    required this.currentRanks,
    required this.horseNames,
    required this.finalRanks,
    this.blackHorseNumber,
    this.onSelected,
  });

  /// 列の高さ（馬名・○・今の順位・最終順位と、黒馬の白い枠が入る高さ）
  static const double barHeight = 108;

  /// 馬番の○の大きさ（馬名もこの幅に収める）
  static const double chipSize = 40;

  /// 黒馬を囲む白い枠の太さ
  static const double blackHorseBorderWidth = 3;

  final List<int> horseNumbers;

  final int numberOfHorses;

  final int? selectedHorseNumber;

  final Map<int, int> currentRanks;

  /// 馬名（馬番 → 馬名）
  final Map<int, String> horseNames;

  /// 最終順位（馬番 → 着順。0 は取消・中止など）
  final Map<int, int> finalRanks;

  /// 黒馬の馬番（null なら黒馬なし）
  final int? blackHorseNumber;

  /// 馬番を押したとき（null なら押せない）
  final ValueChanged<int?>? onSelected;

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
      height: barHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,

        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),

        children: <Widget>[
          for (final int horseNumber in horseNumbers)
            Padding(
              padding: const EdgeInsets.only(right: 6),

              child: GestureDetector(
                onTap: onSelected == null ? null : () => onSelected!(horseNumber),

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
                      // ○の上に馬名（8px）。○の幅を広げないように、はみ出す分は「…」にする
                      SizedBox(
                        width: chipSize,

                        child: Text(
                          horseNames[horseNumber] ?? '',
                          style: const TextStyle(fontSize: 8),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),

                      FrameChip(
                        horseNumber: horseNumber,

                        numberOfHorses: numberOfHorses,

                        size: chipSize,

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

//////////////////////////////////////

/// 枠色の丸に馬番を書いたもの
class FrameChip extends StatelessWidget {
  const FrameChip({
    super.key,
    required this.horseNumber,
    required this.numberOfHorses,
    this.size = 22,
    this.selected = false,
  });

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
