import 'package:code_proxy/theme/shadcn_spacing.dart';
import 'package:code_proxy/util/format_number_util.dart';
import 'package:code_proxy/view_model/setting_view_model.dart';
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:signals/signals_flutter.dart';

import 'setting_dialogs.dart';

class ProxySettingsTab extends StatelessWidget {
  final SettingViewModel viewModel;

  const ProxySettingsTab({super.key, required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final dialogs = SettingDialogs(viewModel);
    var defaultModelMappingTile = Watch((context) {
      return ListTile(
        title: const Text('默认模型'),
        subtitle: const Text('端点没有配置模型时使用的默认模型'),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => dialogs.editDefaultModelMapping(context),
      );
    });
    var apiTimeoutTile = Watch((context) {
      return ListTile(
        title: const Text('API 超时时间'),
        subtitle: Text(
          '${formatWithThousandsSeparator(viewModel.apiTimeout.value)} 毫秒',
        ),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => dialogs.editApiTimeout(context),
      );
    });
    var circuitBreakerThresholdTile = Watch((context) {
      return ListTile(
        title: const Text('端点熔断阈值'),
        subtitle: Text(
          '连续失败 ${viewModel.circuitBreakerFailureThreshold.value} 次后禁用端点并故障转移',
        ),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => dialogs.editCircuitBreakerFailureThreshold(context),
      );
    });
    var circuitBreakerRecoveryTile = Watch((context) {
      return ListTile(
        title: const Text('端点恢复超时'),
        subtitle: Text(
          '端点被禁用 ${formatWithThousandsSeparator(viewModel.circuitBreakerRecoveryTimeout.value)} 秒后尝试探测恢复',
        ),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => dialogs.editCircuitBreakerRecoveryTimeout(context),
      );
    });
    return ListView(
      padding: const EdgeInsets.only(top: ShadcnSpacing.spacing8),
      children: [
        defaultModelMappingTile,
        apiTimeoutTile,
        circuitBreakerThresholdTile,
        circuitBreakerRecoveryTile,
      ],
    );
  }
}
