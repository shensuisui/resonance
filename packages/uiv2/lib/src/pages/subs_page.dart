/// 订阅页 —— 通过 SubscriptionHost 对接真实订阅库
///
/// uiv2 不直接依赖 packages/ui（避免两套 UI 互相纠缠），订阅的持久化与源展开
/// 逻辑由壳工程注入 [SubscriptionHost]。未注入时给出明确说明，不伪造数据。
///
/// 交互（docs/features/subscriptions.md）：
///   * 添加：URL + 可选备注名，自动识别单规则/规则组；
///   * 检查更新只发现，不自动应用；应用入口在顶部「应用全部」或每条「更新」；
///   * 每条可单独开关、展开查看它展开出的源、删除（二次确认）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../components/sheets.dart';
import '../components/surfaces.dart';
import '../design/icons.dart';
import '../design/tokens.dart';
import '../design/typography.dart';
import '../providers/providers.dart';
import '../widgets/page_shell.dart';

/// 订阅页
class SubsPage extends ConsumerWidget {
  /// 构造页面
  const SubsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(subscriptionHostProvider);
    return PageShell(
      child: host == null
          ? const _HostMissing()
          : ListenableBuilder(
              listenable: host,
              builder: (context, _) => _SubsBody(host: host),
            ),
    );
  }
}

/// 宿主未注入时的说明
class _HostMissing extends StatelessWidget {
  /// 构造
  const _HostMissing();

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHead(title: '订阅', sub: '订阅会把一个远程地址展开成音乐源。'),
        UiV2Panel(
          padding: const EdgeInsets.all(UiV2Spacing.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('订阅管理能力未接入。',
                  style: UiV2Text.rowLabel.copyWith(color: t.text)),
              const SizedBox(height: UiV2Spacing.s2),
              Text(
                'uiv2 通过壳工程注入的 SubscriptionHost 管理订阅；当前宿主为空，'
                '说明这个入口还没被壳工程装配。',
                style: UiV2Text.bodyDim.copyWith(color: t.textDim),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 订阅页主体（宿主已注入）
class _SubsBody extends ConsumerStatefulWidget {
  /// 订阅宿主
  final SubscriptionHost host;

  /// 构造
  const _SubsBody({required this.host});

  @override
  ConsumerState<_SubsBody> createState() => _SubsBodyState();
}

class _SubsBodyState extends ConsumerState<_SubsBody> {
  final TextEditingController _url = TextEditingController();
  final TextEditingController _alias = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    _alias.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    final views = widget.host.list();
    final updateCount = views.where((v) => v.hasUpdate).length;
    final sourceCount =
        views.fold<int>(0, (sum, v) => sum + v.sources.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHead(
          title: '订阅',
          sub: views.length.toString() +
              ' 条订阅 · 已展开 ' +
              sourceCount.toString() +
              ' 个源' +
              (updateCount > 0 ? ' · ' + updateCount.toString() + ' 条有更新' : ''),
        ),
        UiV2Section(
          title: '添加订阅',
          child: UiV2Panel(
            padding: const EdgeInsets.all(UiV2Spacing.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '支持单条规则 JSON，或数组 / {"rules":[...]} 形式的规则组；'
                  '订阅内容只保存在本地，随备份与同步走。',
                  style: UiV2Text.hint.copyWith(color: t.textDim),
                ),
                const SizedBox(height: UiV2Spacing.s3),
                _Input(
                  fieldKey: const ValueKey('subs_url'),
                  controller: _url,
                  hint: 'https://example.com/rules.json',
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: UiV2Spacing.s2),
                _Input(
                  fieldKey: const ValueKey('subs_alias'),
                  controller: _alias,
                  hint: '备注名（可选）',
                ),
                const SizedBox(height: UiV2Spacing.s3),
                UiV2Button(
                  label: _busy ? '正在展开…' : '添加订阅',
                  icon: UiV2Icons.plus,
                  variant: UiV2ButtonVariant.primary,
                  block: true,
                  onTap: _busy ? null : _add,
                ),
              ],
            ),
          ),
        ),
        UiV2Section(
          title: '更新',
          child: Row(
            children: [
              Expanded(
                child: UiV2Button(
                  label: '检查更新',
                  icon: UiV2Icons.clock,
                  variant: UiV2ButtonVariant.soft,
                  block: true,
                  onTap: _busy ? null : _checkAll,
                ),
              ),
              const SizedBox(width: UiV2Spacing.s3),
              Expanded(
                child: UiV2Button(
                  label: updateCount > 0
                      ? '应用全部（' + updateCount.toString() + '）'
                      : '应用全部',
                  icon: UiV2Icons.download,
                  variant: UiV2ButtonVariant.primary,
                  block: true,
                  onTap: _busy || updateCount == 0 ? null : _applyAll,
                ),
              ),
            ],
          ),
        ),
        UiV2Section(
          title: '已订阅（' + views.length.toString() + '）',
          child: views.isEmpty
              ? UiV2Panel(
                  padding: const EdgeInsets.all(UiV2Spacing.s4),
                  child: UiV2Empty(
                    title: '还没有订阅',
                    text: '填一个远程规则地址，展开后会出现在音乐源列表。',
                    icon: UiV2Icons.globe,
                  ),
                )
              : Column(
                  children: [
                    for (final view in views)
                      Padding(
                        padding: const EdgeInsets.only(bottom: UiV2Spacing.s3),
                        child: _SubscriptionCard(
                          key: ValueKey(view.url),
                          view: view,
                          host: widget.host,
                        ),
                      ),
                  ],
                ),
        ),
        UiV2Section(
          title: '说明',
          child: UiV2Panel(
            padding: const EdgeInsets.all(UiV2Spacing.s4),
            child: Text(
              '「检查更新」只发现变化并把新规则暂存起来，不会自动替换；'
              '点「更新」或「应用全部」才真正生效。关闭订阅会注销它展开出的源，'
              '重新打开时用本地规则离线恢复。',
              style: UiV2Text.hint.copyWith(color: t.textDim),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _add() async {
    final url = _url.text.trim();
    if (url.isEmpty) {
      showUiV2Toast(context, '请先填写订阅地址');
      return;
    }
    setState(() => _busy = true);
    final result = await widget.host.add(url, _alias.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.ok) {
      _url.clear();
      _alias.clear();
      ref.invalidate(sourceListProvider);
      final conflict = result.conflicts.isEmpty
          ? ''
          : '（' + result.conflicts.length.toString() + ' 个 id 冲突）';
      showUiV2Toast(
        context,
        '订阅已展开：' + result.sourceCount.toString() + ' 个源' + conflict,
        info: result.conflicts.isNotEmpty,
      );
    } else {
      showUiV2Toast(context, '订阅失败：' + (result.error ?? '未知错误'), info: true);
    }
  }

  Future<void> _checkAll() async {
    setState(() => _busy = true);
    final report = await widget.host.checkAll();
    if (!mounted) return;
    setState(() => _busy = false);
    showUiV2Toast(
      context,
      '检查完成：' +
          report.updates.toString() +
          ' 条有更新 · ' +
          report.failed.toString() +
          ' 条失败',
      info: report.failed > 0,
    );
  }

  Future<void> _applyAll() async {
    setState(() => _busy = true);
    final report = await widget.host.apply(null);
    if (!mounted) return;
    setState(() => _busy = false);
    ref.invalidate(sourceListProvider);
    showUiV2Toast(
      context,
      '已应用 ' +
          report.applied.toString() +
          ' 条' +
          (report.partial > 0
              ? '（部分失败 ' + report.partial.toString() + '）'
              : ''),
      info: report.failed > 0 || report.partial > 0,
    );
  }
}

/// 文本输入框（与页面风格一致）
class _Input extends StatelessWidget {
  /// 输入框 key（自动化/测试定位用）
  final Key? fieldKey;

  /// 控制器
  final TextEditingController controller;

  /// 提示
  final String hint;

  /// 键盘类型
  final TextInputType? keyboardType;

  /// 构造
  const _Input({
    required this.controller,
    required this.hint,
    this.fieldKey,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboardType,
      style: UiV2Text.body.copyWith(color: t.text),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: UiV2Text.body.copyWith(color: t.textMute),
        filled: true,
        fillColor: t.surface2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: UiV2Spacing.s4,
          vertical: UiV2Spacing.s3,
        ),
        border: OutlineInputBorder(
          borderRadius: UiV2Radii.brMd,
          borderSide: BorderSide(color: t.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: UiV2Radii.brMd,
          borderSide: BorderSide(color: t.line),
        ),
      ),
    );
  }
}

/// 单条订阅卡片
class _SubscriptionCard extends StatefulWidget {
  /// 展示模型
  final SubscriptionView view;

  /// 宿主
  final SubscriptionHost host;

  /// 构造
  const _SubscriptionCard({super.key, required this.view, required this.host});

  @override
  State<_SubscriptionCard> createState() => _SubscriptionCardState();
}

class _SubscriptionCardState extends State<_SubscriptionCard> {
  bool _expanded = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final t = UiV2Theme.of(context);
    final v = widget.view;
    return UiV2Panel(
      padding: const EdgeInsets.all(UiV2Spacing.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiV2Text.rowLabel.copyWith(color: t.text),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      v.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiV2Text.hint.copyWith(color: t.textMute),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: UiV2Spacing.s2),
              UiV2Switch(
                value: v.enabled,
                semanticLabel: v.enabled ? '停用订阅' : '启用订阅',
                onChanged: _busy ? null : _toggle,
              ),
            ],
          ),
          const SizedBox(height: UiV2Spacing.s3),
          Wrap(
            spacing: UiV2Spacing.s2,
            runSpacing: UiV2Spacing.s2,
            children: [
              UiV2Badge(label: v.typeLabel),
              UiV2Badge(
                label: v.enabled ? '已启用' : '已停用',
                tone: v.enabled ? UiV2BadgeTone.ok : UiV2BadgeTone.plain,
              ),
              if (v.hasUpdate)
                const UiV2Badge(label: '有更新', tone: UiV2BadgeTone.accent),
              if (v.partialFailure) const UiV2Badge(label: '部分失败'),
              if (v.lastError != null) const UiV2Badge(label: '检查失败'),
            ],
          ),
          if (v.lastCheckedAt != null) ...[
            const SizedBox(height: UiV2Spacing.s2),
            Text(
              '上次检查：' + _formatTime(v.lastCheckedAt!),
              style: UiV2Text.hint.copyWith(color: t.textMute),
            ),
          ],
          if (v.lastError != null) ...[
            const SizedBox(height: UiV2Spacing.s2),
            Text(
              v.lastError!,
              style: UiV2Text.hint.copyWith(color: t.danger),
            ),
          ],
          const SizedBox(height: UiV2Spacing.s3),
          Row(
            children: [
              UiV2GhostMini(
                label: _expanded ? '收起源' : '查看源',
                onTap: () => setState(() => _expanded = !_expanded),
              ),
              const Spacer(),
              if (v.hasUpdate) ...[
                UiV2GhostMini(
                  label: '更新',
                  icon: UiV2Icons.download,
                  onTap: _busy ? null : _apply,
                ),
                const SizedBox(width: UiV2Spacing.s2),
              ],
              UiV2GhostMini(
                label: '删除',
                danger: true,
                onTap: _busy ? null : _delete,
              ),
            ],
          ),
          if (_expanded) ...[
            const SizedBox(height: UiV2Spacing.s3),
            for (final source in v.sources)
              Padding(
                padding: const EdgeInsets.only(top: UiV2Spacing.s2),
                child: Row(
                  children: [
                    UiV2Badge(
                      label: source.enabled ? '启用' : '停用',
                      tone: source.enabled
                          ? UiV2BadgeTone.ok
                          : UiV2BadgeTone.plain,
                    ),
                    const SizedBox(width: UiV2Spacing.s2),
                    Expanded(
                      child: Text(
                        source.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiV2Text.hint.copyWith(color: t.textDim),
                      ),
                    ),
                    Text(
                      source.id,
                      style: UiV2Text.hint.copyWith(color: t.textMute),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _toggle(bool enabled) async {
    setState(() => _busy = true);
    await widget.host.setEnabled(widget.view.url, enabled);
    if (!mounted) return;
    setState(() => _busy = false);
    showUiV2Toast(
      context,
      enabled ? '订阅已启用，源已恢复' : '订阅已停用，源已注销',
    );
  }

  Future<void> _apply() async {
    setState(() => _busy = true);
    final report = await widget.host.apply(widget.view.url);
    if (!mounted) return;
    setState(() => _busy = false);
    showUiV2Toast(
      context,
      report.applied > 0
          ? '已更新'
          : (report.failed > 0 ? '更新失败' : '没有可应用的更新'),
      info: report.applied == 0,
    );
  }

  Future<void> _delete() async {
    await showConfirmSheet(
      context,
      title: '删除订阅',
      text: '将注销它展开出的全部源，并删除订阅记录；不可撤销。',
      confirmLabel: '删除',
      onConfirm: () async {
        setState(() => _busy = true);
        await widget.host.remove(widget.view.url);
        if (!mounted) return;
        setState(() => _busy = false);
        showUiV2Toast(context, '订阅已删除');
      },
    );
  }

  String _formatTime(int millis) {
    final at = DateTime.fromMillisecondsSinceEpoch(millis);
    String two(int value) => value < 10 ? '0' + value.toString() : value.toString();
    return at.year.toString() +
        '-' +
        two(at.month) +
        '-' +
        two(at.day) +
        ' ' +
        two(at.hour) +
        ':' +
        two(at.minute);
  }
}
