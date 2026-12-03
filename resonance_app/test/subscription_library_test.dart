/// 订阅库 v2：真实本地 HTTP + 真实 DAO + 真实 SourceManager
///
/// 覆盖：添加/识别、重启离线重建、检查与应用分离、按 id diff、
/// 部分失败保留旧源、订阅开关、删除清理、旧格式丢弃。
library;

import 'dart:convert';
import 'dart:io';

import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonance_app/subscription_library.dart';

/// 单条规则（最小可用：只有 source）
Map<String, dynamic> ruleMap(String id, String name) => <String, dynamic>{
      'source': <String, dynamic>{'id': id, 'name': name},
    };

/// 规则组
String groupBody(List<Map<String, dynamic>> rules) =>
    jsonEncode(<String, dynamic>{'rules': rules});

void main() {
  late HttpServer server;
  late String url;
  late String body;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = 'http://127.0.0.1:' + server.port.toString() + '/rules.json';
    body = jsonEncode(ruleMap('src_a', '源 A'));
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(body);
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  test('添加单规则：注册源、落盘 v2、别名生效', () async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );

    final result = await lib.add(url, '我的源');
    expect(result.ok, isTrue);
    expect(result.sourceCount, 1);
    expect(manager.getSource('src_a'), isNotNull);
    expect(manager.isSourceEnabled('src_a'), isTrue);

    final raw = await db.settingsDao.get(SubscriptionLibrary.settingsKey);
    final list = jsonDecode(raw!) as List<dynamic>;
    final entry = list.single as Map<String, dynamic>;
    expect(entry['v'], 2);
    expect(entry['type'], 'single');
    expect(entry['alias'], '我的源');
    expect((entry['rules'] as List<dynamic>).length, 1);
  });

  test('添加规则组：展开成 N 个源', () async {
    body = groupBody(<Map<String, dynamic>>[
      ruleMap('src_a', '源 A'),
      ruleMap('src_b', '源 B'),
    ]);
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );

    final result = await lib.add(url, null);
    expect(result.ok, isTrue);
    expect(result.sourceCount, 2);
    expect(manager.getSource('src_a'), isNotNull);
    expect(manager.getSource('src_b'), isNotNull);
  });

  test('非法内容：拒绝添加', () async {
    body = jsonEncode(<String, dynamic>{'hello': 'world'});
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );

    final result = await lib.add(url, null);
    expect(result.ok, isFalse);
    expect(result.error, isNotNull);
    expect(manager.getAllSources(), isEmpty);
  });

  test('重启：不联网也能用本地规则重建源', () async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );
    expect((await lib.add(url, null)).ok, isTrue);

    // 断网后模拟重启
    await server.close(force: true);
    final manager2 = SourceManager();
    final lib2 = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager2,
    );
    await lib2.load();
    expect(lib2.count, 1);
    expect(manager2.getSource('src_a'), isNotNull);
    expect(manager2.isSourceEnabled('src_a'), isTrue);
  });

  test('检查只发现、应用才生效；按 id 替换', () async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );
    expect((await lib.add(url, null)).ok, isTrue);
    expect(manager.getSource('src_a')!.sourceInfo.name, '源 A');

    body = jsonEncode(ruleMap('src_a', '源 A v2'));
    final report = await lib.checkAll();
    expect(report.updates, 1);
    expect(lib.hasUpdates, isTrue);
    expect(manager.getSource('src_a')!.sourceInfo.name, '源 A',
        reason: '检查不应用');

    final applied = await lib.apply(null);
    expect(applied.applied, 1);
    expect(manager.getSource('src_a')!.sourceInfo.name, '源 A v2');
    expect(lib.hasUpdates, isFalse);
  });

  test('订阅开关：关=注销，开=离线恢复', () async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );
    expect((await lib.add(url, null)).ok, isTrue);

    await lib.setEnabled(url, false);
    expect(manager.getSource('src_a'), isNull);
    expect(lib.hasUpdates, isFalse);

    await lib.setEnabled(url, true);
    expect(manager.getSource('src_a'), isNotNull);
  });

  test('删除订阅：注销源并清理开关键', () async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );
    expect((await lib.add(url, null)).ok, isTrue);
    await db.settingsDao.set('source_enabled_src_a', '1');

    await lib.remove(url);
    expect(manager.getSource('src_a'), isNull);
    expect(await db.settingsDao.get('source_enabled_src_a'), isNull);
    expect(lib.count, 0);
  });

  test('旧格式订阅：加载时丢弃', () async {
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    await db.settingsDao.set(
      SubscriptionLibrary.settingsKey,
      jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'url': 'https://example.com/old.json',
          'sourceId': 'old_src',
          'rule': '{}',
        },
      ]),
    );
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );
    await lib.load();
    expect(lib.count, 0);
    expect(manager.getAllSources(), isEmpty);
  });

  test('规则组部分失败：成功项替换，失败项保留旧源', () async {
    body = groupBody(<Map<String, dynamic>>[
      ruleMap('src_a', '源 A v1'),
      ruleMap('src_b', '源 B v1'),
    ]);
    final db = InMemoryDatabaseProvider();
    await db.initialize();
    final manager = SourceManager();
    final lib = SubscriptionLibrary(
      settingsDao: db.settingsDao,
      sourceManager: manager,
    );
    expect((await lib.add(url, null)).ok, isTrue);

    // 新内容：a 改名，b 缺少 name 解析失败（但能读出 id）
    body = groupBody(<Map<String, dynamic>>[
      ruleMap('src_a', '源 A v2'),
      <String, dynamic>{
        'source': <String, dynamic>{'id': 'src_b'},
      },
    ]);
    final report = await lib.checkAll();
    expect(report.updates, 1);

    final applied = await lib.apply(null);
    expect(applied.applied, 1);
    expect(applied.partial, 1);
    expect(manager.getSource('src_a')!.sourceInfo.name, '源 A v2');
    expect(manager.getSource('src_b'), isNotNull,
        reason: '解析失败的规则保留旧源');
    expect(manager.getSource('src_b')!.sourceInfo.name, '源 B v1');
  });
}
