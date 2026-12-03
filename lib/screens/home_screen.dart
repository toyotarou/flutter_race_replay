import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../data/race_api.dart';
import '../models/race_search.dart';

/// ホーム画面：レースから探す・馬から探す（縦向き）
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  /// 探すボタンの大きさ
  static const Size searchButtonSize = Size(240, 96);

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: <Widget>[
              Text('レース展開リプレイ', style: textTheme.headlineSmall),

              const SizedBox(height: 32),

              // 幅が足りなければ2段にする（縦向きでは2段、横向きでは横に並ぶ）
              Wrap(
                alignment: WrapAlignment.center,

                spacing: 32,

                runSpacing: 16,

                children: <Widget>[
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(minimumSize: searchButtonSize, textStyle: textTheme.titleMedium),

                    onPressed: () => context.push('/raceSearch'),

                    icon: const Icon(Icons.flag),

                    label: const Text('レースから探す'),
                  ),

                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(minimumSize: searchButtonSize, textStyle: textTheme.titleMedium),

                    onPressed: () => context.push('/horseSearch'),

                    icon: const Icon(Icons.search),

                    label: const Text('馬から探す'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/////////////////////////////////////////////

/// 一覧の画面のメッセージの文字（読み込み失敗・見つからないなど）
TextStyle? _messageStyle(BuildContext context) {
  return Theme.of(context).textTheme.titleMedium;
}

/// 一覧の1行の下地
const Color _rowColor = Color(0xFF2C2C2C);

/// 最後に選んだ行の下地（レースの画面から戻ったときに、どれを選んでいたか分かるように少し緑がかった色）
const Color _selectedRowColor = Color(0xFF34503D);

/////////////////////////////////////////////

/// 「3D」「平面」の2つのボタン（3Dが主、平面は従）。
/// 一覧の画面の上に再生の画面を重ねて開くので、「←」で戻ると一覧（絞り込みやスクロール位置も）がそのまま残っている
class _ReplayButtons extends StatelessWidget {
  const _ReplayButtons({required this.request, required this.onOpen});

  final ReplayRequest request;

  /// 再生の画面を開く直前に呼ぶ（選んだ行に色を付けるため）
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    void open(String path) {
      onOpen();

      context.push(path, extra: request);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,

      children: <Widget>[
        FilledButton(onPressed: () => open('/race3d'), child: const Text('3D')),

        const SizedBox(width: 8),

        OutlinedButton(onPressed: () => open('/raceFlat'), child: const Text('平面')),
      ],
    );
  }
}

/////////////////////////////////////////////

/// レースから探す画面：再生できるレース（成立レース）を、新しい順に1つの一覧で出す
class RaceSearchScreen extends HookConsumerWidget {
  const RaceSearchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<RaceKey>> racesAsync = ref.watch(allReplayableRacesProvider);

    /// 最後に再生したレース（その行に色を付ける）
    final ValueNotifier<RaceKey?> lastOpenedRace = useState<RaceKey?>(null);

    final TextStyle? messageStyle = _messageStyle(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(racesAsync.hasValue ? 'レースから探す（${racesAsync.value!.length}件）' : 'レースから探す'),
      ),

      body: racesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),

        error: (Object error, StackTrace stack) => Center(child: Text('$error', style: messageStyle)),

        data: (List<RaceKey> races) {
          if (races.isEmpty) {
            return Center(child: Text('再生できるレースがありません', style: messageStyle));
          }

          return ListView.separated(
            padding: const EdgeInsets.all(12),

            itemCount: races.length,

            separatorBuilder: (_, _) => const SizedBox(height: 6),

            itemBuilder: (BuildContext context, int index) {
              final RaceKey race = races[index];

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),

                decoration: BoxDecoration(
                  color: race == lastOpenedRace.value ? _selectedRowColor : _rowColor,
                  borderRadius: BorderRadius.circular(12),
                ),

                child: Row(
                  children: <Widget>[
                    // 縦向きで幅が狭いので、「日付・芝ダートと距離」と「レース名」の2行に分ける
                    Expanded(
                      child: Text(
                        '${race.date}  ${race.courseLabel}\n${race.label}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),

                    _ReplayButtons(
                      request: ReplayRequest(race: race),
                      onOpen: () => lastOpenedRace.value = race,
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/////////////////////////////////////////////

/// 馬から探す画面：再生できる馬の一覧（絞り込みあり）。馬を選ぶと、その馬のレースの画面を開く
class HorseSearchScreen extends HookConsumerWidget {
  const HorseSearchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextEditingController filterController = useTextEditingController();

    /// 絞り込みの文字（空なら全馬）
    final ValueNotifier<String> filterText = useState('');

    /// 最後に選んだ馬（その行に色を付ける）
    final ValueNotifier<String?> lastSelectedHorse = useState<String?>(null);

    final AsyncValue<List<String>> namesAsync = ref.watch(replayableHorseNamesProvider(filterText.value));

    final TextStyle? messageStyle = _messageStyle(context);

    return Scaffold(
      // 頭数は絞り込んだあとの数（絞り込みが空なら全馬の数）
      appBar: AppBar(
        title: Text(namesAsync.hasValue ? '馬から探す（${namesAsync.value!.length}頭）' : '馬から探す'),
      ),

      body: Padding(
        padding: const EdgeInsets.all(12),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),

              decoration: BoxDecoration(color: _rowColor, borderRadius: BorderRadius.circular(12)),

              child: TextField(
                controller: filterController,

                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: '絞り込み（馬名の一部。例：テーオー）',
                  icon: Icon(Icons.filter_list),
                ),

                onChanged: (String value) => filterText.value = value.trim(),
              ),
            ),

            const SizedBox(height: 12),

            Expanded(
              child: namesAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),

                error: (Object error, StackTrace stack) => Center(child: Text('$error', style: messageStyle)),

                data: (List<String> names) {
                  if (names.isEmpty) {
                    return Center(child: Text('「${filterText.value}」が入っている、再生できる馬はいません', style: messageStyle));
                  }

                  return ListView.separated(
                    itemCount: names.length,

                    separatorBuilder: (_, _) => const SizedBox(height: 6),

                    itemBuilder: (BuildContext context, int index) {
                      return Material(
                        color: names[index] == lastSelectedHorse.value ? _selectedRowColor : _rowColor,

                        borderRadius: BorderRadius.circular(12),

                        child: ListTile(
                          dense: true,

                          title: Text(names[index]),

                          trailing: const Icon(Icons.chevron_right),

                          onTap: () {
                            lastSelectedHorse.value = names[index];

                            context.push('/horseRaces', extra: names[index]);
                          },
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/////////////////////////////////////////////

/// 選んだ馬の出走レースの画面：再生できるものだけ（新しい順）。この馬を黒馬にして再生する
class HorseRaceScreen extends HookConsumerWidget {
  const HorseRaceScreen({super.key, required this.horseName});

  final String horseName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<HorseRaceRecord>> racesAsync = ref.watch(horseRacesProvider(horseName));

    /// 最後に再生したレース（その行に色を付ける）
    final ValueNotifier<RaceKey?> lastOpenedRace = useState<RaceKey?>(null);

    final TextStyle? messageStyle = _messageStyle(context);

    return Scaffold(
      appBar: AppBar(title: Text('$horseName の出走レース')),

      body: racesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),

        error: (Object error, StackTrace stack) => Center(child: Text('$error', style: messageStyle)),

        data: (List<HorseRaceRecord> records) {
          if (records.isEmpty) {
            return Center(child: Text('再生できるレースが見つかりません', style: messageStyle));
          }

          return ListView.separated(
            padding: const EdgeInsets.all(12),

            itemCount: records.length,

            separatorBuilder: (_, _) => const SizedBox(height: 6),

            itemBuilder: (BuildContext context, int index) {
              final HorseRaceRecord record = records[index];

              final String finishLabel = record.finishingPosition > 0 ? '${record.finishingPosition}着' : '-';

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),

                decoration: BoxDecoration(
                  color: record.race == lastOpenedRace.value ? _selectedRowColor : _rowColor,
                  borderRadius: BorderRadius.circular(12),
                ),

                child: Row(
                  children: <Widget>[
                    // 縦向きで幅が狭いので、「日付・馬番・着順」「レース名」「コース・距離」の3行に分ける
                    Expanded(
                      child: Text(
                        '${record.race.date}  ${record.horseNumber}番  $finishLabel\n'
                        '${record.race.label}\n'
                        '${record.course}${record.distanceMeters}m',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),

                    _ReplayButtons(
                      request: ReplayRequest(race: record.race, blackHorseName: horseName),
                      onOpen: () => lastOpenedRace.value = record.race,
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
