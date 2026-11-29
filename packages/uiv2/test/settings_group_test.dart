/// UiV2SettingGroup / UiV2Note 组件测试
///
/// 覆盖：三档分隔线（auto / always / none）、说明段抑制分隔线、
/// 组尾插槽（footer）与 footerDivider、空行列表 + footer、默认尾块内边距。
/// 说明数据来源：全部用真实组件 + 真实暗色令牌，不 mock 任何样式。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uiv2/uiv2.dart';

/// 渲染一个设置组（暗色令牌 + Material 上下文）
Future<void> pumpGroup(WidgetTester tester, Widget group) async {
  await tester.pumpWidget(
    UiV2Theme(
      tokens: UiV2Tokens.dark,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(padding: const EdgeInsets.all(16), child: group),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 数分隔线：组内分隔线是「只有 color、没有 decoration」的 1px Container
int countDividers(WidgetTester tester) {
  return tester
      .widgetList<Container>(find.byType(Container))
      .where((c) => c.color != null && c.constraints?.maxHeight == 1)
      .length;
}

/// 三行普通行（值行 / 值行 / 值行）
List<Widget> threeRows() => const [
  UiV2ListRow(label: '甲', hint: '一'),
  UiV2ListRow(label: '乙', hint: '二'),
  UiV2ListRow(label: '丙', hint: '三'),
];

void main() {
  testWidgets('auto：三行之间两条线，末行之后不画', (tester) async {
    await pumpGroup(tester, UiV2SettingGroup(rows: threeRows()));
    expect(find.text('甲'), findsOneWidget);
    expect(find.text('丙'), findsOneWidget);
    expect(countDividers(tester), 2);
  });

  testWidgets('always：三行之后都画线（含末行）', (tester) async {
    await pumpGroup(
      tester,
      UiV2SettingGroup(rows: threeRows(), divider: UiV2DividerMode.always),
    );
    expect(countDividers(tester), 3);
  });

  testWidgets('none：整组不画线', (tester) async {
    await pumpGroup(
      tester,
      UiV2SettingGroup(rows: threeRows(), divider: UiV2DividerMode.none),
    );
    expect(countDividers(tester), 0);
  });

  testWidgets('说明段紧贴上一行：Note 前后都不画线', (tester) async {
    await pumpGroup(
      tester,
      UiV2SettingGroup(
        rows: const [
          UiV2ListRow(label: '扫描目录', hint: 'D:\\Music'),
          UiV2Note('已扫描 12 首 · 支持 mp3 / flac。'),
        ],
      ),
    );
    // 两行在 auto 下本应有 1 条线，但说明段属于上一行的补充说明
    expect(countDividers(tester), 0);
    expect(find.text('已扫描 12 首 · 支持 mp3 / flac。'), findsOneWidget);
  });

  testWidgets('组尾插槽：默认不画线，footerDivider 打开后画线', (tester) async {
    await pumpGroup(
      tester,
      UiV2SettingGroup(
        rows: const [
          UiV2ListRow(label: '甲'),
          UiV2ListRow(label: '乙'),
        ],
        footer: const Text('尾部内容'),
      ),
    );
    expect(find.text('尾部内容'), findsOneWidget);
    expect(countDividers(tester), 1); // 仅甲乙之间

    await pumpGroup(
      tester,
      UiV2SettingGroup(
        rows: const [
          UiV2ListRow(label: '甲'),
          UiV2ListRow(label: '乙'),
        ],
        footer: const Text('尾部内容'),
        footerDivider: true,
      ),
    );
    expect(countDividers(tester), 2); // 甲乙之间 + 尾块上方
  });

  testWidgets('空行列表 + footer：只渲染组尾，无线', (tester) async {
    await pumpGroup(tester, const UiV2SettingGroup(footer: Text('只有尾块')));
    expect(find.text('只有尾块'), findsOneWidget);
    expect(countDividers(tester), 0);
  });

  testWidgets('默认尾块内边距：左右 16、上 0、下 16（上边距由行自带）', (tester) async {
    await pumpGroup(
      tester,
      const UiV2SettingGroup(
        rows: [UiV2ListRow(label: '甲')],
        footer: Text('尾部内容'),
      ),
    );
    final padding = tester.widget<Padding>(
      find
          .ancestor(of: find.text('尾部内容'), matching: find.byType(Padding))
          .first,
    );
    expect(
      padding.padding,
      const EdgeInsets.fromLTRB(
        UiV2Spacing.s4,
        0,
        UiV2Spacing.s4,
        UiV2Spacing.s4,
      ),
    );
  });

  testWidgets('空组：不渲染任何文本也不崩', (tester) async {
    await pumpGroup(tester, const UiV2SettingGroup());
    expect(find.byType(UiV2SettingGroup), findsOneWidget);
    expect(countDividers(tester), 0);
  });
}
