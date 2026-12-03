/// SourceRuntimeConfig（远程源整体超时）单元测试
///
/// 覆盖：
/// - 默认值与上下界常量
/// - 越界夹取（低于 5s 夹到 5s，高于 120s 夹到 120s）
/// - 值没变时不重复通知监听者
/// - 监听者收到夹取后的新值 / 反注册后不再收到
/// - isRemote 的类型判定
/// - runRemote 正常透传与超时抛 TimeoutException
/// - reset 复位（供测试隔离）
///
/// 注意：该类是静态全局状态，每个用例结束必须 reset，
/// 否则前一个用例改过的超时会污染后面的用例。
library;

import 'dart:async';

import 'package:core/core.dart';
import 'package:test/test.dart';

void main() {
  // 每个用例后复位全局状态与监听者，保证用例之间互不影响
  tearDown(SourceRuntimeConfig.reset);

  group('SourceRuntimeConfig 默认值与夹取', () {
    test('默认超时为 30 秒', () {
      expect(SourceRuntimeConfig.defaultRemoteTimeout,
          const Duration(seconds: 30));
      expect(SourceRuntimeConfig.remoteTimeout, const Duration(seconds: 30));
      expect(SourceRuntimeConfig.minRemoteTimeoutSeconds, 5);
      expect(SourceRuntimeConfig.maxRemoteTimeoutSeconds, 120);
    });

    test('低于下界夹到 5 秒', () {
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 1));
      expect(SourceRuntimeConfig.remoteTimeout, const Duration(seconds: 5));

      // 差 1 毫秒也算越界，同样夹到下界
      SourceRuntimeConfig.setRemoteTimeout(const Duration(milliseconds: 4999));
      expect(SourceRuntimeConfig.remoteTimeout, const Duration(seconds: 5));
    });

    test('高于上界夹到 120 秒', () {
      SourceRuntimeConfig.setRemoteTimeout(const Duration(minutes: 10));
      expect(
          SourceRuntimeConfig.remoteTimeout, const Duration(seconds: 120));
    });

    test('界内值原样保留', () {
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 15));
      expect(SourceRuntimeConfig.remoteTimeout, const Duration(seconds: 15));
    });
  });

  group('SourceRuntimeConfig 监听者', () {
    test('值变化时监听者收到夹取后的新值', () {
      final received = <Duration>[];
      SourceRuntimeConfig.addListener(received.add);

      // 传入 3 秒越界，监听者应收到夹取后的 5 秒（而不是原始值）
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 3));

      expect(received, [const Duration(seconds: 5)]);
      expect(SourceRuntimeConfig.remoteTimeout, const Duration(seconds: 5));
    });

    test('值没变不重复通知', () {
      var notifyCount = 0;
      SourceRuntimeConfig.addListener((_) => notifyCount++);

      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 45));
      // 同值重复设置（以及夹取后同值）都不该再通知
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 45));
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 45));

      expect(notifyCount, 1);
    });

    test('removeListener 后不再收到通知', () {
      var notifyCount = 0;
      void listener(Duration _) => notifyCount++;
      SourceRuntimeConfig.addListener(listener);
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 10));
      expect(notifyCount, 1);

      SourceRuntimeConfig.removeListener(listener);
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 20));
      expect(notifyCount, 1);
    });

    test('reset 恢复默认值并清空监听者', () {
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 60));
      var notifyCount = 0;
      SourceRuntimeConfig.addListener((_) => notifyCount++);

      SourceRuntimeConfig.reset();

      expect(SourceRuntimeConfig.remoteTimeout,
          SourceRuntimeConfig.defaultRemoteTimeout);
      // reset 本身不通知；清空后改值也不该再通知到旧监听者
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 10));
      expect(notifyCount, 0);
    });
  });

  group('SourceRuntimeConfig.isRemote', () {
    test('rule / plugin 视为远程源，local 不套超时', () {
      expect(SourceRuntimeConfig.isRemote(SourceType.rule), isTrue);
      expect(SourceRuntimeConfig.isRemote(SourceType.plugin), isTrue);
      expect(SourceRuntimeConfig.isRemote(SourceType.local), isFalse);
    });
  });

  group('SourceRuntimeConfig.runRemote', () {
    test('预算内完成的 Future 原样透传结果', () async {
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 5));
      final value = await SourceRuntimeConfig.runRemote(() async => 42);
      expect(value, 42);
    });

    test('超过整体预算抛 TimeoutException', () async {
      // 下界 5s 是最短可测预算；被包的 Future 永不完成，5s 后应超时
      SourceRuntimeConfig.setRemoteTimeout(const Duration(seconds: 5));
      final never = Completer<int>().future;

      await expectLater(
        SourceRuntimeConfig.runRemote(() => never),
        throwsA(isA<TimeoutException>()),
      );
    }, timeout: const Timeout(Duration(seconds: 30)));
  });
}
