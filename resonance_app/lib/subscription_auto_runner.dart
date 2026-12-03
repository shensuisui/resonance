/// 订阅自动检查运行器：前台定时 + 启动一次 + 回前台补检。
///
/// 只调用「检查」（发现更新），从不自动应用；间隔来自 settings
/// 的 subscription_check_interval（off / 1h / 6h / 12h / 24h）。
///
/// 用 1 分钟 tick + 「距上次检查是否到期」判断，而不是直接用间隔做 Timer：
/// 用户改间隔、同步改间隔都能在 1 分钟内生效，不需要额外通知链。
library;

import 'dart:async';

import 'package:core/core.dart';

/// 订阅自动检查运行器
class SubscriptionAutoRunner {
  /// settings 键：检查间隔
  static const String intervalKey = 'subscription_check_interval';

  /// 设置表
  final SettingsDao settings;

  /// 检查动作（壳工程注入 gSubscriptions.checkAll）
  final Future<void> Function() check;

  /// 启动后延迟多久做第一次检查
  final Duration startupDelay;

  /// 轮询步长（到点判断，不是检查间隔本身）
  final Duration tick;

  Timer? _timer;
  bool _started = false;
  bool _running = false;
  DateTime? _lastCheck;

  /// 构造
  SubscriptionAutoRunner({
    required this.settings,
    required this.check,
    this.startupDelay = const Duration(seconds: 3),
    this.tick = const Duration(minutes: 1),
  });

  /// 启动（幂等）：立即排 tick，延迟一次启动检查
  Future<void> start() async {
    if (_started) return;
    _started = true;
    _timer = Timer.periodic(tick, (_) => unawaited(_tick()));
    await Future<void>.delayed(startupDelay);
    await _tick();
  }

  /// 回前台补一次（仍受间隔约束）
  Future<void> onForeground() => _tick();

  Future<void> _tick() async {
    if (_running) return;
    final interval = await _interval();
    if (interval == null) return;
    final last = _lastCheck;
    if (last != null && DateTime.now().difference(last) < interval) return;
    _running = true;
    try {
      await check();
      _lastCheck = DateTime.now();
    } catch (_) {
      // 自动检查失败不打扰用户；状态由订阅条目自己的 lastError 体现
    } finally {
      _running = false;
    }
  }

  Future<Duration?> _interval() async {
    final raw = await settings.get(intervalKey) ?? '6h';
    return switch (raw) {
      'off' => null,
      '1h' => const Duration(hours: 1),
      '12h' => const Duration(hours: 12),
      '24h' => const Duration(hours: 24),
      _ => const Duration(hours: 6),
    };
  }

  /// 退出/测试用
  Future<void> dispose() async {
    _timer?.cancel();
    _timer = null;
    _started = false;
  }
}
