/// 播放页歌词区三态测试（lib/src/components/now_playing_lyrics.dart）
///
/// 钉住用户认可的三态：
///   ① 正常播放：既没有游标线也没有圆角块；
///   ② 拖动中：只有游标线；
///   ③ 松手后：游标线消失，出现整行圆角块。
/// 另加一条点击行 seek 的回归（松手不 seek，点击才 seek）。
///
/// 模拟数据：内存数据库 + 假播放器（记录 seek 调用）+ 固定歌词 Provider。
library;

import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:uiv2/src/components/now_playing_lyrics.dart';
import 'package:uiv2/src/design/theme.dart';
import 'package:uiv2/src/design/tokens.dart';
import 'package:uiv2/src/providers/providers.dart';

/// 假播放缓存（歌词区不碰缓存，只需满足 Provider 依赖）
class _FakeCache implements AudioCache {
  @override
  Future<void> init() async {}
  @override
  Set<String> get cachedKeys => const {};
  @override
  bool isCached(String songKey) => false;
  @override
  String? localUrlFor(String songKey) => null;
  @override
  Future<String?> downloadedUrlFor(Song song) async => null;
  @override
  Future<void> cacheAfterPlay(Song song, String url,
      {Map<String, String>? headers}) async {}
  @override
  Future<int> sizeOnDisk() async => 0;
  @override
  Future<void> clear() async {}
  @override
  Stream<void> get changes => const Stream.empty();
}

/// 假播放器：记录 seek 目标，其余成员只满足接口
class _FakePlayer implements Player {
  /// seek 过的位置
  final List<Duration> seeks = [];

  @override
  Stream<PlayerState> get stateStream => const Stream.empty();
  @override
  Stream<int> get positionStream => const Stream.empty();
  @override
  Stream<int> get durationStream => const Stream.empty();
  @override
  PlayerState get currentState => PlayerState.idle;
  @override
  int get currentPosition => 0;
  @override
  int get currentDuration => 0;
  @override
  double get volume => 1;
  @override
  PlayMode get playMode => PlayMode.listLoop;
  @override
  set playMode(PlayMode mode) {}
  @override
  List<Song> get queue => const [];
  @override
  int get currentIndex => -1;
  @override
  void setQueue(List<Song> songs) {}
  @override
  Future<void> play(Song song) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> next() async {}
  @override
  Future<void> previous() async {}
  @override
  Future<void> jumpToIndex(int index) async {}
  @override
  Future<void> prepareAt(int index,
      {Duration position = Duration.zero}) async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('假播放器未实现该成员');
}

/// 固定歌词：不触发音乐源请求，直接给出 30 行（超过一屏，才拖得动）
class _FixedLyrics extends LyricsNotifier {
  _FixedLyrics(this.fixed);

  final Lyrics? fixed;

  @override
  Lyrics? build() => fixed;
}

Lyrics _lyrics() => Lyrics(
      songId: 'demo#1',
      sourceId: 'demo',
      lines: [
        for (var i = 0; i < 30; i++)
          LyricLine(
            time: Duration(seconds: i * 5),
            text: '第 $i 句歌词',
          ),
      ],
    );

void main() {
  late ProviderContainer container;
  late _FakePlayer player;
  late _FakeCache cache;

  /// 建容器；[lyrics] 为 null 表示来源没有歌词
  void build({Lyrics? lyrics}) {
    final db = InMemoryDatabaseProvider();
    player = _FakePlayer();
    cache = _FakeCache();
    container = ProviderContainer(
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        playerProvider.overrideWithValue(player),
        sourceManagerProvider.overrideWithValue(SourceManager()),
        audioCacheProvider.overrideWithValue(cache),
        lyricsProvider.overrideWith(() => _FixedLyrics(lyrics)),
      ],
    );
  }

  tearDown(() => container.dispose());

  /// 渲染歌词区（400×600，暗色令牌）
  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: UiV2Theme(
          tokens: UiV2Tokens.of(Brightness.dark),
          child: MaterialApp(
            theme: UiV2DesignTheme.dark(),
            home: const Scaffold(
              body: SizedBox(
                width: 400,
                height: 600,
                child: NowPlayingLyricsView(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    // 首帧之后才灌进度并做活动行对齐，多推几帧让滚动/对齐落定
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// 容器初始化后把播放进度拨到 30s（第 6 句附近）
  void seekToStart() {
    container.read(positionProvider.notifier).set(const Duration(seconds: 30));
  }

  testWidgets('没有歌词时显示空态，不渲染歌词视图', (tester) async {
    build();
    await pump(tester);

    expect(find.text('这首歌的来源没有提供歌词'), findsOneWidget);
    expect(find.byKey(const ValueKey('lyrics-cursor-line')), findsNothing);
    expect(find.byKey(const ValueKey('lyrics-selection-block')), findsNothing);
  });

  testWidgets('正常播放：既无游标线也无圆角块', (tester) async {
    build(lyrics: _lyrics());
    seekToStart();
    await pump(tester);

    expect(find.byKey(const ValueKey('lyrics-cursor-line')), findsNothing);
    expect(find.byKey(const ValueKey('lyrics-selection-block')), findsNothing);
  });

  testWidgets('拖动中只有游标线，松手后变成圆角块', (tester) async {
    build(lyrics: _lyrics());
    seekToStart();
    await pump(tester);

    final gesture = await tester.startGesture(tester.getCenter(find.byType(NowPlayingLyricsView)));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('lyrics-cursor-line')),
      findsOneWidget,
      reason: '拖动中必须显示游标线',
    );
    expect(
      find.byKey(const ValueKey('lyrics-selection-block')),
      findsNothing,
      reason: '拖动中不能出现圆角块',
    );

    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('lyrics-cursor-line')),
      findsNothing,
      reason: '松手后游标线必须消失',
    );
    expect(
      find.byKey(const ValueKey('lyrics-selection-block')),
      findsOneWidget,
      reason: '松手后必须出现整行圆角块',
    );
  });

  testWidgets('点击歌词行 seek 到该行时间（松手本身不 seek）', (tester) async {
    build(lyrics: _lyrics());
    seekToStart();
    await pump(tester);

    // 拖动后松手：不 seek
    final gesture = await tester.startGesture(tester.getCenter(find.byType(NowPlayingLyricsView)));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(player.seeks, isEmpty, reason: '松手只保持选中，不跳播放位置');

    // 点击某一行：seek。活动行对齐在 0.35 高度，就点那里（点行间空隙不触发）
    final rect = tester.getRect(find.byType(NowPlayingLyricsView));
    await tester.tapAt(Offset(rect.center.dx, rect.top + rect.height * 0.35));
    await tester.pumpAndSettle();
    expect(player.seeks, hasLength(1));
  });
}
