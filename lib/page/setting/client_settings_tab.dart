import 'package:code_proxy/model/proxy_client.dart';
import 'package:code_proxy/theme/shadcn_colors.dart';
import 'package:code_proxy/theme/shadcn_spacing.dart';
import 'package:code_proxy/util/auth_token_util.dart';
import 'package:code_proxy/view_model/setting_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:signals/signals_flutter.dart';

Color _cardColor(Brightness brightness) => brightness == Brightness.light
    ? ShadcnColors.zinc100
    : ShadcnColors.zinc900;

Color _dividerColor(Brightness brightness) => brightness == Brightness.light
    ? ShadcnColors.zinc200
    : ShadcnColors.zinc500.withValues(alpha: 0.25);

String _mark(ProxyClientId client) => switch (client) {
  ProxyClientId.claudeCode => 'CC',
  ProxyClientId.claudeDesktop => 'CD',
  ProxyClientId.athena => 'AT',
  ProxyClientId.pi => 'π',
  ProxyClientId.raycastAgent => 'RA',
  ProxyClientId.zed => 'ZD',
};

String _syncPath(ProxyClientId client) => switch (client) {
  ProxyClientId.claudeCode => '~/.claude/settings.json',
  ProxyClientId.claudeDesktop => 'Claude-3p/configLibrary · Code Proxy',
  ProxyClientId.athena => '~/.athena/providers/code-proxy.yaml',
  ProxyClientId.pi => '~/.pi/agent/models.json',
  ProxyClientId.raycastAgent => 'harness.json · 仅同步 Base URL',
  ProxyClientId.zed => '~/.config/zed/settings.json',
};

class ClientSettingsTab extends StatefulWidget {
  final SettingViewModel viewModel;

  const ClientSettingsTab({super.key, required this.viewModel});

  @override
  State<ClientSettingsTab> createState() => _ClientSettingsTabState();
}

class _AccessInfoPanel extends StatefulWidget {
  final SettingViewModel viewModel;

  const _AccessInfoPanel({required this.viewModel});

  @override
  State<_AccessInfoPanel> createState() => _AccessInfoPanelState();
}

class _AccessInfoPanelState extends State<_AccessInfoPanel> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    return Watch((context) {
      final theme = Theme.of(context);
      final brightness = theme.brightness;
      final muted = ShadcnColors.mutedForeground(brightness);
      final token = widget.viewModel.proxyAuthToken.value;
      final port = widget.viewModel.proxyPort.value;
      final baseUrl = 'http://127.0.0.1:$port';
      final display = _revealed ? token : maskAuthToken(token);
      return Container(
        padding: const EdgeInsets.all(ShadcnSpacing.spacing16),
        decoration: BoxDecoration(
          color: _cardColor(brightness),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '接入信息',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: ShadcnSpacing.spacing12),
                Expanded(
                  child: Text(
                    '所有客户端共用同一组地址与 Key',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: ShadcnSpacing.spacing12),
            LayoutBuilder(
              builder: (context, constraints) {
                final baseUrlField = _buildField(
                  context,
                  label: Text('Base URL'),
                  value: baseUrl,
                  actions: [
                    _IconAction(
                      icon: LucideIcons.copy,
                      onPressed: () => _copy(baseUrl, '已复制 Base URL'),
                    ),
                  ],
                );
                final apiKeyField = _buildField(
                  context,
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: ShadcnSpacing.spacing8,
                    children: [
                      const Text('API Key'),
                      ShadBadge.secondary(
                        child: Text(
                          '本地访问 Key',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                  value: display.isEmpty ? '加载中…' : display,
                  actions: [
                    _IconAction(
                      icon: _revealed ? LucideIcons.eyeClosed : LucideIcons.eye,
                      onPressed: token.isEmpty
                          ? null
                          : () => setState(() => _revealed = !_revealed),
                    ),
                    _IconAction(
                      icon: LucideIcons.copy,
                      onPressed: token.isEmpty
                          ? null
                          : () => _copy(token, '已复制 API Key'),
                    ),
                  ],
                );
                if (constraints.maxWidth >= 640) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: ShadcnSpacing.spacing12,
                    children: [
                      Expanded(child: baseUrlField),
                      Expanded(child: apiKeyField),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: ShadcnSpacing.spacing12,
                  children: [baseUrlField, apiKeyField],
                );
              },
            ),
          ],
        ),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    widget.viewModel.loadProxyAccessInfo();
  }

  Widget _buildField(
    BuildContext context, {
    required Widget label,
    required String value,
    required List<Widget> actions,
  }) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final muted = ShadcnColors.mutedForeground(brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle(
          style: theme.textTheme.bodySmall!.copyWith(color: muted),
          child: label,
        ),
        const SizedBox(height: ShadcnSpacing.spacing8),
        Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.only(
            left: ShadcnSpacing.spacing12,
            right: ShadcnSpacing.spacing4,
          ),
          decoration: BoxDecoration(
            color: ShadcnColors.background(brightness),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  value,
                  maxLines: 1,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              ...actions,
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ShadSonner.of(context).show(ShadToast(description: Text(message)));
  }
}

class _ClientActionRow extends StatelessWidget {
  final String title;
  final String description;
  final Widget action;

  const _ClientActionRow({
    required this.title,
    required this.description,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = ShadcnColors.mutedForeground(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShadcnSpacing.spacing12,
        vertical: ShadcnSpacing.spacing12,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: muted,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: ShadcnSpacing.spacing16),
          action,
        ],
      ),
    );
  }
}

class _ClientCard extends StatelessWidget {
  final ProxyClientId client;
  final bool enabled;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<bool> onEnabledChanged;
  final Widget body;

  const _ClientCard({
    required this.client,
    required this.enabled,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onEnabledChanged,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final cardColor = _cardColor(brightness);
    final muted = ShadcnColors.mutedForeground(brightness);
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Material(
            color: cardColor,
            child: InkWell(
              onTap: onToggleExpanded,
              mouseCursor: SystemMouseCursors.click,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  14,
                  ShadcnSpacing.spacing12,
                  14,
                  ShadcnSpacing.spacing12,
                ),
                child: Row(
                  children: [
                    _ClientMark(client: client, enabled: enabled),
                    const SizedBox(width: ShadcnSpacing.spacing12),
                    Expanded(
                      child: Text(
                        client.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: enabled ? null : muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: ShadcnSpacing.spacing8),
                    AnimatedRotation(
                      turns: expanded ? 0.25 : 0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      child: Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: muted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    ShadSwitch(
                      key: ValueKey('client-switch-${client.name}'),
                      value: enabled,
                      onChanged: onEnabledChanged,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded) body,
        ],
      ),
    );
  }
}

class _ClientFactRow extends StatelessWidget {
  final String label;
  final String value;

  const _ClientFactRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = ShadcnColors.mutedForeground(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShadcnSpacing.spacing12,
        vertical: ShadcnSpacing.spacing12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
          const SizedBox(width: ShadcnSpacing.spacing8),
          Expanded(child: Text(value, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class _ClientMark extends StatelessWidget {
  final ProxyClientId client;
  final bool enabled;

  const _ClientMark({required this.client, required this.enabled});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final muted = ShadcnColors.mutedForeground(brightness);
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ShadcnColors.background(brightness),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        _mark(client),
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: client == ProxyClientId.pi
              ? FontWeight.w500
              : FontWeight.w700,
          fontSize: client == ProxyClientId.pi ? 17 : 11.5,
          color: enabled ? null : muted,
        ),
      ),
    );
  }
}

class _ClientNote extends StatelessWidget {
  final String text;

  const _ClientNote({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = ShadcnColors.mutedForeground(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShadcnSpacing.spacing12,
        vertical: ShadcnSpacing.spacing12,
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(color: muted, height: 1.5),
      ),
    );
  }
}

class _ClientOptionRow extends StatelessWidget {
  final String title;
  final String description;
  final Widget? tag;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _ClientOptionRow({
    required this.title,
    required this.description,
    this.tag,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = ShadcnColors.mutedForeground(theme.brightness);
    return InkWell(
      onTap: enabled ? () => onChanged(!value) : null,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ShadcnSpacing.spacing12,
          vertical: ShadcnSpacing.spacing12,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(title, style: theme.textTheme.bodyMedium),
                      ),
                      if (tag != null) ...[
                        const SizedBox(width: ShadcnSpacing.spacing8),
                        tag!,
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: ShadcnSpacing.spacing16),
            ShadSwitch(value: value, onChanged: enabled ? onChanged : null),
          ],
        ),
      ),
    );
  }
}

class _ClientSettingsTabState extends State<ClientSettingsTab> {
  final _expanded = <ProxyClientId>{};

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    return Watch((context) {
      final theme = Theme.of(context);
      final muted = ShadcnColors.mutedForeground(theme.brightness);
      final enabledCount = ProxyClientId.values
          .where((client) => viewModel.clientEnabled[client]!.value)
          .length;
      final allExpanded = _expanded.length == ProxyClientId.values.length;
      return ListView(
        padding: const EdgeInsets.only(
          top: ShadcnSpacing.spacing8,
          bottom: ShadcnSpacing.spacing24,
        ),
        children: [
          _AccessInfoPanel(viewModel: viewModel),
          const SizedBox(height: ShadcnSpacing.spacing24),
          _buildSectionHeader(
            context,
            enabledCount: enabledCount,
            allExpanded: allExpanded,
          ),
          const SizedBox(height: ShadcnSpacing.spacing8),
          for (final client in ProxyClientId.values) ...[
            _ClientCard(
              client: client,
              enabled: viewModel.clientEnabled[client]!.value,
              expanded: _expanded.contains(client),
              onToggleExpanded: () => _toggleExpanded(client),
              onEnabledChanged: (value) => _setEnabled(context, client, value),
              body: _buildClientBody(
                context,
                client,
                enabled: viewModel.clientEnabled[client]!.value,
              ),
            ),
            if (client != ProxyClientId.values.last)
              const SizedBox(height: ShadcnSpacing.spacing8),
          ],
          const SizedBox(height: ShadcnSpacing.spacing16),
          Text(
            '其他 Anthropic 兼容客户端：手动填写上方的 Base URL 与 API Key 即可接入。',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      );
    });
  }

  Widget _buildClientBody(
    BuildContext context,
    ProxyClientId client, {
    required bool enabled,
  }) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final contentRows = _buildClientRows(context, client, enabled: enabled);
    final rows = <Widget>[
      _buildSyncBar(context, client, enabled: enabled),
      ...contentRows,
    ];
    return Material(
      color: _cardColor(brightness),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 1, color: _dividerColor(brightness)),
          LayoutBuilder(
            builder: (context, constraints) {
              final left = constraints.maxWidth >= 620
                  ? 60.0
                  : ShadcnSpacing.spacing16;
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  left,
                  ShadcnSpacing.spacing4,
                  ShadcnSpacing.spacing16,
                  ShadcnSpacing.spacing12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!enabled) ...[
                      Padding(
                        padding: const EdgeInsets.only(
                          top: ShadcnSpacing.spacing8,
                        ),
                        child: _OffNote(client: client),
                      ),
                      const SizedBox(height: ShadcnSpacing.spacing4),
                    ],
                    Opacity(
                      opacity: enabled ? 1 : 0.5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < rows.length; i++) ...[
                            if (i > 0)
                              Container(
                                height: 1,
                                color: _dividerColor(brightness),
                              ),
                            rows[i],
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _buildClientRows(
    BuildContext context,
    ProxyClientId client, {
    required bool enabled,
  }) {
    final theme = Theme.of(context);
    final sharedTag = ShadBadge.secondary(
      child: Text('Claude 共用', style: theme.textTheme.labelSmall),
    );
    switch (client) {
      case ProxyClientId.claudeCode:
        return [
          _ClientOptionRow(
            title: '客户端归属标识',
            description: '在系统提示中附带客户端版本信息，关闭可提升第三方 LLM 网关的 prompt caching 命中率',
            value: widget.viewModel.clientAttribution.value,
            enabled: enabled,
            onChanged: widget.viewModel.toggleClientAttribution,
          ),
          _ClientOptionRow(
            title: '实验性 API 特性',
            description: '在请求中附带 anthropic-beta 请求头及实验性工具字段，第三方网关可能不兼容',
            value: widget.viewModel.experimentalApiFeatures.value,
            enabled: enabled,
            onChanged: widget.viewModel.toggleExperimentalApiFeatures,
          ),
          _ClientOptionRow(
            title: '多代理协作',
            description: '允许 Claude Code 以团队模式创建多个代理协作（实验性功能）',
            value: widget.viewModel.enableAgentTeams.value,
            enabled: enabled,
            onChanged: widget.viewModel.toggleEnableAgentTeams,
          ),
          _ClientOptionRow(
            title: 'AI 提交署名',
            description: '在 git 提交和 PR 描述中自动添加 Claude Code 的 AI 归属信息',
            value: widget.viewModel.aiCommitAttribution.value,
            enabled: enabled,
            onChanged: widget.viewModel.toggleAiCommitAttribution,
          ),
          _ClientOptionRow(
            title: '自动注册 URL Handler',
            description: '允许通过 claude-cli:// 链接启动 Claude Code',
            value: widget.viewModel.deepLinkRegistration.value,
            enabled: enabled,
            onChanged: (value) async {
              final message = await widget.viewModel.toggleDeepLinkRegistration(
                value,
              );
              if (context.mounted && message != null) {
                _showToast(context, message);
              }
            },
          ),
          _ClientOptionRow(
            title: '后台数据收集',
            tag: sharedTag,
            description: '允许反馈收集、错误上报及遥测数据，与 Claude Desktop 联动',
            value: widget.viewModel.backgroundDataCollection.value,
            enabled: enabled,
            onChanged: widget.viewModel.toggleBackgroundDataCollection,
          ),
        ];
      case ProxyClientId.claudeDesktop:
        return [
          const _ClientFactRow(label: '推理 Profile', value: 'Code Proxy'),
          _ClientOptionRow(
            title: 'Auto mode 服务端检查',
            description: '让上游供应商裁决 Auto mode 的高风险操作，仅 Anthropic 格式端点支持',
            value: widget.viewModel.autoModeServerChecks.value,
            enabled: enabled,
            onChanged: widget.viewModel.toggleAutoModeServerChecks,
          ),
          _ClientOptionRow(
            title: '后台数据收集',
            tag: sharedTag,
            description: '允许反馈收集、错误上报及遥测数据，与 Claude Code 联动',
            value: widget.viewModel.backgroundDataCollection.value,
            enabled: enabled,
            onChanged: widget.viewModel.toggleBackgroundDataCollection,
          ),
          const _ClientNote(text: '仅在检测到 Claude Desktop 安装时写入；未安装时静默跳过。'),
        ];
      case ProxyClientId.athena:
        return const [
          _ClientFactRow(label: 'Provider', value: 'Code Proxy'),
          _ClientFactRow(label: '协议', value: 'Anthropic Messages'),
          _ClientFactRow(label: '模型能力', value: '自动启用推理与图像输入'),
          _ClientNote(text: 'Athena 不会自动重载配置，写入后请重启 Athena 以刷新模型列表。'),
        ];
      case ProxyClientId.pi:
        return const [
          _ClientFactRow(label: 'Provider', value: 'code-proxy'),
          _ClientFactRow(label: '协议', value: 'Anthropic Messages'),
          _ClientFactRow(label: '模型能力', value: '自动启用推理与图像输入'),
          _ClientNote(text: '重写 models.json 会丢失手写注释与排版；内容未变化时不会重写。写入后请重启 pi。'),
        ];
      case ProxyClientId.raycastAgent:
        return [
          _ClientActionRow(
            title: 'API Key 需手动粘贴一次',
            description:
                'Raycast Agents 将 Key 存在受保护存储中，本应用不会写入。复制后粘贴到 Raycast 设置即可长期有效。',
            action: ShadButton.outline(
              onPressed: enabled ? () => _copyApiKey(context) : null,
              child: const Text('复制 API Key'),
            ),
          ),
          _ClientNote(
            text: 'Raycast Agents 正在运行并覆盖 harness.json 时，端口变化后需重启它以重新同步。',
          ),
        ];
      case ProxyClientId.zed:
        return [
          const _ClientFactRow(label: 'Provider', value: 'Code Proxy'),
          const _ClientFactRow(label: '协议', value: 'Anthropic Messages'),
          const _ClientFactRow(label: '模型能力', value: '工具调用与图像输入'),
          _ClientActionRow(
            title: 'API Key 需手动粘贴一次',
            description:
                'Zed 将 Key 存在系统钥匙串中，本应用不会写入 settings.json。复制后在 Zed 的 LLM Providers 设置（agent: open settings）中粘贴即可长期有效。',
            action: ShadButton.outline(
              onPressed: enabled ? () => _copyApiKey(context) : null,
              child: const Text('复制 API Key'),
            ),
          ),
          const _ClientNote(
            text: '重写 settings.json 会丢失手写注释与排版；内容未变化时不会重写。写入后 Zed 会重新加载配置。',
          ),
        ];
    }
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required int enabledCount,
    required bool allExpanded,
  }) {
    final theme = Theme.of(context);
    final muted = ShadcnColors.mutedForeground(theme.brightness);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: ShadcnSpacing.spacing12,
      runSpacing: ShadcnSpacing.spacing4,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: ShadcnSpacing.spacing12,
          runSpacing: ShadcnSpacing.spacing4,
          children: [
            Text(
              '客户端',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              '开启后自动写入配置，关闭后不再改动',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: ShadcnSpacing.spacing8,
          children: [
            Text(
              '$enabledCount / ${ProxyClientId.values.length} 已开启',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            ShadButton.ghost(
              height: 28,
              padding: const EdgeInsets.symmetric(
                horizontal: ShadcnSpacing.spacing8,
              ),
              textStyle: theme.textTheme.bodySmall,
              onPressed: _toggleAllExpanded,
              child: Text(allExpanded ? '收起全部' : '展开全部'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSyncBar(
    BuildContext context,
    ProxyClientId client, {
    required bool enabled,
  }) {
    final theme = Theme.of(context);
    final muted = ShadcnColors.mutedForeground(theme.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ShadcnSpacing.spacing12,
        vertical: ShadcnSpacing.spacing8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _syncPath(client),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                fontFamily: 'monospace',
              ),
            ),
          ),
          const SizedBox(width: ShadcnSpacing.spacing8),
          ShadButton.ghost(
            leading: const Icon(LucideIcons.refreshCw, size: 14),
            height: 28,
            padding: const EdgeInsets.symmetric(
              horizontal: ShadcnSpacing.spacing8,
            ),
            textStyle: theme.textTheme.bodySmall,
            onPressed: enabled ? () => _syncClient(context, client) : null,
            child: const Text('立即同步'),
          ),
        ],
      ),
    );
  }

  Future<void> _copyApiKey(BuildContext context) async {
    final token = widget.viewModel.proxyAuthToken.value;
    if (token.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: token));
    if (!context.mounted) return;
    _showToast(context, '已复制 API Key');
  }

  Future<void> _setEnabled(
    BuildContext context,
    ProxyClientId client,
    bool value,
  ) async {
    final message = await widget.viewModel.setClientEnabled(client, value);
    if (!context.mounted) return;
    _showToast(
      context,
      message ?? (value ? '已开启 ${client.label}' : '已停用 ${client.label}'),
    );
  }

  void _showToast(BuildContext context, String message) {
    ShadSonner.of(context).show(ShadToast(description: Text(message)));
  }

  Future<void> _syncClient(BuildContext context, ProxyClientId client) async {
    final message = await widget.viewModel.syncClient(client);
    if (!context.mounted) return;
    _showToast(context, message ?? '已重新同步 ${client.label} 配置');
  }

  void _toggleAllExpanded() {
    setState(() {
      if (_expanded.length == ProxyClientId.values.length) {
        _expanded.clear();
      } else {
        _expanded.addAll(ProxyClientId.values);
      }
    });
  }

  void _toggleExpanded(ProxyClientId client) {
    setState(() {
      if (!_expanded.add(client)) _expanded.remove(client);
    });
  }
}

class _IconAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;

  const _IconAction({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return ShadIconButton.ghost(
      icon: Icon(icon, size: 16),
      width: 28,
      height: 28,
      padding: EdgeInsets.zero,
      onPressed: onPressed,
    );
  }
}

class _OffNote extends StatelessWidget {
  final ProxyClientId client;

  const _OffNote({required this.client});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final muted = ShadcnColors.mutedForeground(brightness);
    return Container(
      padding: const EdgeInsets.all(ShadcnSpacing.spacing12),
      decoration: BoxDecoration(
        color: ShadcnColors.background(brightness),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '${client.label} 接入已关闭。已写入的配置会保留，但不再更新；再次开启后会立即重新同步。',
        style: theme.textTheme.bodySmall?.copyWith(color: muted, height: 1.5),
      ),
    );
  }
}
