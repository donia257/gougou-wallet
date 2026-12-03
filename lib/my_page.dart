import 'package:flutter/material.dart';

import 'cloud_sync.dart';
import 'ledger.dart';
import 'ui.dart';

const myContentWidth = 620.0;

class MyPageTitle extends StatelessWidget {
  const MyPageTitle({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: myContentWidth),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          header: true,
          child: const Text('我的', style: WalletSliverHeader.compactTitleStyle),
        ),
      ),
    ),
  );
}

class MyPageContent extends StatelessWidget {
  const MyPageContent({
    super.key,
    required this.cloud,
    required this.budgetMonth,
    required this.budgetCents,
    required this.onAccount,
    required this.onCategories,
    required this.onBudget,
    required this.onImport,
    required this.onBackup,
    required this.onRecycleBin,
    required this.onUpdate,
    required this.onAbout,
  });

  final CloudSyncController cloud;
  final DateTime budgetMonth;
  final int? budgetCents;
  final VoidCallback? onAccount;
  final VoidCallback? onCategories;
  final VoidCallback? onBudget;
  final VoidCallback? onImport;
  final VoidCallback? onBackup;
  final VoidCallback? onRecycleBin;
  final VoidCallback onUpdate;
  final VoidCallback onAbout;

  @override
  Widget build(BuildContext context) {
    final budget = budgetCents;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: myContentWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _AccountCard(cloud: cloud, onTap: onAccount),
            const SizedBox(height: 24),
            _MySection(
              title: '记账偏好',
              items: [
                _MyRow(
                  icon: Icons.track_changes_rounded,
                  title: '生活预算',
                  subtitle:
                      '${budgetMonth.month} 月 · ${budget == null ? '未设置' : '¥ ${money(budget)}'}',
                  onTap: onBudget,
                ),
                _MyRow(
                  icon: Icons.category_outlined,
                  title: '分类管理',
                  subtitle: '编辑并排列收支分类',
                  onTap: onCategories,
                ),
              ],
            ),
            const SizedBox(height: 20),
            _MySection(
              title: '账本工具',
              items: [
                _MyRow(
                  icon: Icons.playlist_add_rounded,
                  title: '账单导入',
                  subtitle: '微信和支付宝 · 支持按批次撤销',
                  onTap: onImport,
                ),
                _MyRow(
                  icon: Icons.inventory_2_outlined,
                  title: '数据与备份',
                  subtitle: '导出、恢复与本机快照',
                  onTap: onBackup,
                ),
                _MyRow(
                  icon: Icons.delete_outline,
                  title: '回收站',
                  subtitle: '解锁后查看和恢复已删除账单',
                  onTap: onRecycleBin,
                ),
              ],
            ),
            const SizedBox(height: 20),
            _MySection(
              title: '应用',
              items: [
                _MyRow(
                  icon: Icons.system_update_alt_rounded,
                  title: '检查更新',
                  subtitle: 'GitHub 正式版本',
                  onTap: onUpdate,
                ),
                _MyRow(
                  icon: Icons.info_outline_rounded,
                  title: '关于汪汪钱包',
                  subtitle: 'v$appVersion · 构建 $appBuild',
                  onTap: onAbout,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.cloud, required this.onTap});

  final CloudSyncController cloud;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cloud,
    builder: (context, _) {
      final account = cloud.signedIn ? cloud.username : null;
      final attention = cloud.conflict != null;
      return Material(
        color: forest,
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [forest, Color(0xFF173E32)],
            ),
          ),
          child: MergeSemantics(
            child: InkWell(
              onTap: onTap,
              overlayColor: const WidgetStatePropertyAll(Color(0x29FFFFFF)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0x26E5F5D9),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        attention
                            ? Icons.sync_problem_rounded
                            : cloud.signedIn
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_outlined,
                        color: const Color(0xFFF3F8E8),
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '账号与云同步',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              height: 1.35,
                            ),
                          ),
                          if (account != null) ...[
                            const SizedBox(height: 5),
                            Text(
                              account,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              ),
                            ),
                          ],
                          const SizedBox(height: 5),
                          Text(
                            cloud.status,
                            style: TextStyle(
                              color: attention
                                  ? const Color(0xFFFFDEA8)
                                  : const Color(0xFFE4F1E8),
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        color: Color(0xFFE4F1E8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _MySection extends StatelessWidget {
  const _MySection({required this.title, required this.items});

  final String title;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 3, bottom: 9),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: const TextStyle(
              color: ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      panel(
        Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                const Divider(
                  height: 1,
                  indent: 65,
                  endIndent: 16,
                  color: Color(0xFFE4E9E1),
                ),
              items[i],
            ],
          ],
        ),
      ),
    ],
  );
}

class _MyRow extends StatelessWidget {
  const _MyRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    enabled: onTap != null,
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    minVerticalPadding: 10,
    horizontalTitleGap: 12,
    leading: DecoratedBox(
      decoration: BoxDecoration(
        color: greenSurface,
        borderRadius: BorderRadius.circular(13),
      ),
      child: SizedBox.square(
        dimension: 39,
        child: Icon(icon, color: forest, size: 21),
      ),
    ),
    title: Text(
      title,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(
        subtitle,
        style: const TextStyle(color: muted, fontSize: 12, height: 1.4),
      ),
    ),
    trailing: const Icon(Icons.chevron_right_rounded, color: muted, size: 20),
  );
}
