/// 迷你播放条文字区（歌手 - 歌曲名）的滚动与渐隐回归测试。
///
/// 背景：需求要求迷你条把「歌手 + 歌名」放一行，超宽时循环滚动、两端轻微渐隐。
/// 这里锁定两点：
///   * 文本放得下时不滚动、不渐隐，完整显示；
///   * 文本超宽时出现滚动位移，且随时间变化。
library;

import 'package:core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:uiv2/src/components/dock/player_bar_mini.dart';
import 'package:uiv2/src/design/theme.dart';
import 'package:uiv2/src/providers/providers.dart';

class _FakePlayer implements Player {
  @override
  Stream<PlayerState> get stateStream => const Stream.empty();
  @override
  Stream<int> get positionStream => const Stream.empty();
  @override
  Stream<int> get durationStream => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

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

List<Override> _overrides(InMemoryDatabaseProvider db, {Song? song}) => [
      appDatabaseProvider.overrideWithValue(db),
      playerProvider.overrideWithValue(_FakePlayer()),
      audioCacheProvider.overrideWithValue(_FakeCache()),
      sourceManagerProvider.overrideWithValue(SourceManager()),
      currentSongProvider.overrideWithValue(song),
    ];

Widget _host(Widget child, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: UiV2DesignTheme.dark(),
        home: Scaffold(
          body: Center(
            // 260 宽：占位「未在播放」放得下，长标题仍超宽。
            child: SizedBox(width: 260, child: child),
          ),
        ),
      ),
    );

void main() {
  testWidgets('短文本：完整显示、不滚动、不渐隐', (tester) async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    await tester.pumpWidget(_host(
      const UiV2MiniPlayerBar(wide: false, tablet: false),
      _overrides(db),
    ));
    await tester.pump();
    // 无曲目 → 占位「未在播放」，放得下，不应出现滚动渐隐层。
    expect(find.text('未在播放'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(UiV2MiniPlayerBar),
        matching: find.byType(ShaderMask),
      ),
      findsNothing,
    );
  });

  testWidgets('超宽文本：出现渐隐且滚动位移随时间变化', (tester) async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    const longTitle = 'Never Going Back Again (Live Remastered Deluxe Edition)';
    const song = Song(
      id: '1',
      sourceId: 'demo',
      title: longTitle,
      artist: 'Fleetwood Mac',
    );
    await tester.pumpWidget(_host(
      const UiV2MiniPlayerBar(wide: false, tablet: false),
      _overrides(db, song: song),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final full = 'Fleetwood Mac - $longTitle';
    // 超宽时应有渐隐。
    expect(
      find.descendant(
        of: find.byType(UiV2MiniPlayerBar),
        matching: find.byType(ShaderMask),
      ),
      findsWidgets,
    );

    double dxNow() {
      final t = tester.widget<Transform>(
        find
            .ancestor(of: find.text(full).first, matching: find.byType(Transform))
            .first,
      );
      return t.transform.getTranslation().x;
    }

    final dx1 = dxNow();
    await tester.pump(const Duration(seconds: 2));
    final dx2 = dxNow();
    // 滚动应让 X 位移减小（向左移动），且不是静止。
    expect(dx2, lessThan(dx1));
  });
}
