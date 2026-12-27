import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/model/default_model_config.dart';
import 'package:code_proxy/model/model_pricing_entity.dart';
import 'package:code_proxy/service/default_model_config_service.dart';
import 'package:code_proxy/service/model_pricing_service.dart';
import 'package:code_proxy/service/proxy_settings_file.dart';
import 'package:code_proxy/util/jsonc_util.dart';
import 'package:code_proxy/util/model_display_name_util.dart';
import 'package:code_proxy/util/path_util.dart';
import 'package:path/path.dart' as p;

/// 管理 Zed 编辑器的自定义 Anthropic 兼容 Provider 配置
/// `~/.config/zed/settings.json`（Windows 为 `%APPDATA%\Zed\settings.json`）。
///
/// 只替换 `language_models.anthropic_compatible["Code Proxy"]`，其余设置与
/// 用户添加的其它 Provider 原样保留。Zed 不允许把 API Key 写进 settings.json，
/// 也禁止 custom_headers 覆盖它自己管理的 `X-Api-Key`，因此令牌不在此写入，
/// 由用户在 Zed 的 LLM Providers 设置里粘贴一次（或设置 `CODE_PROXY_API_KEY`）。
class ZedSettingService {
  /// provider 名称同时是 `agent.default_model.provider` 的引用名；
  /// 对应环境变量为 `CODE_PROXY_API_KEY`。
  static const providerId = 'Code Proxy';

  /// 与 pi 集成相同的保守输出上限，避免超过映射后上游模型的输出限制。
  static const _maxOutputTokens = 32000;

  /// Zed 的 `max_tokens` 是上下文窗口且为必填项；价格数据未知时用 Claude
  /// 系列常见窗口兜底，实际窗口仍由映射后的上游模型决定。
  static const _defaultContextWindow = 200000;

  final String _rootDirectory;

  final DefaultModelConfig Function() _readModelConfig;
  final ModelPricingEntity? Function(String) _getPricing;
  ZedSettingService({
    String? rootDirectory,
    DefaultModelConfig Function()? readModelConfig,
    ModelPricingEntity? Function(String)? getPricing,
  }) : _rootDirectory = rootDirectory ?? _defaultRootDirectory(),
       _readModelConfig =
           readModelConfig ?? (() => DefaultModelConfigService.instance.config),
       _getPricing = getPricing ?? ModelPricingService.instance.getPricing;

  String get settingsPath => p.join(_rootDirectory, 'settings.json');

  Future<void> updateProxySetting({required int port}) =>
      ProxySettingsFile.serialized(() => _update(port: port));

  Map<String, dynamic> _buildModel(String modelId) {
    final contextWindow = _getPricing(modelId)?.contextWindow;
    return {
      // 必须精确等于 mapper 的入口 ID（default_model 的真实模型 ID），
      // 否则代理不映射，模型名原样透传给端点。
      'name': modelId,
      'display_name': modelDisplayName(modelId),
      'max_tokens': contextWindow ?? _defaultContextWindow,
      'max_output_tokens': _maxOutputTokens,
      'capabilities': {
        'tools': true,
        'images': true,
        // 不主动发送 cache_control 断点，交由上游端点自行处理。
        'prompt_caching': false,
      },
    };
  }

  Map<String, dynamic> _buildProvider({required int port}) {
    final config = _readModelConfig();
    return {
      // Zed 的 Anthropic 客户端自行拼接 /v1/messages，api_url 不能带 /v1。
      'api_url': 'http://127.0.0.1:$port',
      'available_models': [
        for (final (_, modelId) in config.familyEntries) _buildModel(modelId),
      ],
    };
  }

  Future<void> _update({required int port}) async {
    // 未安装 Zed 时静默跳过，检测方式与 Claude Desktop / pi 一致。
    if (!await Directory(_rootDirectory).exists()) return;

    final file = File(settingsPath);
    final settings = await _readJsonObject(file);
    final languageModels = _readChildMap(settings, 'language_models');
    final compatible = _readChildMap(languageModels, 'anthropic_compatible');

    final provider = _buildProvider(port: port);
    // 内容未变化时不重写：settings.json 是用户手写文件，可能含注释与自定义
    // 排版，无谓的写入会把它们整体抹掉。
    if (jsonEncode(compatible[providerId]) == jsonEncode(provider)) return;

    compatible[providerId] = provider;
    languageModels['anthropic_compatible'] = compatible;
    settings['language_models'] = languageModels;
    await ProxySettingsFile.write(
      file,
      utf8.encode(JsonEncoder.withIndent('  ').convert(settings)),
    );
  }

  static Map<String, dynamic> _readChildMap(
    Map<String, dynamic> parent,
    String key,
  ) {
    final raw = parent[key];
    if (raw == null) return <String, dynamic>{};
    if (raw is! Map) {
      throw FormatException('Zed $key must be a JSON object');
    }
    return Map<String, dynamic>.from(raw);
  }

  static Future<Map<String, dynamic>> _readJsonObject(File file) async {
    if (!await file.exists()) return <String, dynamic>{};

    final content = await file.readAsString();
    if (content.trim().isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(stripJsoncComments(content));
      if (decoded is! Map) {
        throw const FormatException('root value must be a JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      throw FormatException(
        'Cannot update ${file.path}: existing settings.json is invalid ($error)',
      );
    }
  }

  static String _defaultRootDirectory() {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return p.join(appData, 'Zed');
      }
      return p.join(
        PathUtil.instance.getHomeDirectory(),
        'AppData',
        'Roaming',
        'Zed',
      );
    }
    final xdgConfigHome = Platform.environment['XDG_CONFIG_HOME'];
    if (xdgConfigHome != null && xdgConfigHome.isNotEmpty) {
      return p.join(xdgConfigHome, 'zed');
    }
    return p.join(PathUtil.instance.getHomeDirectory(), '.config', 'zed');
  }
}
