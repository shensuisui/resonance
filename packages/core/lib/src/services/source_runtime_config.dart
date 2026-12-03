import 'dart:async';

import '../models/source_type.dart';

/// 远程源运行时配置
///
/// 为「远程源」（[SourceType.rule] / [SourceType.plugin]）统一提供一份
/// **全局生效**的操作超时预算。它是纯 Dart 的静态配置，不依赖任何第三方库，
/// 也不持有源对象——所有读取方都在**发起操作时**读当前值，
/// 因此修改后对已注册的源立即生效，不需要重启或重建源。
///
/// 为什么需要它：远程源的一次操作（搜索/详情/播放地址/歌词/歌单）内部往往
/// 会串行或并发发起多个 HTTP 请求，单请求超时只能约束其中一个；
/// 只有给整个操作一个整体预算，才能避免「每个请求都刚好没超时、整个操作却卡死」。
///
/// 使用约定：
/// - 修改超时统一走 [setRemoteTimeout]（负责夹取、去重与通知）；
/// - 直接读取 [remoteTimeout] 拿当前预算；
/// - [runRemote] 把一段异步操作套进整体预算，超时抛 [TimeoutException]。
abstract final class SourceRuntimeConfig {
  /// 默认远程源操作超时（30 秒）
  static const Duration defaultRemoteTimeout = Duration(seconds: 30);

  /// 允许配置的最小超时（秒）
  static const int minRemoteTimeoutSeconds = 5;

  /// 允许配置的最大超时（秒）
  static const int maxRemoteTimeoutSeconds = 120;

  /// 当前全局超时
  ///
  /// 每次操作都现读，所以改值后下一次操作即生效（不必重建源）。
  static Duration get remoteTimeout => _remoteTimeout;

  static Duration _remoteTimeout = defaultRemoteTimeout;

  /// 超时变化监听者（收到的是**夹取后**的新值）
  static final List<void Function(Duration)> _listeners = [];

  /// 把任意时长夹取到 [minRemoteTimeoutSeconds, maxRemoteTimeoutSeconds]
  ///
  /// 越界不报错而是夹取：设置项来自 UI/配置，夹取比抛错更符合使用预期。
  static Duration clampRemoteTimeout(Duration value) {
    const min = Duration(seconds: minRemoteTimeoutSeconds);
    const max = Duration(seconds: maxRemoteTimeoutSeconds);
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  /// 设置全局超时（夹取 → 去重 → 通知监听者）
  ///
  /// 值没变时直接返回，不触发监听：监听者通常要同步到底层请求客户端，
  /// 无变化的重复通知只会造成无谓的写入。
  static void setRemoteTimeout(Duration value) {
    final next = clampRemoteTimeout(value);
    if (next == _remoteTimeout) return;
    _remoteTimeout = next;
    // 先拷贝再遍历：监听者里可能有人反注册，避免并发修改
    for (final listener in List<void Function(Duration)>.of(_listeners)) {
      listener(next);
    }
  }

  /// 注册超时变化监听者
  ///
  /// 监听者会收到夹取后的新值；通常用于同步底层请求客户端的单请求超时。
  static void addListener(void Function(Duration) listener) {
    _listeners.add(listener);
  }

  /// 移除超时变化监听者
  static void removeListener(void Function(Duration) listener) {
    _listeners.remove(listener);
  }

  /// 该源类型是否属于「远程源」（需要套整体超时）
  ///
  /// 本地源（[SourceType.local]，扫描/自建/最喜欢）不走网络，不套超时。
  static bool isRemote(SourceType type) =>
      type == SourceType.rule || type == SourceType.plugin;

  /// 在整体超时预算内执行一次远程源操作
  ///
  /// 超时抛 [TimeoutException]（与调用方已有的失败处理保持一致：
  /// 搜索侧被 SourceManager 吞掉并返回空结果，详情/播放侧继续向上抛）。
  static Future<T> runRemote<T>(Future<T> Function() action) {
    final budget = _remoteTimeout;
    return Future<T>.sync(action).timeout(
      budget,
      onTimeout: () => throw TimeoutException(
        '远程源操作超时（${budget.inSeconds}s）',
        budget,
      ),
    );
  }

  /// 恢复默认值并清空监听者（仅测试使用）
  ///
  /// 全局静态状态会跨用例残留，测试之间必须复位；正式代码不要调用。
  static void reset() {
    _remoteTimeout = defaultRemoteTimeout;
    _listeners.clear();
  }
}
