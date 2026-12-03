/// resonance 音乐播放器 — 壳工程默认入口（uiv2：「回响 Resonance」界面）
///
/// 职责：
/// 1. 初始化 SQLite 数据库（SqfliteDatabaseProvider）
/// 2. 创建 PlayerImpl 播放器
/// 3. 从 assets/rules/ 加载规则源
/// 4. 注册本地源 + 规则源到 SourceManager
/// 5. 通过 ProviderScope.overrides 注入服务到 UI 层（uiv2 状态层）
///
/// UI 使用 packages/uiv2（v2 界面）；packages/ui（v1）已废弃，壳工程不再引入。
///
/// 壳工程不写业务逻辑，只做组装。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:flan_flutter/flan_flutter.dart';
import 'package:logging/logging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:core/core.dart';
import 'package:just_audio/just_audio.dart' hide PlayerState, Player;
import 'package:crawler/crawler.dart';
import 'package:db/db.dart';
import 'package:player/player.dart';

import 'package:uiv2/uiv2.dart';
import 'config/agent_debug_config.dart';
import 'permissions/notification_permission.dart';
import 'car_lyrics/car_lyrics_service.dart';
import 'file_pickers_impl.dart';
import 'sync/shell_sync_service.dart';
import 'sync/sync_auto_runner.dart';
import 'sync/wifi_gate.dart';
import 'config/release_check_extensions.dart';
import 'subscription_auto_runner.dart';
import 'subscription_library.dart';
import 'ua_overrides.dart';

late DatabaseProvider gDatabaseProvider;
late SourceManager gSourceManager;
late RecentPlaysService gRecentPlaysService;
late Player gPlayer;
late DownloadManagerImpl gDownloadManager;

/// 文件交互（导入导出 / 系统「用回响打开」）
late ShellFilePickers gFilePickers;

/// 云同步服务（uiv2 的 SyncService 实现）
late ShellSyncService gSyncService;

/// 自动同步运行器（防抖/启动/定时/Wi-Fi）
late SyncAutoRunner gSyncRunner;

/// 车载蓝牙状态服务（Android/iOS；桌面为 null）
CarLyricsService? gCarLyricsService;

/// 车载歌词控制器（移动端；桌面为 null）
CarLyricsController? gCarLyricsController;

/// 车载歌词配置缓存（settings 变化时刷新）
final ValueNotifier<CarLyricsConfig> gCarLyricsConfig =
    ValueNotifier<CarLyricsConfig>(const CarLyricsConfig());

/// 蓝牙/车机状态缓存
final ValueNotifier<CarLyricsDeviceState> gCarLyricsState =
    ValueNotifier<CarLyricsDeviceState>(const CarLyricsDeviceState());

/// 系统媒体服务 handler（仅 Android/iOS 有；桌面端为 null）
///
/// 它只是「观察 Player + 转发系统命令」的侧车，播放器仍是 gPlayer（PlayerImpl），
/// 因此桌面端不初始化时行为与之前完全一致。
ResonanceAudioHandler? gAudioHandler;

/// Windows 旧版本的应用支持目录名（ProductName 为「回响」时的路径）。
const String kLegacyWindowsProductDir = '回响';

/// 把旧的中文 ProductName 目录一次性复制到新的 ASCII 目录。
///
/// path_provider 的 Windows 应用支持目录是 `%APPDATA%\CompanyName\ProductName`。
/// 旧 ProductName 是「回响」，导致播放缓存路径含中文，just_audio_windows 无法加载。
/// 改成 ASCII 后目录会变，首次启动必须把旧目录内容搬过去，避免用户缓存/设置“消失”。
/// 只复制不删除旧目录；完成后写迁移标记，后续启动不再重复。
Future<void> _migrateLegacyWindowsSupportDir() async {
  if (!Platform.isWindows) return;
  try {
    final current = await getApplicationSupportDirectory();
    final marker = File(p.join(current.path, '.legacy_support_migrated'));
    if (await marker.exists()) return;

    final legacy = Directory(p.join(current.parent.path, kLegacyWindowsProductDir));
    if (await legacy.exists()) {
      await for (final entity in legacy.list(recursive: true)) {
        if (entity is! File) continue;
        final relative = p.relative(entity.path, from: legacy.path);
        final target = File(p.join(current.path, relative));
        await target.parent.create(recursive: true);
        if (!await target.exists()) await entity.copy(target.path);
      }
    }
    await marker.writeAsString('migrated from $kLegacyWindowsProductDir', flush: true);
  } catch (e) {
    debugPrint('迁移旧应用支持目录失败（不阻塞启动）: $e');
  }
}

/// 发版前集成检查用：暂存最近一次人机验证挑战（key 与曲目 id）
String? debugCaptchaKey;
String? debugCaptchaId;

/// 播放缓存（离线可用）：与「已下载」分开存放，不写 localPath
late AudioCacheImpl gAudioCache;

final Map<String, StreamSubscription<double>> _adoptSubs = {};

/// 等 LockCachingAudioSource 下载完成（文件出现/progress=1）后登记入缓存索引；
/// 若播放缓存开关已关闭，则删除文件不登记。
void _watchAdopt(String key, String path, LockCachingAudioSource source) {
  _adoptSubs.remove(key)?.cancel();
  late StreamSubscription<double> sub;
  sub = source.downloadProgressStream.listen((p) async {
    final exists = File(path).existsSync();
    if (p < 1.0 && !exists) return;
    await sub.cancel();
    _adoptSubs.remove(key);
    final raw = await gDatabaseProvider.settingsDao.get('audio_cache_play');
    if (raw == '0') {
      for (final f in [File(path), File('$path.mime'), File('$path.part')]) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      return;
    }
    await gAudioCache.adoptExistingFile(key);
  }, onError: (Object _) {});
  _adoptSubs[key] = sub;
}

Future<void> main() async {
  // 调试层：debug 用 FlanBinding（agent 驱动：元素枚举/手势/截图/日志/热重载/圈选回传），
  // release 保持默认 binding。必须是 kDebugMode 这种**编译期常量分支**，
  // 否则 kReleaseMode 下不会被树摇剔除（skill 4.4）。
  if (kDebugMode) {
    FlanBinding.ensureInitialized(agentDebugConfiguration());
    // Flan 的日志采集只监听 package:logging 的 root logger（skill 第 6 章）
    Logger.root.level = Level.ALL;
    _agentLogger = Logger('resonance');
  } else {
    WidgetsFlutterBinding.ensureInitialized();
  }

  // 先把旧「回响」支持目录迁到 ASCII 的 ProductName 目录，再初始化缓存。
  await _migrateLegacyWindowsSupportDir();

  // 网络图片缓存策略（磁盘缓存；集中配置，不在调用点硬编码天数）
  configureUiV2ImageCache();

  // 全局替换 dart:io 默认 User-Agent 为浏览器 UA
  // （网易等 CDN 对 Dart UA 做访问控制返回 403，见 ua_overrides_io.dart）
  applyBrowserUserAgent();

  // 1. 初始化 SQLite 数据库
  gDatabaseProvider = SqfliteDatabaseProvider();
  await gDatabaseProvider.initialize();

  // 源执行日志同时打印到控制台（便于排查插件失败）
  // print 直接输出：普通日志自带换行符时为多行（如 error 栈），保持可读；
  // 用 print 而非 debugPrint 避免 debugWordWrap 逐词断行。
  SourceLogBus.consolePrinter = (line) {
    print(line);
    // 单点桥接：这是项目日志唯一的扇出点，Flan 的 get_logs 从这里读
    if (kDebugMode) _bridgeLogToAgent(line);
  };

  // 2. 创建播放器、最近播放服务和下载管理器
  // 播放器自己也会补地址：队列曲目来自快照时没有 playUrl，
  // 上一首/下一首只能靠这个 resolver 现取
  gPlayer = PlayerImpl(
    // 播放器解析播放地址，统一走 UI 层解析器：已下载 → 播放缓存（离线）→ 源。
    // 前两者完全不请求源，所以"下一首/上一首/跳转"在断网或源失效时也能播；
    // 回源那一趟顺带把元数据登记落库（详情不会重复请求）。
    urlResolver: (song) async {
      final container = gContainer;
      if (container == null) return '';
      final res = await container.read(playSourceResolverProvider)(song);
      // 源站要求人机验证时这里没有地址：验证由 UI 层的验证面板接管
      // （这一路拿不到验证码；空地址会被播放器安全跳过，不会崩）
      return res.url;
    },
    // 「甲」：用 just_audio 的 LockCachingAudioSource 边播边落盘（1 倍流量），
    // 完成后 adopt 进 AudioCache 索引；未命中缓存/已下载/开关关闭都退回 v1。
    audioSourceBuilder: (url, {Song? song}) {
      final remote = url.scheme == 'http' || url.scheme == 'https';
      if (song == null || !remote) return AudioSource.uri(url);
      final target = gAudioCache.targetPathFor(song.globalKey);
      if (target == null) return AudioSource.uri(url);
      final source = LockCachingAudioSource(
        url,
        headers: gSourceManager.playHeadersFor(song.sourceId),
        cacheFile: File(target),
      );
      _watchAdopt(song.globalKey, target, source);
      return source;
    },
  );
  // 2.1 移动端：把播放器接到系统媒体服务（通知栏/锁屏/耳机键/后台保活）。
  //     audio_service 没有 Windows/Linux 实现，桌面端跳过，行为不变。
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    try {
      gAudioHandler = await AudioBackground.init(gPlayer);
      SourceLogBus.instance.emit(
          'player', SourceLogLevel.info, '媒体服务', '系统媒体会话已就绪');
    } catch (e, st) {
      // 初始化失败不能拖垮播放：如实记录，前台播放继续可用（后台能力降级）
      SourceLogBus.instance.emit('player', SourceLogLevel.error, '媒体服务',
          '音频后台服务初始化失败（前台播放不受影响）: $e\n$st');
    }
  }

  // 2.2 车载歌词：状态服务 + 歌词行控制器（仅移动端；桌面无蓝牙车载场景）
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS) && gAudioHandler != null) {
    final service = ShellCarLyricsService();
    gCarLyricsService = service;
    gCarLyricsConfig.value = await _loadCarLyricsConfig();
    gCarLyricsState.value = await service.current();
    gCarLyricsController = CarLyricsController(
      positionStream:
          gPlayer.positionStream.map((ms) => Duration(milliseconds: ms)),
      songStream: gPlayer is CurrentSongSource
          ? (gPlayer as CurrentSongSource).currentSongStream
          : const Stream<Song?>.empty(),
      playingStream:
          gPlayer.stateStream.map((s) => s == PlayerState.playing),
      lyricsOf: (key) {
        final i = key.indexOf(':');
        if (i <= 0 || i >= key.length - 1) return Future<Lyrics?>.value(null);
        return gSourceManager.getLyrics(
            key.substring(0, i), key.substring(i + 1));
      },
      onMetadata: (m) =>
          gAudioHandler?.setMetadataOverride(title: m?.title, artist: m?.artist),
      config: () => gCarLyricsConfig.value,
      bluetoothConnected: () => gCarLyricsState.value.bluetoothConnected,
      carDetected: () => gCarLyricsState.value.carDetected,
    );
    service.stream.listen((s) {
      gCarLyricsState.value = s;
      gCarLyricsController?.refresh();
    });
    if (gDatabaseProvider is DbChangeSource) {
      (gDatabaseProvider as DbChangeSource).changes.listen((change) async {
        if (change.entity != DbEntity.settings) return;
        final cfg = await _loadCarLyricsConfig();
        if (cfg != gCarLyricsConfig.value) {
          gCarLyricsConfig.value = cfg;
          gCarLyricsController?.refresh();
        }
        if (cfg.scope != CarLyricsScope.off) {
          unawaited(service.ensurePermission());
        }
      });
    }
    if (gCarLyricsConfig.value.scope != CarLyricsScope.off) {
      unawaited(service.ensurePermission());
    }
  }

  gRecentPlaysService =
      RecentPlaysService(gDatabaseProvider.recentPlaysDao);
  gAudioCache = AudioCacheImpl();
  await gAudioCache.init();
  gDownloadManager = DownloadManagerImpl(
    songDao: gDatabaseProvider.songDao,
    downloadTaskDao: gDatabaseProvider.downloadTaskDao,
    audioCache: gAudioCache,
    settingsDao: gDatabaseProvider.settingsDao,
  );
  await gDownloadManager.init();

  // 3. 创建 SourceManager 并注册源
  gSourceManager = SourceManager();
  gSourceManager.registerSource(LocalScanSource(gDatabaseProvider.songDao,
      gDatabaseProvider.settingsDao, const AudiotagsMetadataReader()));
  gSourceManager.registerSource(
      LocalCustomSource(gDatabaseProvider.songDao));
  gSourceManager.registerSource(
      FavoriteSource(gDatabaseProvider.favoritesDao, gSourceManager));
  // 演示曲库：仅 Debug 从 demo_source 的 HTTP 服务加载普通规则源。
  // Release 不请求、不注册；演示数据/封面/音频也都不在 Flutter assets 中。
  Catalog? demoCatalog;
  if (kDebugMode) {
    demoCatalog = await _loadDemoCatalogSource();
  }

  // 4. 从 assets/rules/ 加载规则源
  await _loadRuleSources();

  // 4.1 从 assets/plugins/ 加载随包插件（历史上 v1 遗漏了这一步）
  await _loadBundledPlugins();

  // 4.2 初始化所有源：LocalScanSource 必须 init 才会把已扫描的曲目读进内存缓存，
  // 否则它的 search() 恒返回空（v1 的 main.dart 一直缺这一步）。
  await gSourceManager.initAll();

  // 4.3 订阅库：订阅页的宿主实现（远程规则 JSON → 音乐源）
  final subscriptions = SubscriptionLibrary(
    settingsDao: gDatabaseProvider.settingsDao,
    sourceManager: gSourceManager,
  );
  await subscriptions.load();
  gSubscriptions = subscriptions;

  // 4.3.1 远程源执行超时：从 settings 读入 core 的全局运行时配置
  final timeoutRaw = await gDatabaseProvider.settingsDao
      .get(SubscriptionSettingsKeys.sourceTimeoutSeconds);
  SourceRuntimeConfig.setRemoteTimeout(
    Duration(
      seconds: int.tryParse(timeoutRaw ?? '') ??
          SubscriptionSettingsKeys.defaultTimeoutSeconds,
    ),
  );

  // 4.4 文件交互：选择/保存文件，以及 Android「用回响打开 .json」的事件源
  gFilePickers = ShellFilePickers();
  gFilePickers.start();

  // 4.5 云同步：把引擎接到 uiv2 契约（凭据在系统安全存储）
  gSyncService = ShellSyncService(
    db: gDatabaseProvider,
    settings: gDatabaseProvider.settingsDao,
  );
  gSyncRunner = SyncAutoRunner(host: gSyncService, isOnWifi: isOnWifi);
  // 同步把 settings 拉回来后：刷新超时配置 + 热重载订阅（不重启）
  gSyncService.onApplied = _reloadRuntimeSettings;
  unawaited(gSyncRunner.start());

  // 4.6 订阅自动检查：只发现更新，从不自动应用
  gSubscriptionRunner = SubscriptionAutoRunner(
    settings: gDatabaseProvider.settingsDao,
    check: () async {
      final subs = gSubscriptions;
      if (subs != null) await subs.checkAll();
    },
  );
  unawaited(gSubscriptionRunner!.start());
  WidgetsBinding.instance.addObserver(
    _AppLifecycleObserver(
      sync: gSyncRunner,
      subscriptions: gSubscriptionRunner!,
    ),
  );

  // 5. 启动应用：手动建 ProviderContainer，便于 driver 钩子直接操作状态
  gContainer = ProviderContainer(overrides: [
    appDatabaseProvider.overrideWith((ref) => gDatabaseProvider),
    sourceManagerProvider.overrideWith((ref) => gSourceManager),
    catalogProvider.overrideWith((ref) => demoCatalog ?? Catalog.empty()),
    recentPlaysServiceProvider.overrideWith((ref) => gRecentPlaysService),
    playerProvider.overrideWith((ref) => gPlayer),
    downloadManagerProvider.overrideWith((ref) => gDownloadManager),
    audioCacheProvider.overrideWith((ref) => gAudioCache),
    filePickersProvider.overrideWith((ref) => gFilePickers),
    subscriptionHostProvider.overrideWith((ref) => gSubscriptions!.host),
    syncServiceProvider.overrideWith((ref) => gSyncService),
  ]);

  // 播放缓存：建立索引并把变更流接到版本号上（UI 的「离线可播」标记据此刷新）
  gContainer!.read(audioCacheBindingProvider);

  // 发版前集成检查的 debug-only 扩展（release 不含）
  if (kDebugMode) {
    registerReleaseCheckExtensions(runCommand: _driverCommand);
  }

  runApp(UncontrolledProviderScope(
    container: gContainer!,
    child: const ResonanceApp(),
  ));

  // 后台播放需要通知权限（Android 13+）：启动后申请一次
  if (!kIsWeb && Platform.isAndroid) {
    unawaited(ensureNotificationPermission());
  }
}

/// agent 日志桥：把项目日志转发给 Flan 采集（仅 debug 赋值）
Logger? _agentLogger;

/// 把一行项目日志转发到 package:logging，并按级别映射
///
/// 项目日志格式：[时间] [源id] LEVEL [动作] 详情
void _bridgeLogToAgent(String line) {
  final logger = _agentLogger;
  if (logger == null) return;
  // 项目日志行形如：[12:00:00] [源id] WARN [动作] 详情
  // 不用正则：这里只做级别归类，contains 足够且不会被转义坑到。
  final upper = line.toUpperCase();
  final Level level;
  if (upper.contains(' SEVERE ') || upper.contains(' ERROR ')) {
    level = Level.SEVERE;
  } else if (upper.contains(' WARNING ') || upper.contains(' WARN ')) {
    level = Level.WARNING;
  } else if (upper.contains(' FINE ') || upper.contains(' DEBUG ')) {
    level = Level.FINE;
  } else {
    level = Level.INFO;
  }
  logger.log(level, line);
}

/// 全局 ProviderContainer（driver 钩子与调试用；生产同进程也会建，但无外部入口）
ProviderContainer? gContainer;

/// 订阅库（订阅页宿主；启动时装配，driver/调试可读）
SubscriptionLibrary? gSubscriptions;

/// 订阅自动检查运行器（前台定时；只检查不应用）
SubscriptionAutoRunner? gSubscriptionRunner;

/// Flutter Driver 命令处理器 —— 只服务于 UI 自动化（截图 / 巡检）。
///
/// 支持的命令（[cmd] 为命令名，[p] 为参数表）：
///   * `navigate`：p['route'] 路由名、p['param'] 参数 → 切页面
///   * `back`：返回上一页
///   * `theme`：p['mode'] = dark/light/system
///   * `nowPlaying`：p['open'] = 1/0 展开或收起沉浸播放页
///   * `lyrics`：p['open'] = 1/0 切歌词视图
///   * `currentSong`：p['id'] 曲目 id（演示曲库 id 或全局键），并设置时长/进度；
///     只用于让播放页/歌词有内容可截，不写入最近播放
///   * `position`：p['ratio'] 进度比例（0~1）
///
/// 返回 null 表示命令已处理（Flutter Driver 约定）。
Future<String?> _driverCommand(String cmd, Map<String, String> p) async {
  final container = gContainer;
  if (container == null) return 'container not ready';
  switch (cmd) {
    case 'navigate':
      container
          .read(navProvider.notifier)
          .go(p['route'] ?? 'home', p['param'] ?? '');
    case 'back':
      container.read(navProvider.notifier).back();
    case 'dismiss':
      // 关掉所有模态浮层（recover 用：上一条用例留下的 sheet 会挡住后续点按与元素枚举）
      uiV2DismissOverlays();
    case 'theme':
      final mode = p['mode'] ?? 'dark';
      await container.read(themeModeProvider.notifier).setMode(switch (mode) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      });
    case 'nowPlaying':
      final open = p['open'] != '0';
      if (open) {
        container.read(nowPlayingProvider.notifier).open();
      } else {
        container.read(nowPlayingProvider.notifier).close();
      }
    case 'lyrics':
      // LyricsOpenNotifier 只有 toggle：先读当前值，与目标不一致才切
      final wantLyrics = p['open'] != '0';
      if (container.read(lyricsOpenProvider) != wantLyrics) {
        await container.read(lyricsOpenProvider.notifier).toggle();
      }
    case 'currentSong':
      final id = p['id'] ?? '';
      if (id.isEmpty) return 'missing id';
      final song = container.read(songResolverProvider)(id);
      if (song == null) return 'song not found: $id';
      container.read(currentTrackIdProvider.notifier).set(song.globalKey);
      final seconds = song.duration ?? 210;
      container
          .read(durationProvider.notifier)
          .set(Duration(seconds: seconds));
      container
          .read(positionProvider.notifier)
          .set(Duration(seconds: (seconds * 0.35).round()));
    case 'position':
      final ratio = double.tryParse(p['ratio'] ?? '') ?? 0.35;
      final total = container.read(durationProvider);
      container
          .read(positionProvider.notifier)
          .set(total * ratio.clamp(0.0, 1.0));
    case 'search':
      // 发版前集成检查用：直接触发一次聚合搜索（与 UI 输入走同一条 notifier 路径）
      //
      // wait=0 表示不等待搜索结束 —— 逐源渐进是时序行为，命令若 await 就会在
      // 采样前把整个过程跑完（实测 4 个源 250ms 内就出全了，根本看不到 loading）。
      final searchFut = container
          .read(searchProvider.notifier)
          .search(p['keyword'] ?? '', recordHistory: false);
      if (p['wait'] != '0') await searchFut;
    case 'songinfo':
      // 发版前集成检查用：把"界面认为的当前曲目"与"播放器真正在播的曲目"对照打出来
      final cur = container.read(currentSongProvider);
      final player = container.read(playerProvider);
      Song? audible;
      if (player is AudibleSongSource) {
        audible = (player as AudibleSongSource).audibleSong;
      }
      print('SONGINFO cur=${cur?.globalKey} title="${cur?.title}" artist="${cur?.artist}" '
          'playUrl="${cur?.playUrl}" dur=${cur?.duration} local="${cur?.localPath}"');
      print('SONGINFO audible=${audible?.globalKey} title="${audible?.title}" '
          'index=${player.currentIndex} queueLen=${player.queue.length}');
      return 'ok';
    case 'captchaui':
      // 发版前集成检查用：用真实验证图把"验证面板"走起来
      // （不依赖源站此刻是否要验证；提交后仍会真的按规则回传验证码）
      final fid = p['id'] ?? '61636';
      final imgFile = File('G:/works/shelli/fm/.dsh/tmp/captcha.bin');
      if (!await imgFile.exists()) return 'missing .dsh/tmp/captcha.bin';
      final b64 = base64Encode(await imgFile.readAsBytes());
      const demoSong =
          Song(id: '61636', sourceId: 'gequbao', title: '默', artist: '那英');
      container.read(pendingCaptchaProvider.notifier).set(PendingCaptcha(
            demoSong,
            PlaybackChallenge(
              image: 'data:image/jpeg;base64,' + b64,
              key: 'debug-key',
              codeField: 'captchaCode',
              keyField: 'key',
              message: '真机演练：请输入图中验证码',
            ),
          ));
      print('CAPTCHAUI 已挂起验证面板 id=' + fid + ' 图字节=' + b64.length.toString());
      return 'ok';
    case 'captchaimg':
      // 发版前集成检查用：取验证图并写成 PNG，供人工看图输入验证码
      final cid = p['id'] ?? '';
      if (cid.isEmpty) return 'missing id';
      final info = await gSourceManager.getPlayable('gequbao', cid);
      if (!info.needsChallenge) {
        print('CAPTCHA 无需验证 url=' + info.url);
        return 'ok';
      }
      debugCaptchaKey = info.challenge!.key;
      debugCaptchaId = cid;
      print('CAPTCHA key=' +
          info.challenge!.key +
          ' msg=' +
          info.challenge!.message +
          ' imgLen=' +
          info.challenge!.image.length.toString());
      final raw = info.challenge!.image;
      final b64 = raw.contains(',') ? raw.split(',').last : raw;
      final out = File('G:/works/shelli/fm/.dsh/tmp/captcha.png');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(base64Decode(b64));
      print('CAPTCHA 验证图已写入 ' + out.path);
      return 'ok';
    case 'captchaplay':
      // 发版前集成检查用：带验证码重试换取播放地址，并真的提交播放
      final code = p['code'] ?? '';
      final cid2 = debugCaptchaId;
      if (code.isEmpty || cid2 == null) return 'missing code（先 captchaimg）';
      final info2 = await gSourceManager.getPlayable('gequbao', cid2,
          captchaCode: code, captchaKey: debugCaptchaKey);
      print('CAPTCHA 重试 needsChallenge=' +
          info2.needsChallenge.toString() +
          ' url=' +
          info2.url);
      if (info2.url.isNotEmpty) {
        final meta = info2.meta ??
            Song(id: cid2, sourceId: 'gequbao', title: '', artist: '');
        await container
            .read(playerProvider)
            .play(meta.copyWith(playUrl: info2.url));
        print('CAPTCHA 已提交播放');
      }
      return 'ok';
    case 'captchainfo':
      // 发版前集成检查用：验证一次之后，其它受控曲目是否免验证
      final sid = p['id'] ?? '';
      if (sid.isEmpty) return 'missing id';
      final info3 = await gSourceManager.getPlayable('gequbao', sid);
      print('CAPTCHA 查询 id=' +
          sid +
          ' needsChallenge=' +
          info3.needsChallenge.toString() +
          ' url=' +
          info3.url);
      return 'ok';
    case 'dbsong':
      // 发版前集成检查用：按 id + source 查库里的曲目行（诊断"库里到底是什么"）
      final did = p['id'] ?? '';
      final dsrc = p['source'] ?? '';
      if (did.isEmpty || dsrc.isEmpty) return 'missing id/source';
      final drow =
          await container.read(songDaoProvider).getSong(did, dsrc);
      print('DBSONG key=$dsrc:$did title="${drow?.title}" artist="${drow?.artist}" '
          'album="${drow?.album}" cover="${drow?.coverUrl}" dur=${drow?.duration} '
          'lyricLen=${(drow?.lyric ?? '').length} local="${drow?.localPath}"');
      return 'ok';
    case 'sourceEnabled':
      // 发版前集成检查用：停用/启用某个源（模拟"源失效"），状态会持久化
      final sid = p['id'] ?? '';
      if (sid.isEmpty) return 'missing id';
      // 收敛后唯一入口是 SourceEnabledActions（改 manager + 落库 + 通知 UI）
      await container
          .read(sourceEnabledActionsProvider)
          .set(sid, p['on'] == '1');
      return 'source $sid enabled=${p['on'] == '1'}';
    case 'dbinfo':
      // 发版前集成检查用：把"当前曲目在 UI 侧的快照"与"DB 里存的行"并排回读，
      // 用于判断"显示不到封面"到底是源没给、还是缓存没写、还是展示层没读。
      final cur = container.read(currentSongProvider);
      if (cur == null) return jsonEncode({'error': 'no current song'});
      final row = await gDatabaseProvider.songDao.getSong(cur.id, cur.sourceId);
      // 同时打进 App 日志，便于驱动跑完后直接取证
      print('DBINFO ' +
          jsonEncode({
            'key': cur.globalKey,
            'snapCover': cur.coverUrl,
            'snapDur': cur.duration,
            'dbCover': row?.coverUrl,
            'dbDur': row?.duration,
            'dbLocal': row?.localPath,
          }));
      return jsonEncode({
        'key': cur.globalKey,
        'snapshot': {
          'title': cur.title,
          'cover': cur.coverUrl,
          'duration': cur.duration,
        },
        'db': row == null
            ? null
            : {
                'title': row.title,
                'cover': row.coverUrl,
                'duration': row.duration,
                'localPath': row.localPath,
                'lyricLen': (row.lyric ?? '').length,
              },
      });
    case 'playplaylist': {
      // 发版前集成检查用：把某个歌单当作队列播起来（走 UI 同一条 playInQueue 路径）
      final pls = await container.read(playlistsProvider.future);
      if (pls.isEmpty) return 'no playlist';
      final wanted = p['id'];
      Playlist pl = pls.first;
      if (wanted != null && wanted.isNotEmpty) {
        for (final e in pls) {
          if (e.id == wanted || e.name == wanted) {
            pl = e;
            break;
          }
        }
      }
      final songs = await container.read(playlistSongsProvider(pl.id).future);
      if (songs.isEmpty) return 'empty playlist ' + pl.name;
      final start = int.tryParse(p['index'] ?? '') ?? 0;
      final started = await container
          .read(playbackControllerProvider)
          .playInQueue(
            PlayQueue(
              kind: PlayQueueKind.playlist,
              id: pl.id,
              title: pl.name,
              songs: songs,
            ),
            startIndex: start,
          );
      print('PLAYPLAYLIST id=' + pl.id + ' name=' + pl.name +
          ' songs=' + songs.length.toString() + ' started=' + started.toString());
      return started ? 'ok' : 'not started';
    }
    case 'playrecent': {
      // 发版前集成检查用：切到"最近播放"队列（用于验证"切队列时先把旧队列进度存下来"）
      final songs = container.read(recentSongsProvider);
      if (songs.isEmpty) return 'recent empty';
      final started = await container.read(playbackControllerProvider).playInQueue(
            PlayQueue(
              kind: PlayQueueKind.recent,
              title: '最近播放',
              songs: songs,
            ),
          );
      print('PLAYRECENT songs=' + songs.length.toString() +
          ' started=' + started.toString());
      return started ? 'ok' : 'not started';
    }
    case 'restorenow':
      // 发版前集成检查用：手动重跑一次"启动恢复"（invalidte 会让它对同一 Ref 重跑，
      // 这样不用重启 App 也能看到它每一步走到哪、失败在哪）
      container.invalidate(startupResumeProvider);
      await container.read(startupResumeProvider.future);
      print('RESTORENOW done');
      return 'ok';
    case 'resumeplaylist': {
      // 发版前集成检查用：走"歌单卡片的播放键"同一条路径（TrackActions.resume → resumeInQueue）
      final pls = await container.read(playlistsProvider.future);
      if (pls.isEmpty) return 'no playlist';
      final wanted = p['id'];
      Playlist pl = pls.first;
      if (wanted != null && wanted.isNotEmpty) {
        for (final e in pls) {
          if (e.id == wanted || e.name == wanted) {
            pl = e;
            break;
          }
        }
      }
      final songs = await container.read(playlistSongsProvider(pl.id).future);
      if (songs.isEmpty) return 'empty playlist ' + pl.name;
      final saved = await container
          .read(playbackControllerProvider)
          .savedProgress(PlayQueue(
            kind: PlayQueueKind.playlist,
            id: pl.id,
            title: pl.name,
            songs: songs,
          ));
      final started = await container
          .read(playbackControllerProvider)
          .resumeInQueue(PlayQueue(
            kind: PlayQueueKind.playlist,
            id: pl.id,
            title: pl.name,
            songs: songs,
          ));
      print('RESUMEPLAYLIST name=' + pl.name +
          ' savedSong=' + (saved?.songKey ?? 'none') +
          ' savedMs=' + (saved?.positionMs ?? 0).toString() +
          ' started=' + started.toString());
      return started ? 'ok' : 'not started';
    }
    case 'npopen':
      // 发版前集成检查用：打开沉浸播放页（不依赖点击播放条上的展开键）
      container.read(nowPlayingProvider.notifier).open();
      print('NPOPEN opened=' + container.read(nowPlayingProvider).toString());
      return 'ok';
    case 'npclose':
      container.read(nowPlayingProvider.notifier).close();
      return 'ok';
    case 'recentrows': {
      // 发版前集成检查用：最近播放前几条的"行内 key / 是否缓存 / localPath"对照
      final cache = container.read(audioCacheProvider);
      final songs = container.read(recentSongsProvider);
      for (var i = 0; i < songs.length && i < 6; i++) {
        final s = songs[i];
        print('RECENTROW ' + i.toString() +
            ' key=' + s.globalKey +
            ' id=' + s.id +
            ' sourceId=' + s.sourceId +
            ' cached=' + cache.isCached(s.globalKey).toString() +
            ' localPath=' + (s.localPath ?? 'null') +
            ' title=' + s.title);
      }
      return 'ok';
    }
    case 'cachecheck': {
      // 发版前集成检查用：核对"界面说没缓存"到底是索引没建好，还是文件不在
      final cache = container.read(audioCacheProvider);
      final keys = cache.cachedKeys.toList()..sort();
      final key = p['key'] ?? '6uq:eWZ2a2V2a2tq';
      print('CACHECHECK key=' + key +
          ' isCached=' + cache.isCached(key).toString() +
          ' total=' + keys.length.toString() +
          ' localUrl=' + (cache.localUrlFor(key) ?? 'null'));
      print('CACHECHECK keys=' + keys.join(','));
      return cache.isCached(key) ? 'cached' : 'missing';
    }
    case 'progress': {
      // 发版前集成检查用：把 play_progress 表与当前队列/进度并排回读，
      // 判断"能不能从上次继续"到底是没写、没读到、还是没恢复。
      final rows = await gDatabaseProvider.playProgressDao.getAll();
      final queue = container.read(queueProvider);
      final pos = container.read(positionProvider).inMilliseconds;
      final playing = container.read(isPlayingProvider);
      final cur = container.read(currentTrackIdProvider);
      print('PROGRESS ' +
          jsonEncode({
            'rows': [
              for (final r in rows)
                {
                  'identity': r.identity,
                  'songKey': r.songKey,
                  'posMs': r.positionMs,
                  'updatedAt': r.updatedAt,
                },
            ],
            'queueKind': queue.kind.name,
            'queueTitle': queue.title,
            'queueLen': queue.length,
            'current': cur,
            'posMs': pos,
            'playing': playing,
          }));
      return jsonEncode({'rows': rows.length, 'queue': queue.title, 'posMs': pos});
    }
    case 'setmode':
      // 发版前集成检查用：直接设播放模式（list/single/shuffle/sequential）
      await container.read(playModeProvider.notifier).set(switch (p['mode']) {
        'single' => PlayMode.singleLoop,
        'shuffle' => PlayMode.shuffle,
        'sequential' => PlayMode.sequential,
        _ => PlayMode.listLoop,
      });
      print('CMDSETMODE mode=' + container.read(playModeProvider).name);
    case 'seekend':
      // 发版前集成检查用：跳到结尾前 [p.leadMs]（默认 2000）毫秒，
      // 让「播完自动切下一首」能在几秒内被观察到，而不是真等一首歌。
      final player = container.read(playerProvider);
      final dur = player.currentDuration;
      if (dur <= 0) return 'no-duration';
      final lead = int.tryParse(p['leadMs'] ?? '2000') ?? 2000;
      final target = dur - lead;
      await player.seek(Duration(milliseconds: target < 0 ? 0 : target));
      print('CMDSEEKEND target=' + target.toString() + ' dur=' + dur.toString());
    case 'searchstate':
      // 发版前集成检查用：把逐源加载状态打进日志 —— 「逐源渐进」是时序行为，
      // 截图看不清，用这个命令在几个时刻取样才能断言。
      final st = container.read(searchProvider);
      print('CMDSEARCH kw=' +
          st.keyword +
          ' loading=' +
          st.loading.toString() +
          ' pools=[' +
          st.pools
              .map((p) =>
                  p.name + ':' + (p.loading ? 'loading' : p.songs.length.toString()))
              .join(', ') +
          ']');
    case 'playnow':
      // 发版前集成检查用：把当前在播曲目/模式/进度打进日志，
      // 便于断言「播完是否自动换歌」（停在同一首 = 单曲循环）
      print('CMDNOW song=' +
          '${container.read(currentTrackIdProvider)}' +
          ' mode=' +
          container.read(playModeProvider).name +
          ' pos=' +
          container.read(positionProvider).inMilliseconds.toString() +
          ' dur=' +
          container.read(durationProvider).inMilliseconds.toString() +
          ' shuffle=' +
          container.read(shuffleProvider).toString() +
          ' queue=' +
          container.read(queueProvider).length.toString());
    case 'state':
      // 发版前集成检查用：把当前导航/曲目/主题等状态回读给驱动，
      // 让"点了之后到底变没变"可以被断言，而不是只看截图猜。
      // 由 kDebugMode 分支注册（见 registerReleaseCheckExtensions 调用处），与 dart-define 无关。
      final nav = container.read(navProvider);
      return jsonEncode({
        'route': nav.current.name,
        'param': nav.current.param,
        'song': '${container.read(currentTrackIdProvider)}',
        'theme': container.read(themeModeProvider).name,
        'posMs': container.read(positionProvider).inMilliseconds,
        'durMs': container.read(durationProvider).inMilliseconds,
        'lyrics': container.read(lyricsOpenProvider),
        'queue': container.read(queueProvider).length,
        'playMode': container.read(playModeProvider).name,
        'shuffle': container.read(shuffleProvider),
        'volume': '${container.read(volumeProvider)}',
        'liked': container.read(favoriteCountProvider),
      });
    default:
      return 'unknown command: $cmd';
  }
  // 让状态变更后的重建先落地，驱动侧再截图就不会截到旧帧
  await Future<void>.delayed(const Duration(milliseconds: 400));
  return null;
}

/// 从 assets/plugins/ 加载随包插件文件（.json 规则 / .js 插件）
///
/// 与 assets/rules/ 的区别只在来源目录；两者都注册进同一个 SourceManager。
Future<void> _loadBundledPlugins() async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final files = manifest
        .listAssets()
        .where((key) =>
            key.startsWith('assets/plugins/') &&
            (key.endsWith('.json') || key.endsWith('.js')))
        .toList();
    if (files.isEmpty) return;

    // 插件需要真实文件路径，先把资产落到应用支持目录
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'bundled_plugins'));
    await dir.create(recursive: true);
    for (final path in files) {
      final name = p.basename(path);
      final target = File(p.join(dir.path, name));
      if (!await target.exists()) {
        final data = await rootBundle.load(path);
        await target.writeAsBytes(data.buffer.asUint8List(), flush: true);
      }
    }
    final sources = await PluginManager.loadPluginsFromDirectory(dir.path);
    for (final source in sources) {
      gSourceManager.registerSource(source);
    }
    debugPrint('随包插件加载完成：${sources.length} 个');
  } catch (e) {
    debugPrint('加载随包插件失败: $e');
  }
}

/// Debug 专用：从 demo_source 的 HTTP 服务加载演示规则源与目录元数据。
///
/// 服务地址优先取 --dart-define=RESONANCE_DEMO_BASE_URL；桌面默认 127.0.0.1，
/// Android 模拟器默认 10.0.2.2。服务未启动时只跳过演示源，绝不能阻塞 App 启动。
Future<Catalog?> _loadDemoCatalogSource() async {
  const configured = String.fromEnvironment('RESONANCE_DEMO_BASE_URL');
  final fallback =
      Platform.isAndroid ? 'http://10.0.2.2:8787' : 'http://127.0.0.1:8787';
  final base = (configured.isEmpty ? fallback : configured)
      .replaceFirst(RegExp(r'/$'), '');
  final client = io.HttpClient()
    ..connectionTimeout = const Duration(seconds: 3);
  try {
    final ruleJson = await _fetchJson(client, Uri.parse('$base/rule.json'));
    final config = RuleConfig.fromJson(ruleJson);
    final source = RuleBasedMusicSource(config);
    gSourceManager.registerSource(source);
    gSourceManager.setSourceEnabled(config.source.id, true);

    Catalog? catalog;
    try {
      catalog = Catalog.fromJson(
        await _fetchJson(client, Uri.parse('$base/catalog.json')),
      );
    } catch (e) {
      SourceLogBus.instance.emit(
        config.source.id,
        SourceLogLevel.warn,
        '启动',
        '目录元数据加载失败（搜索/播放仍可用）: $e',
      );
    }

    SourceLogBus.instance.emit(
      config.source.id,
      SourceLogLevel.info,
      '启动',
      '已从 $base 加载演示规则源',
    );
    return catalog;
  } catch (e) {
    SourceLogBus.instance.emit(
      'demo_catalog',
      SourceLogLevel.warn,
      '启动',
      '演示源未加载（请先启动 demo_source）: $e',
    );
    return null;
  } finally {
    client.close(force: true);
  }
}

/// 请求一个 JSON 对象；状态非 200 或响应不是对象时抛错，由调用方统一处理。
Future<Map<String, dynamic>> _fetchJson(io.HttpClient client, Uri uri) async {
  final request = await client.getUrl(uri).timeout(const Duration(seconds: 3));
  request.headers.set(io.HttpHeaders.acceptHeader, 'application/json');
  final response = await request.close().timeout(const Duration(seconds: 5));
  final bytes =
      await response.fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
  if (response.statusCode != io.HttpStatus.ok) {
    throw io.HttpException('HTTP ${response.statusCode}', uri: uri);
  }
  final decoded = jsonDecode(utf8.decode(bytes));
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('响应根节点不是 JSON 对象');
  }
  return decoded;
}

/// 从 assets/rules/ 加载所有 .json 规则文件
///
/// 注意：Flutter ≥3.16 不再生成 AssetManifest.json（改为二进制格式），
/// 必须用官方 AssetManifest API 发现资产，否则一条规则都加载不到。
Future<void> _loadRuleSources() async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final ruleFiles = manifest
        .listAssets()
        .where((key) =>
            key.startsWith('assets/rules/') && key.endsWith('.json'))
        .toList();

    for (final path in ruleFiles) {
      try {
        final jsonStr = await rootBundle.loadString(path);
        final json = jsonDecode(jsonStr) as Map<String, dynamic>;
        final config = RuleConfig.fromJson(json);
        final source = RuleBasedMusicSource(config);
        gSourceManager.registerSource(source);
        gSourceManager.setSourceEnabled(config.source.id, true);
      } catch (e) {
        debugPrint('加载规则源失败: $path — $e');
      }
    }
  } catch (e) {
    debugPrint('加载规则源目录失败: $e');
  }
}


/// 应用根 Widget（uiv2 版本）
///
/// 主题与令牌作用域由 uiv2 的 [UiV2App] 负责：uiv2 使用原型自带的配色令牌
/// （深色为默认），不再叠加 v1 的种子色 / 圆角设置，避免两套视觉系统互相覆盖。
class ResonanceApp extends ConsumerWidget {
  /// 构造应用根
  const ResonanceApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const UiV2App();
  }
}


/// 回前台时补一次自动同步与订阅检查（仅该职责，不抢焦点）
class _AppLifecycleObserver with WidgetsBindingObserver {
  final SyncAutoRunner sync;
  final SubscriptionAutoRunner subscriptions;

  _AppLifecycleObserver({required this.sync, required this.subscriptions});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(sync.onForeground());
      unawaited(subscriptions.onForeground());
    }
  }
}

/// 同步把 settings 拉回后：刷新源超时配置 + 热重载订阅（不重启）
Future<void> _reloadRuntimeSettings() async {
  final dao = gDatabaseProvider.settingsDao;
  final raw = await dao.get(SubscriptionSettingsKeys.sourceTimeoutSeconds);
  SourceRuntimeConfig.setRemoteTimeout(
    Duration(
      seconds: int.tryParse(raw ?? '') ??
          SubscriptionSettingsKeys.defaultTimeoutSeconds,
    ),
  );
  final subs = gSubscriptions;
  if (subs != null) await subs.load();
}


/// 读取车载歌词配置（settings 设备本地）
Future<CarLyricsConfig> _loadCarLyricsConfig() async {
  final dao = gDatabaseProvider.settingsDao;
  return CarLyricsConfig.fromSettings(
    scope: await dao.get(CarLyricsSettingsKeys.scope),
    slot: await dao.get(CarLyricsSettingsKeys.slot),
  );
}
