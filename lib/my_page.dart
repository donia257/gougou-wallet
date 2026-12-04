import 'package:flutter/material.dart';

import 'cloud_sync.dart';
import 'ledger.dart';
import 'ui.dart';
import 'wallet_overview.dart';

const myContentWidth = 620.0;

class MyPageContent extends StatelessWidget {
  const MyPageContent({
    super.key,
    required this.cloud,
    required this.budgetMonth,
    required this.budgetCents,
    required this.showAccounts,
    required this.onAccountBreakdown,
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
  final bool showAccounts;
  final ValueChanged<bool>? onAccountBreakdown;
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
            const SizedBox(height: 16),
            _MySection(
              title: '账本与数据',
              items: [
                SwitchListTile(
                  key: const ValueKey('account-breakdown'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  secondary: const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: forest,
                  ),
                  title: const Text(
                    '分账统计',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    '在记账、流水和筛选中显示账户',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  value: showAccounts,
                  onChanged: onAccountBreakdown,
                ),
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
            const SizedBox(height: 14),
            _MySection(
              title: '应用',
              items: [
                _MyRow(
                  icon: Icons.system_update_alt_rounded,
                  title: '检查更新',
                  subtitle: '从服务器获取正式版本',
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
      final name = cloud.signedIn ? cloud.username : null;
      final signedIn = name != null;
      return Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: greenSurface,
              border: Border.all(color: walletLine),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: greenSelection,
                      foregroundColor: forest,
                      child: signedIn
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.asset(
                                'assets/brand/wangwang-wallet-logo.png',
                                width: 31,
                                height: 31,
                              ),
                            )
                          : const Icon(Icons.person_outline_rounded),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name ?? '登录汪汪钱包',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            cloud.status,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: muted),
                          ),
                        ],
                      ),
                    ),
                    if (signedIn)
                      IconButton(
                        tooltip: '账号管理',
                        onPressed: onTap,
                        icon: const Icon(
                          Icons.settings_outlined,
                          color: forest,
                        ),
                      )
                    else
                      FilledButton(
                        onPressed: onTap,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                        ),
                        child: const Text(
                          '登录 / 注册',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
                if (!signedIn) ...[
                  const SizedBox(height: 9),
                  const Divider(height: 1, color: walletLine),
                  const SizedBox(height: 7),
                  const Row(
                    children: [
                      Icon(Icons.circle, size: 6, color: forest),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '本机账本可直接使用',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (signedIn)
            _MyRow(
              icon: Icons.sync_rounded,
              title: '云同步',
              subtitle: cloud.conflict != null
                  ? cloud.status
                  : cloud.completedAt == null
                  ? '等待同步'
                  : '上次同步 ${dayKey(cloud.completedAt!)} ${timeLabel(cloud.completedAt!)}',
              onTap: onTap,
            ),
        ],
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
      for (final item in items) ...[
        item,
        const Divider(height: 1, color: walletLine),
      ],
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
    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    minVerticalPadding: 5,
    horizontalTitleGap: 8,
    leading: Icon(icon, color: forest, size: 19),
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
