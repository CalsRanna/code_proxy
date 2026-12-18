import 'package:code_proxy/theme/shadcn_colors.dart';
import 'package:code_proxy/theme/shadcn_spacing.dart';
import 'package:code_proxy/util/auth_token_util.dart';
import 'package:code_proxy/view_model/setting_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:signals/signals_flutter.dart';

class LocalAccessKeyDialog extends StatefulWidget {
  const LocalAccessKeyDialog({super.key, required this.viewModel});

  final SettingViewModel viewModel;

  @override
  State<LocalAccessKeyDialog> createState() => _LocalAccessKeyDialogState();
}

class _LocalAccessKeyDialogState extends State<LocalAccessKeyDialog> {
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    widget.viewModel.loadProxyAccessInfo();
  }

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ShadSonner.of(context).show(ShadToast(description: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Watch((context) {
      final theme = Theme.of(context);
      final brightness = theme.brightness;
      final muted = ShadcnColors.mutedForeground(brightness);
      final cardColor = brightness == Brightness.light
          ? ShadcnColors.zinc100
          : ShadcnColors.zinc900;
      final token = widget.viewModel.proxyAuthToken.value;
      final port = widget.viewModel.proxyPort.value;
      final baseUrl = 'http://127.0.0.1:$port';
      final display = _revealed ? token : maskAuthToken(token);

      return ShadDialog(
        title: const Text('本地访问 Key'),
        description: const Text('本机代理的访问令牌，已接入的客户端共用同一个。重启不会变化。'),
        actions: [
          ShadButton.outline(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          ShadButton(
            onPressed: token.isEmpty ? null : () => _copy(token, '已复制本地访问 Key'),
            child: const Text('复制 Key'),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: ShadcnSpacing.spacing12,
                vertical: ShadcnSpacing.spacing8,
              ),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      display.isEmpty ? '加载中…' : display,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  ShadIconButton.ghost(
                    icon: Icon(
                      _revealed ? LucideIcons.eyeClosed : LucideIcons.eye,
                      size: 16,
                    ),
                    onPressed: () => setState(() => _revealed = !_revealed),
                  ),
                  ShadIconButton.ghost(
                    icon: const Icon(LucideIcons.copy, size: 16),
                    onPressed: token.isEmpty
                        ? null
                        : () => _copy(token, '已复制本地访问 Key'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: ShadcnSpacing.spacing16),
            _buildValueRow(
              label: 'Base URL',
              value: baseUrl,
              muted: muted,
              onCopy: () => _copy(baseUrl, '已复制 Base URL'),
            ),
            const SizedBox(height: ShadcnSpacing.spacing8),
            Text(
              '客户端接入',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: ShadcnSpacing.spacing4),
            _buildClientRow(
              title: 'Claude Code',
              subtitle: '代理启动时自动写入 ~/.claude/settings.json',
              muted: muted,
            ),
            _buildClientRow(
              title: 'Claude Desktop',
              subtitle: '代理启动时自动写入 Code Proxy Profile',
              muted: muted,
            ),
            _buildClientRow(
              title: 'Athena',
              subtitle: '检测到 ~/.athena 后自动写入 code-proxy.yaml',
              muted: muted,
            ),
            _buildClientRow(
              title: 'pi',
              subtitle: '检测到 ~/.pi/agent 后自动写入 models.json',
              muted: muted,
            ),
            _buildClientRow(
              title: 'Raycast Agent',
              subtitle: 'Base URL 自动同步；API Key 需在 Raycast 设置里粘贴一次',
              muted: muted,
              action: ShadButton.outline(
                onPressed: token.isEmpty
                    ? null
                    : () => _copy(token, '已复制本地访问 Key'),
                child: const Text('复制 Key'),
              ),
            ),
            _buildClientRow(
              title: '其他 Anthropic 兼容客户端',
              subtitle: '手动填写上方的 Base URL 与本地访问 Key',
              muted: muted,
            ),
          ],
        ),
      );
    });
  }

  Widget _buildValueRow({
    required String label,
    required String value,
    required Color muted,
    required VoidCallback onCopy,
  }) {
    return Row(
      spacing: ShadcnSpacing.spacing12,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: muted),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          ),
        ),
        ShadIconButton.ghost(
          icon: const Icon(LucideIcons.copy, size: 16),
          onPressed: onCopy,
        ),
      ],
    );
  }

  Widget _buildClientRow({
    required String title,
    required String subtitle,
    required Color muted,
    Widget? action,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ShadcnSpacing.spacing8),
      child: Row(
        spacing: ShadcnSpacing.spacing12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }
}
