import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

// FutureProviderFamily の型名を書くため（hooks_riverpod からは出ていない）
// ignore: implementation_imports, depend_on_referenced_packages
import 'package:riverpod/src/providers/future_provider.dart';

import '../models/race_replay.dart';
import '../models/race_search.dart';
import '../utility/functions.dart';

/// API から読めなかったとき・再生できないときに出すエラー（画面にそのまま出す文）
class RaceApiException implements Exception {
  RaceApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/////////////////////////////////////////////

/// baganriki.com の API からレースのデータを読む（サーバ側には手を入れず、今ある API だけを使う）
///
/// 再生できるレース・馬は API では分からないので、サーバが毎晩データベースから作る一覧のファイルを読む
/// （https://baganriki.com/race_replay/replayable_races.txt・replayable_horses.txt。
///  作っているのは Laravel の keiba:makeRaceReplayList。毎晩 0:20 に動く）
class RaceApi {
  /// API のサーバー
  static const String apiHost = 'baganriki.com';

  /// API のパスの頭
  static const String apiBasePath = 'api';

  /// API を呼んで、返ってきた data の中身（行の一覧）を返す
  static Future<List<Map<String, dynamic>>> getRows(String functionName, Map<String, String> query) async {
    final Uri uri = Uri.https(apiHost, '/$apiBasePath/$functionName', query);

    final http.Response response;

    try {
      response = await http.get(uri, headers: <String, String>{'Accept': 'application/json'});
    } catch (error) {
      throw RaceApiException('サーバーにつながりませんでした\n$error');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RaceApiException('サーバーからエラーが返りました（${response.statusCode}）\n$uri');
    }

    final Object? body = jsonDecode(utf8.decode(response.bodyBytes));

    if (body is! Map<String, dynamic>) {
      throw RaceApiException('サーバーから返ったデータの形が正しくありません\n$uri');
    }

    final Object? data = body['data'];

    if (data is! List) {
      throw RaceApiException('サーバーから返ったデータに一覧がありません\n$uri');
    }

    return data.whereType<Map<String, dynamic>>().toList();
  }

  /// その年のレースの一覧（日付・場所・レース番号の順）
  static Future<List<RaceKey>> fetchRaceList(int year) async {
    final List<Map<String, dynamic>> rows = await getRows(
      'getHorseOddsFinderRaceResultHistoryRaceList',
      <String, String>{'year': '$year'},
    );

    return rows.map(RaceKey.fromJson).toList();
  }

  /// その馬が出走したレースのうち、再生できるもの（新しい順）
  static Future<List<HorseRaceRecord>> fetchHorseRaces(String horseName) async {
    final List<Map<String, dynamic>> records = await getRows(
      'getHorseOddsFinderHorseBattleRecord',
      <String, String>{'name': horseName},
    );

    final List<Map<String, dynamic>> runs = await getRows(
      'getHorseOddsFinderShutsubaHistory',
      <String, String>{'names': horseName},
    );

    // タイムと上がり3ハロンがある走（日付・場所・レース番号）
    final Set<String> timedRaces = <String>{
      for (final Map<String, dynamic> run in runs)
        if (_hasTime(run)) _runKey(run['date'], run['basho_code'], run['race']),
    };

    // 再生できるレース（assets の一覧）
    final Map<String, String> replayableRaces = await loadReplayableRaceKeys();

    final List<HorseRaceRecord> races = records.map((Map<String, dynamic> record) {
      final String raceKey = _runKey(record['date'], record['basho_code'], record['race']);

      return HorseRaceRecord.fromJson(
        record,
        replayable: timedRaces.contains(raceKey) && replayableRaces.containsKey(raceKey),
      );
    }).toList();

    // API は古い順で返すので、逆にして新しい順にする
    return races.reversed.where((HorseRaceRecord race) => race.replayable).toList();
  }

  /// 一覧のファイルを置いている場所
  static const String replayListPath = '/race_replay';

  /// 一覧のファイル（テキスト）をサーバから読む。
  /// Cloudflare に古いファイル（控え）を返されないように、読むたびに変わる値（今の時刻）を後ろに付ける
  static Future<String> getReplayListText(String fileName) async {
    final int timeStamp = DateTime.now().millisecondsSinceEpoch;

    final Uri uri = Uri.https(apiHost, '$replayListPath/$fileName', <String, String>{'t': '$timeStamp'});

    final http.Response response;

    try {
      response = await http.get(uri);
    } catch (error) {
      throw RaceApiException('サーバにつながりませんでした\n$error');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RaceApiException('再生できるレースの一覧を読めませんでした（${response.statusCode}）\n$uri');
    }

    return utf8.decode(response.bodyBytes);
  }

  /// 再生できるレース（成立レース）の一覧のファイル
  /// 1行が1日：「YYMMDD:場所コード2桁＋レース番号2桁＋距離,…」 例 260530:08101800ダ = 2026-05-30 京都(08) 10R ダ1800m
  static const String replayableRacesFile = 'replayable_races.txt';

  /// 読んだ「再生できるレース」（一度読んだら、アプリを起動し直すまで使い回す。読めなかったときは次にまた読む）
  static Future<Map<String, String>>? _replayableRaceKeys;

  /// 再生できるレースをサーバから読む（日付｜場所｜レース番号 → 距離の文字。例 '1800ダ'）
  static Future<Map<String, String>> loadReplayableRaceKeys() {
    return _replayableRaceKeys ??= getReplayListText(replayableRacesFile).then((String text) {
      final Map<String, String> keys = <String, String>{};

      for (final String rawLine in const LineSplitter().convert(text)) {
        final String line = rawLine.trim();

        // 空の行と「#」で始まる説明の行は飛ばす
        if (line.isEmpty || line.startsWith('#') || !line.contains(':')) {
          continue;
        }

        final String yymmdd = line.substring(0, line.indexOf(':'));

        if (yymmdd.length != 6) {
          continue;
        }

        final String date = '20${yymmdd.substring(0, 2)}-${yymmdd.substring(2, 4)}-${yymmdd.substring(4, 6)}';

        for (final String code in line.substring(line.indexOf(':') + 1).split(',')) {
          // 頭の4文字が場所とレース番号、残りが距離（距離のない古い形でも読める）
          if (code.length >= 4) {
            keys[_runKey(date, code.substring(0, 2), code.substring(2, 4))] = code.substring(4);
          }
        }
      }

      return keys;
    }).catchError((Object error, StackTrace stack) {
      _replayableRaceKeys = null;

      Error.throwWithStackTrace(error, stack);
    });
  }

  /// 再生できる馬の一覧のファイル（成立レースを走った馬。「/」区切り）
  static const String replayableHorsesFile = 'replayable_horses.txt';

  /// 読んだ「再生できる馬」（一度読んだら、アプリを起動し直すまで使い回す。読めなかったときは次にまた読む）
  static Future<List<String>>? _replayableHorseNames;

  /// 再生できる馬の名前をサーバから読む（あいうえお順）
  static Future<List<String>> loadReplayableHorseNames() {
    return _replayableHorseNames ??= getReplayListText(replayableHorsesFile).then((String text) {
      return <String>[
        for (final String line in const LineSplitter().convert(text))
          if (!line.trim().startsWith('#'))
            for (final String name in line.split('/'))
              if (name.trim().isNotEmpty) name.trim(),
      ];
    }).catchError((Object error, StackTrace stack) {
      _replayableHorseNames = null;

      Error.throwWithStackTrace(error, stack);
    });
  }

  /// 再生できるレースの一覧（新しい順。同じ日は場所・レース番号の順）
  static Future<List<RaceKey>> fetchAllReplayableRaces() async {
    final Map<String, String> replayableRaces = await loadReplayableRaceKeys();

    // 一覧に入っている年（日付｜… の頭4文字）
    final Set<int> years = <int>{for (final String key in replayableRaces.keys) key.substring(0, 4).toInt() ?? 0}
      ..remove(0);

    // 一覧のファイルには開催回・日次・レース名がないので、年ごとのレースの一覧を API から取って突き合わせる（同時に聞く）
    final List<List<RaceKey>> racesOfYears = await Future.wait(years.map(fetchRaceList));

    final List<RaceKey> races = <RaceKey>[
      for (final List<RaceKey> yearRaces in racesOfYears)
        for (final RaceKey race in yearRaces)
          if (replayableRaces[_runKey(race.date, race.bashoCode, race.race)] case final String course)
            race.withCourse(course),
    ];

    races.sort((RaceKey a, RaceKey b) {
      final int byDate = b.date.compareTo(a.date);

      if (byDate != 0) {
        return byDate;
      }

      final int byVenue = a.bashoCode.compareTo(b.bashoCode);

      return byVenue != 0 ? byVenue : a.race.compareTo(b.race);
    });

    return races;
  }

  /// 1レース分の再生用データを作る（全出走馬＋タイムがある馬の走りの記録）
  static Future<RaceReplay> fetchRaceReplay(RaceKey race) async {
    // 全出走馬（馬番・馬名・着順・人気）
    final List<Map<String, dynamic>> runners = await getRows(
      'getHorseOddsFinderRaceResultHistoryRaceContents',
      race.toQuery(),
    );

    if (runners.isEmpty) {
      throw RaceApiException('このレースの出走馬が見つかりませんでした');
    }

    final List<String> names = runners
        .map((Map<String, dynamic> runner) => runner['name']?.toString() ?? '')
        .where((String name) => name.isNotEmpty)
        .toList();

    // 出走馬の走りの記録（タイム・上がり・コーナー順位）。ほかのレースの分も来るので、このレースの分だけ残す
    final List<Map<String, dynamic>> histories = await getRows(
      'getHorseOddsFinderShutsubaHistory',
      <String, String>{'names': names.join('/')},
    );

    final String raceKey = _runKey(race.date, race.bashoCode, race.race);

    final Map<String, Map<String, dynamic>> runsByName = <String, Map<String, dynamic>>{
      for (final Map<String, dynamic> run in histories)
        if (_runKey(run['date'], run['basho_code'], run['race']) == raceKey && _hasTime(run))
          run['name']?.toString() ?? '': run,
    };

    if (runsByName.isEmpty) {
      throw RaceApiException('このレースはタイムのデータがないため、再生できません');
    }

    // 距離・芝ダート・馬場状態は、どれか1頭の記録から読む（例：1800ダ）
    final Map<String, dynamic> anyRun = runsByName.values.first;

    final String distanceText = anyRun['dist']?.toString() ?? '';

    final int distanceMeters = RegExp(r'\d+').firstMatch(distanceText)?.group(0).toInt() ?? 0;

    final String surface = distanceText.contains('芝')
        ? 'turf'
        : distanceText.contains('ダ')
        ? 'dirt'
        : '';

    final List<HorseResult> horses = runners.map((Map<String, dynamic> runner) {
      final String name = runner['name']?.toString() ?? '';

      final Map<String, dynamic>? run = runsByName[name];

      return HorseResult(
        name: name,
        finishingPosition: runner['finishing_position']?.toString().toInt() ?? 0,
        horseNumber: runner['num']?.toString().toInt() ?? 0,
        popularity: runner['popularity_rank']?.toString().toInt() ?? 0,
        jockey: run?['jockey']?.toString() ?? '',
        finishTime: run?['time']?.toString() ?? '',
        last3f: _last3fNumber(run?['last_3f']),
        cornerPositions: _cornerPositions(run),
        marginSeconds: run?['fin_time_diff']?.toString() ?? '',
      );
    }).toList();

    return RaceReplay(
      raceDate: race.date,
      venue: race.venue,
      raceNumber: race.race,
      raceName: race.raceName,
      distanceMeters: distanceMeters,
      surface: surface,
      trackCondition: anyRun['condition']?.toString() ?? '',
      horses: horses,
    );
  }

  /// 同じ走かどうかを見分ける文字（日付｜場所｜レース番号）。API ごとに日付の書き方や数字・文字の違いがあるのでそろえる
  static String _runKey(Object? date, Object? bashoCode, Object? race) {
    return '${toDateOnly(date)}|${bashoCode?.toString() ?? ''}|${race?.toString().toInt() ?? 0}';
  }

  /// タイムと上がり3ハロンが両方あるか
  static bool _hasTime(Map<String, dynamic> run) {
    final String time = run['time']?.toString().trim() ?? '';

    final String last3f = run['last_3f']?.toString().trim() ?? '';

    return time.isNotEmpty && last3f.isNotEmpty;
  }

  /// 上がり3ハロンの数字だけ取り出す（例：「3F 38.4」→「38.4」）
  static String _last3fNumber(Object? value) {
    return RegExp(r'\d+\.\d+').firstMatch(value?.toString() ?? '')?.group(0) ?? '';
  }

  /// コーナー順位を、入っている分だけ前から並べる（短い距離は2つだけのこともある）
  static List<int> _cornerPositions(Map<String, dynamic>? run) {
    if (run == null) {
      return <int>[];
    }

    final List<int> corners = <int>[];

    for (final String column in <String>['corner_1', 'corner_2', 'corner_3', 'corner_4']) {
      final int? position = run[column]?.toString().toInt();

      if (position != null && position > 0) {
        corners.add(position);
      }
    }

    return corners;
  }
}

/////////////////////////////////////////////

/// 失敗したときのやり直し（「タイムのデータがない」など、何度聞いても同じ答えのときはやり直さない）
Duration? _retryUnlessRaceApiError(int retryCount, Object error) {
  if (error is RaceApiException || retryCount >= 3) {
    return null;
  }

  return Duration(milliseconds: 200 * (1 << retryCount));
}

/// 再生できるレースの一覧（全部の年。新しい順）
final FutureProvider<List<RaceKey>> allReplayableRacesProvider = FutureProvider<List<RaceKey>>(
  (Ref ref) => RaceApi.fetchAllReplayableRaces(),
  retry: _retryUnlessRaceApiError,
);

/// 再生できる馬のうち、馬名のどこかに入れた文字が入っている馬（空なら全馬）。API は呼ばない
final FutureProviderFamily<List<String>, String> replayableHorseNamesProvider =
    FutureProvider.family<List<String>, String>((Ref ref, String filterText) async {
      final List<String> names = await RaceApi.loadReplayableHorseNames();

      return names.where((String name) => name.contains(filterText)).toList();
    }, retry: _retryUnlessRaceApiError);

/// その馬が出走したレースの一覧
final FutureProviderFamily<List<HorseRaceRecord>, String> horseRacesProvider =
    FutureProvider.family<List<HorseRaceRecord>, String>(
      (Ref ref, String horseName) => RaceApi.fetchHorseRaces(horseName),
      retry: _retryUnlessRaceApiError,
    );

/// 1レース分の再生用データ（API から作る）
final FutureProviderFamily<RaceReplay, RaceKey> apiRaceReplayProvider = FutureProvider.family<RaceReplay, RaceKey>(
  (Ref ref, RaceKey race) => RaceApi.fetchRaceReplay(race),
  retry: _retryUnlessRaceApiError,
);

/////////////////////////////////////////////

/// お試しレース（桃山S）の全データ
const String fullRaceAssetPath = 'assets/races/kyoto_20260530_race10.json';

/// お試しレース（桃山S）の最低限データ（必須の項目＋表示用の馬名・着順だけ）
const String minimumRaceAssetPath = 'assets/races/kyoto_20260530_race10_minimum.json';

/// お試しレースのデータを assets の JSON から読む
final FutureProviderFamily<RaceReplay, String> raceReplayProvider = FutureProvider.family<RaceReplay, String>((
  Ref ref,
  String assetPath,
) async {
  final String text = await rootBundle.loadString(assetPath);

  final Object? json = jsonDecode(text);

  if (json is! Map<String, dynamic>) {
    throw const FormatException('レースのデータの形が正しくありません');
  }

  return RaceReplay.fromJson(json);
});
