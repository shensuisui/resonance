/// 订阅库 v2：把「远程规则 JSON 地址」展开成音乐源，并管理检查/应用更新。
///
/// 设计（docs/features/subscriptions.md）：
///   * 一条订阅 = 一个 http(s) 地址，内容是单条规则（含 source）或规则组
///     （数组 / {"rules":[...]}）；
///   * 用户意图（地址、别名、开关、展开后的规则、规范 hash）存 settings['subscriptions']，
///     随备份/同步走；
///   * 运行态（上次检查、错误、待更新内容）存 settings['subscription_runtime']，
///     不进同步白名单；
///   * 启动时用本地规则**离线**重建源，不联网；
///   * 「检查」只发现更新并暂存 pending，「应用」才按 source.id 做 diff。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:core/core.dart';
import 'package:crawler/crawler.dart';
import 'package:crypto/crypto.dart';
import 'package:uiv2/uiv2.dart'
    show
        SubscriptionAddResult,
        SubscriptionApplyReport,
        SubscriptionCheckReport,
        SubscriptionHost,
        SubscriptionSourceView,
        SubscriptionView;

/// 单条已展开规则
class SubscriptionRule {
  /// 规则里的 source.id，作为 diff 主键
  final String id;

  /// 规则原始 JSON（已解析）
  final Map<String, dynamic> json;

  /// 构造
  const SubscriptionRule({required this.id, required this.json});

  /// 序列化
  Map<String, dynamic> toJson() => <String, dynamic>{'id': id, 'rule': json};

  /// 反序列化（脏数据返回 null）
  static SubscriptionRule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final rule = raw['rule'];
    if (id is! String || id.isEmpty || rule is! Map) return null;
    return SubscriptionRule(
      id: id,
      json: rule.map((k, v) => MapEntry(k.toString(), v)),
    );
  }
}

/// 订阅条目（用户意图，随备份/同步）
class SubscriptionEntry {
  /// 订阅地址
  final String url;

  /// 备注名（可空）
  final String? alias;

  /// 类型：single / group
  final String type;

  /// 订阅级开关
  bool enabled;

  /// 规范化内容 hash
  String hash;

  /// 展开后的规则
  List<SubscriptionRule> rules;

  /// 构造
  SubscriptionEntry({
    required this.url,
    required this.type,
    required this.enabled,
    required this.hash,
    required this.rules,
    this.alias,
  });

  /// 序列化（v2）
  Map<String, dynamic> toJson() => <String, dynamic>{
        'v': 2,
        'url': url,
        'type': type,
        'alias': alias,
        'enabled': enabled,
        'hash': hash,
        'rules': <Map<String, dynamic>>[for (final r in rules) r.toJson()],
      };

  /// 反序列化（只接受 v2；旧格式返回 null）
  static SubscriptionEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['v'] != 2) return null;
    final url = raw['url'];
    final type = raw['type'];
    final enabled = raw['enabled'];
    final hash = raw['hash'];
    final rules = raw['rules'];
    if (url is! String || url.isEmpty) return null;
    if (type is! String || (type != 'single' && type != 'group')) return null;
    if (enabled is! bool || hash is! String || rules is! List) return null;
    final parsed = <SubscriptionRule>[];
    for (final item in rules) {
      final rule = SubscriptionRule.fromJson(item);
      if (rule != null) parsed.add(rule);
    }
    if (parsed.isEmpty) return null;
    final alias = raw['alias'];
    return SubscriptionEntry(
      url: url,
      type: type,
      enabled: enabled,
      hash: hash,
      rules: parsed,
      alias: alias is String && alias.isNotEmpty ? alias : null,
    );
  }
}

/// 订阅运行态（本机，不同步）
class SubscriptionRuntime {
  /// 上次检查时间（毫秒）
  int? lastCheckedAt;

  /// 上次检查错误
  String? lastError;

  /// 是否有待应用的更新
  bool hasUpdate = false;

  /// 待应用内容 hash
  String? pendingHash;

  /// 待应用规则（解析成功的部分）
  List<SubscriptionRule> pendingRules = const <SubscriptionRule>[];

  /// 待应用里解析失败的 source.id（用于「失败项保留旧源」）
  List<String> pendingFailedIds = const <String>[];

  /// 上次检查是否部分失败
  bool partialFailure = false;

  /// 与其它来源冲突的 source.id
  List<String> conflicts = const <String>[];

  /// 序列化
  Map<String, dynamic> toJson() => <String, dynamic>{
        if (lastCheckedAt != null) 'lastCheckedAt': lastCheckedAt,
        if (lastError != null) 'lastError': lastError,
        'hasUpdate': hasUpdate,
        if (pendingHash != null) 'pendingHash': pendingHash,
        if (pendingRules.isNotEmpty)
          'pendingRules': <Map<String, dynamic>>[
            for (final r in pendingRules) r.toJson()
          ],
        if (pendingFailedIds.isNotEmpty) 'pendingFailedIds': pendingFailedIds,
        'partialFailure': partialFailure,
        if (conflicts.isNotEmpty) 'conflicts': conflicts,
      };

  /// 反序列化
  static SubscriptionRuntime fromJson(Object? raw) {
    final rt = SubscriptionRuntime();
    if (raw is! Map) return rt;
    final checked = raw['lastCheckedAt'];
    if (checked is int) rt.lastCheckedAt = checked;
    final error = raw['lastError'];
    if (error is String && error.isNotEmpty) rt.lastError = error;
    rt.hasUpdate = raw['hasUpdate'] == true;
    final pendingHash = raw['pendingHash'];
    if (pendingHash is String) rt.pendingHash = pendingHash;
    final pendingRules = raw['pendingRules'];
    if (pendingRules is List) {
      final parsed = <SubscriptionRule>[];
      for (final item in pendingRules) {
        final rule = SubscriptionRule.fromJson(item);
        if (rule != null) parsed.add(rule);
      }
      rt.pendingRules = parsed;
    }
    final failed = raw['pendingFailedIds'];
    if (failed is List) {
      rt.pendingFailedIds = <String>[
        for (final item in failed)
          if (item is String && item.isNotEmpty) item,
      ];
    }
    rt.partialFailure = raw['partialFailure'] == true;
    final conflicts = raw['conflicts'];
    if (conflicts is List) {
      rt.conflicts = <String>[
        for (final item in conflicts)
          if (item is String && item.isNotEmpty) item,
      ];
    }
    return rt;
  }
}

/// 一次解析的结果
class _ParseResult {
  /// single / group
  final String type;

  /// 解析成功的规则
  final List<SubscriptionRule> rules;

  /// 解析失败但能读出 source.id 的规则
  final List<String> failedIds;

  /// 原始条目总数
  final int total;

  /// 整体错误（无法识别时为非 null）
  final String? error;

  const _ParseResult({
    required this.type,
    required this.rules,
    required this.failedIds,
    required this.total,
    this.error,
  });
}

/// 订阅库
class SubscriptionLibrary {
  /// 订阅列表键
  static const String settingsKey = 'subscriptions';

  /// 运行态键（不随同步/备份）
  static const String runtimeKey = 'subscription_runtime';

  /// 设置表
  final SettingsDao settingsDao;

  /// 源管理器
  final SourceManager sourceManager;

  /// 内存中的订阅条目
  final List<SubscriptionEntry> _entries = <SubscriptionEntry>[];

  /// 内存中的运行态（url → runtime）
  final Map<String, SubscriptionRuntime> _runtime =
      <String, SubscriptionRuntime>{};

  /// source.id → 所属订阅 url（用于注销与清理，避免误删别人的源）
  final Map<String, String> _owners = <String, String>{};

  /// 启动时读到的源开关快照（用于离线重建时恢复）
  Map<String, bool> _enabledSnapshot = <String, bool>{};

  bool _busy = false;

  /// 构造
  SubscriptionLibrary({required this.settingsDao, required this.sourceManager});

  /// 交给 uiv2 的宿主
  late final SubscriptionHost host = SubscriptionHost(
    list: () => <SubscriptionView>[for (final e in _entries) _viewOf(e)],
    hasUpdates: () =>
        _entries.any((e) => e.enabled && _runtimeOf(e.url).hasUpdate),
    add: add,
    remove: remove,
    setEnabled: setEnabled,
    checkAll: checkAll,
    apply: apply,
  );

  /// 当前订阅条数
  int get count => _entries.length;

  /// 供 UI 的当前视图
  List<SubscriptionView> get views =>
      <SubscriptionView>[for (final e in _entries) _viewOf(e)];

  /// 是否存在待应用更新
  bool get hasUpdates =>
      _entries.any((e) => e.enabled && _runtimeOf(e.url).hasUpdate);

  /// 首次加载：读持久化数据，离线重建已启用订阅的源（不联网）
  Future<void> load() async {
    // 热重载（同步拉回 settings 后）要先记住旧归属：同步可能已经删掉了某条订阅，
    // 它展开出的源不能继续挂在 SourceManager 里。
    final previousOwners = Map<String, String>.of(_owners);
    _entries.clear();
    _runtime.clear();
    _enabledSnapshot = await _readEnabledSnapshot();

    final raw = await settingsDao.get(settingsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final entry = SubscriptionEntry.fromJson(item);
            if (entry != null) _entries.add(entry);
          }
        }
      } catch (_) {
        // 存储损坏按「没有订阅」处理，不阻塞启动
      }
    }

    final rawRuntime = await settingsDao.get(runtimeKey);
    if (rawRuntime != null && rawRuntime.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawRuntime);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            if (key is String) {
              _runtime[key] = SubscriptionRuntime.fromJson(value);
            }
          });
        }
      } catch (_) {
        // 运行态损坏忽略
      }
    }

    // 新数据里已经不存在的源：注销旧对象
    final keepIds = <String>{
      for (final entry in _entries)
        for (final rule in entry.rules) rule.id,
    };
    for (final old in previousOwners.entries) {
      if (!keepIds.contains(old.key)) {
        sourceManager.unregisterSource(old.key);
      }
    }
    _owners.clear();

    for (final entry in _entries) {
      if (!entry.enabled) continue;
      _registerEntry(entry);
    }
    host.notifyChanged();
  }

  /// 添加订阅
  Future<SubscriptionAddResult> add(String url, String? alias) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return const SubscriptionAddResult(ok: false, error: '请填写订阅地址');
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return const SubscriptionAddResult(ok: false, error: '只支持 http/https 地址');
    }
    if (_entries.any((e) => e.url == trimmed)) {
      return const SubscriptionAddResult(ok: false, error: '该地址已订阅');
    }

    final fetched = await _fetch(trimmed);
    if (fetched.error != null) {
      return SubscriptionAddResult(ok: false, error: fetched.error);
    }
    final parsed = _parse(fetched.data);
    if (parsed.error != null) {
      return SubscriptionAddResult(ok: false, error: parsed.error);
    }
    if (parsed.rules.isEmpty) {
      return const SubscriptionAddResult(ok: false, error: '没有可用的规则');
    }

    final conflicts = <String>[
      for (final rule in parsed.rules)
        if (_isTakenByOther(rule.id, trimmed)) rule.id,
    ];

    final entry = SubscriptionEntry(
      url: trimmed,
      type: parsed.type,
      enabled: true,
      hash: _hashOf(parsed.rules),
      rules: parsed.rules,
      alias: (alias ?? '').trim().isEmpty ? null : alias!.trim(),
    );
    _entries.add(entry);
    _enabledSnapshot = await _readEnabledSnapshot();
    _registerEntry(entry);
    _runtimeOf(trimmed)
      ..conflicts = conflicts
      ..partialFailure = parsed.failedIds.isNotEmpty
      ..lastError = parsed.failedIds.isEmpty
          ? null
          : parsed.failedIds.length.toString() + ' 条规则解析失败';
    await _saveEntries();
    await _saveRuntime();
    host.notifyChanged();
    return SubscriptionAddResult(
      ok: true,
      sourceCount: parsed.rules.length,
      conflicts: conflicts,
    );
  }

  /// 删除订阅（注销其源、清理不再被占用的开关键）
  Future<void> remove(String url) async {
    final index = _entries.indexWhere((e) => e.url == url);
    if (index < 0) return;
    final entry = _entries.removeAt(index);
    _runtime.remove(url);
    await _unregisterEntry(entry, deleteEnabledKeys: true);
    await _saveEntries();
    await _saveRuntime();
    host.notifyChanged();
  }

  /// 切换订阅级开关
  Future<void> setEnabled(String url, bool enabled) async {
    final index = _entries.indexWhere((e) => e.url == url);
    if (index < 0) return;
    final entry = _entries[index];
    if (entry.enabled == enabled) return;
    entry.enabled = enabled;
    if (enabled) {
      _enabledSnapshot = await _readEnabledSnapshot();
      _registerEntry(entry);
    } else {
      await _unregisterEntry(entry, deleteEnabledKeys: false);
    }
    await _saveEntries();
    host.notifyChanged();
  }

  /// 检查全部订阅（只发现，不应用）
  Future<SubscriptionCheckReport> checkAll() async {
    if (_busy) {
      return const SubscriptionCheckReport(checked: 0, updates: 0, failed: 0);
    }
    _busy = true;
    var checked = 0;
    var updates = 0;
    var failed = 0;
    try {
      for (final entry in List<SubscriptionEntry>.of(_entries)) {
        if (!entry.enabled) continue;
        checked++;
        final rt = _runtimeOf(entry.url);
        final fetched = await _fetch(entry.url);
        if (fetched.error != null) {
          rt.lastError = fetched.error;
          rt.lastCheckedAt = DateTime.now().millisecondsSinceEpoch;
          failed++;
          SourceLogBus.instance.emit(
            'subscription',
            SourceLogLevel.warn,
            '检查',
            entry.url + ' 失败：' + (fetched.error ?? ''),
          );
          continue;
        }
        final parsed = _parse(fetched.data);
        if (parsed.error != null || parsed.rules.isEmpty) {
          rt.lastError = parsed.error ?? '没有可用规则';
          rt.lastCheckedAt = DateTime.now().millisecondsSinceEpoch;
          failed++;
          continue;
        }
        final hash = _hashOf(parsed.rules);
        rt.lastCheckedAt = DateTime.now().millisecondsSinceEpoch;
        rt.lastError = null;
        rt.partialFailure = parsed.failedIds.isNotEmpty;
        if (hash == entry.hash) {
          rt.hasUpdate = false;
          rt.pendingHash = null;
          rt.pendingRules = const <SubscriptionRule>[];
          rt.pendingFailedIds = const <String>[];
        } else {
          rt.hasUpdate = true;
          rt.pendingHash = hash;
          rt.pendingRules = parsed.rules;
          rt.pendingFailedIds = parsed.failedIds;
          updates++;
        }
      }
      await _saveRuntime();
      host.notifyChanged();
      return SubscriptionCheckReport(
        checked: checked,
        updates: updates,
        failed: failed,
      );
    } finally {
      _busy = false;
    }
  }

  /// 应用待更新；[url] 为 null 表示全部
  Future<SubscriptionApplyReport> apply(String? url) async {
    if (_busy) {
      return const SubscriptionApplyReport(applied: 0, failed: 0, partial: 0);
    }
    _busy = true;
    var applied = 0;
    var failed = 0;
    var partial = 0;
    try {
      final targets = <SubscriptionEntry>[
        for (final e in _entries)
          if (e.enabled &&
              _runtimeOf(e.url).hasUpdate &&
              (url == null || e.url == url))
            e,
      ];
      for (final entry in targets) {
        final ok = await _applyEntry(entry);
        if (!ok) {
          failed++;
        } else if (_runtimeOf(entry.url).partialFailure) {
          partial++;
          applied++;
        } else {
          applied++;
        }
      }
      await _saveEntries();
      await _saveRuntime();
      host.notifyChanged();
      return SubscriptionApplyReport(
        applied: applied,
        failed: failed,
        partial: partial,
      );
    } finally {
      _busy = false;
    }
  }

  /// 应用一条订阅的 pending
  Future<bool> _applyEntry(SubscriptionEntry entry) async {
    final rt = _runtimeOf(entry.url);
    final pending = rt.pendingRules;
    final pendingHash = rt.pendingHash;
    if (pendingHash == null || pending.isEmpty) {
      rt.hasUpdate = false;
      return false;
    }

    final oldById = <String, SubscriptionRule>{
      for (final r in entry.rules) r.id: r,
    };
    final newById = <String, SubscriptionRule>{
      for (final r in pending) r.id: r,
    };
    final enabledSnapshot = await _readEnabledSnapshot();
    final failedIds = rt.pendingFailedIds.toSet();

    for (final rule in pending) {
      final old = oldById[rule.id];
      if (old == null) {
        _registerRule(entry.url, rule, enabledSnapshot[rule.id] ?? true);
      } else if (_canonicalRule(old) != _canonicalRule(rule)) {
        final preserved = sourceManager.isSourceEnabled(rule.id);
        await _unregisterRule(entry.url, rule.id);
        _registerRule(entry.url, rule, preserved);
      }
    }

    for (final old in entry.rules) {
      if (newById.containsKey(old.id)) continue;
      // 解析失败的规则：保留旧源（失败项不误删）
      if (failedIds.contains(old.id)) continue;
      await _unregisterRule(entry.url, old.id, deleteEnabledKey: true);
    }

    entry.rules = pending;
    entry.hash = pendingHash;
    rt.hasUpdate = false;
    rt.pendingHash = null;
    rt.pendingRules = const <SubscriptionRule>[];
    rt.pendingFailedIds = const <String>[];
    rt.partialFailure = failedIds.isNotEmpty;
    rt.lastError = failedIds.isEmpty
        ? null
        : failedIds.length.toString() + ' 条规则解析失败，已保留旧源';
    return true;
  }

  // ==================== 源注册 ====================

  void _registerEntry(SubscriptionEntry entry) {
    for (final rule in entry.rules) {
      if (_isTakenByOther(rule.id, entry.url)) {
        final rt = _runtimeOf(entry.url);
        if (!rt.conflicts.contains(rule.id)) {
          rt.conflicts = <String>[...rt.conflicts, rule.id];
        }
      }
      _registerRule(entry.url, rule, _enabledSnapshot[rule.id] ?? true);
    }
  }

  void _registerRule(String url, SubscriptionRule rule, bool enabled) {
    try {
      final config = RuleConfig.fromJson(rule.json);
      sourceManager.registerSource(RuleBasedMusicSource(config));
      _owners[rule.id] = url;
      sourceManager.setSourceEnabled(rule.id, enabled);
    } catch (error) {
      SourceLogBus.instance.emit(
        'subscription',
        SourceLogLevel.error,
        '展开',
        rule.id + ' 注册失败：' + error.toString(),
      );
    }
  }

  Future<void> _unregisterEntry(
    SubscriptionEntry entry, {
    required bool deleteEnabledKeys,
  }) async {
    for (final rule in entry.rules) {
      await _unregisterRule(
        entry.url,
        rule.id,
        deleteEnabledKey: deleteEnabledKeys,
      );
    }
  }

  Future<void> _unregisterRule(
    String url,
    String id, {
    bool deleteEnabledKey = false,
  }) async {
    if (_owners[id] != url) return;
    sourceManager.unregisterSource(id);
    _owners.remove(id);
    if (deleteEnabledKey && sourceManager.getSource(id) == null) {
      await settingsDao.delete('source_enabled_' + id);
    }
  }

  /// 该 id 是否被别的来源占用（其它订阅 / 随包源 / 内置源）
  bool _isTakenByOther(String id, String url) {
    final owner = _owners[id];
    if (owner != null) return owner != url;
    return sourceManager.getSource(id) != null;
  }

  // ==================== 持久化 ====================

  Future<void> _saveEntries() async {
    await settingsDao.set(
      settingsKey,
      jsonEncode(<Map<String, dynamic>>[for (final e in _entries) e.toJson()]),
    );
  }

  Future<void> _saveRuntime() async {
    await settingsDao.set(
      runtimeKey,
      jsonEncode(<String, dynamic>{
        for (final e in _runtime.entries) e.key: e.value.toJson(),
      }),
    );
  }

  Future<Map<String, bool>> _readEnabledSnapshot() async {
    final all = await settingsDao.getAll();
    return <String, bool>{
      for (final entry in all.entries)
        if (entry.key.startsWith('source_enabled_'))
          entry.key.substring('source_enabled_'.length): entry.value == '1',
    };
  }

  SubscriptionRuntime _runtimeOf(String url) =>
      _runtime.putIfAbsent(url, SubscriptionRuntime.new);

  SubscriptionView _viewOf(SubscriptionEntry entry) {
    final rt = _runtimeOf(entry.url);
    return SubscriptionView(
      url: entry.url,
      alias: entry.alias ?? '',
      type: entry.type,
      enabled: entry.enabled,
      hasUpdate: entry.enabled && rt.hasUpdate,
      partialFailure: rt.partialFailure,
      lastError: rt.lastError,
      lastCheckedAt: rt.lastCheckedAt,
      sources: <SubscriptionSourceView>[
        for (final rule in entry.rules)
          SubscriptionSourceView(
            id: rule.id,
            name: sourceManager.getSource(rule.id)?.sourceInfo.name ?? rule.id,
            enabled: sourceManager.isSourceEnabled(rule.id),
          ),
      ],
    );
  }

  // ==================== 网络与解析 ====================

  Future<({Object? data, String? error})> _fetch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return (data: null, error: '只支持 http/https 地址');
    }
    const timeout = Duration(seconds: 15);
    const maxBytes = 2 * 1024 * 1024;
    final client = io.HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers
          .set(io.HttpHeaders.userAgentHeader, 'resonance-subscription/1.0');
      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200) {
        return (data: null, error: 'HTTP ' + response.statusCode.toString());
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > maxBytes) {
          return (data: null, error: '内容超过 2MB 上限');
        }
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      return (data: jsonDecode(text), error: null);
    } on TimeoutException {
      return (data: null, error: '请求超时');
    } catch (error) {
      return (data: null, error: '拉取失败：' + error.toString());
    } finally {
      client.close(force: true);
    }
  }

  _ParseResult _parse(Object? decoded) {
    if (decoded is List) {
      return _parseRules(decoded, 'group');
    }
    if (decoded is Map) {
      final map = decoded.map((k, v) => MapEntry(k.toString(), v));
      if (map.containsKey('source')) {
        return _parseRules(<Object?>[map], 'single');
      }
      final rules = map['rules'];
      if (rules is List) {
        return _parseRules(rules, 'group');
      }
    }
    return const _ParseResult(
      type: 'single',
      rules: <SubscriptionRule>[],
      failedIds: <String>[],
      total: 0,
      error: '内容既不是单条规则，也不是规则组',
    );
  }

  _ParseResult _parseRules(List<Object?> items, String type) {
    final rules = <SubscriptionRule>[];
    final failed = <String>[];
    for (final item in items) {
      if (item is Map) {
        final map = item.map((k, v) => MapEntry(k.toString(), v));
        try {
          final config = RuleConfig.fromJson(map);
          rules.add(SubscriptionRule(id: config.source.id, json: map));
          continue;
        } catch (_) {
          // 落到下面记录失败 id
        }
        final source = map['source'];
        if (source is Map) {
          final id = source['id'];
          if (id is String && id.isNotEmpty) failed.add(id);
        }
      }
    }
    return _ParseResult(
      type: type,
      rules: rules,
      failedIds: failed,
      total: items.length,
    );
  }

  String _hashOf(List<SubscriptionRule> rules) {
    final sorted = <SubscriptionRule>[...rules]
      ..sort((a, b) => a.id.compareTo(b.id));
    final canonical =
        sorted.map((r) => r.id + ':' + _canonicalRule(r)).join('\n');
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  String _canonicalRule(SubscriptionRule rule) => _canonicalJson(rule.json);

  /// 键排序的稳定 JSON（字段顺序/空白不影响 hash）
  String _canonicalJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((e) => e.toString()).toList()..sort();
      return '{' +
          keys
              .map((k) => jsonEncode(k) + ':' + _canonicalJson(value[k]))
              .join(',') +
          '}';
    }
    if (value is List) {
      return '[' + value.map(_canonicalJson).join(',') + ']';
    }
    return jsonEncode(value);
  }
}
