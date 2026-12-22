import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/model/default_model_config.dart';
import 'package:code_proxy/model/model_pricing_entity.dart';
import 'package:code_proxy/service/default_model_config_service.dart';
import 'package:code_proxy/service/model_pricing_service.dart';
import 'package:code_proxy/service/proxy_settings_file.dart';
import 'package:code_proxy/util/model_display_name_util.dart';
import 'package:code_proxy/util/path_util.dart';
import 'package:path/path.dart' as p;

/// 管理 pi (pi-coding-agent) 的模型配置 `~/.pi/agent/models.json`。
///
/// pi 只读取单个 models.json，没有 include 机制，且对该文件做严格 schema
/// 校验（出现未定义字段会让整份文件失效，一个 provider 都不加载），因此
/// 本服务只替换 `providers["code-proxy"]`，`$schema` 与用户添加的其它
/// provider 原样保留，并且只写 models.json 文档中定义的字段。
class PiSettingService {
  static const providerId = 'code-proxy';

  static const providerName = 'Code Proxy';
  static const _schemaUrl = 'https://pi.dev/schemas/models.schema.json';

  /// pi 把 `maxTokens` 原样作为 `max_tokens` 发给上游，超过模型输出上限
  /// 会被直接拒绝。入口模型名由端点族映射决定，取对所有 Claude 模型都
  /// 安全的保守值，而不是猜某个具体模型的上限。
  static const _maxOutputTokens = 32000;

  final String _rootDirectory;

  final DefaultModelConfig Function() _readModelConfig;
  final ModelPricingEntity? Function(String) _getPricing;
  PiSettingService({
    String? rootDirectory,
    DefaultModelConfig Function()? readModelConfig,
    ModelPricingEntity? Function(String)? getPricing,
  }) : _rootDirectory =
           rootDirectory ??
           p.join(PathUtil.instance.getHomeDirectory(), '.pi', 'agent'),
       _readModelConfig =
           readModelConfig ?? (() => DefaultModelConfigService.instance.config),
       _getPricing = getPricing ?? ModelPricingService.instance.getPricing;

  String get settingsPath => p.join(_rootDirectory, 'models.json');

  Future<void> updateProxySetting({
    required String authToken,
    required int port,
  }) => ProxySettingsFile.serialized(
    () => _update(authToken: authToken, port: port),
  );

  Map<String, dynamic> _buildModel(String modelId) {
    final contextWindow = _getPricing(modelId)?.contextWindow;
    return {
      // 必须精确等于 mapper 的入口 ID（default_model 的真实模型 ID），
      // 否则代理不映射，模型名原样透传给端点。
      'id': modelId,
      'name': modelDisplayName(modelId),
      'reasoning': true,
      'input': const ['text', 'image'],
      // 上下文未知时省略，pi 用自己的默认值；入口模型名不在 pi 目录里，
      // 写 0 没有意义。实际窗口仍由映射后的上游模型决定。
      if (contextWindow != null) 'contextWindow': contextWindow,
      'maxTokens': _maxOutputTokens,
    };
  }

  Map<String, dynamic> _buildProvider({
    required String authToken,
    required int port,
  }) {
    final config = _readModelConfig();
    return {
      'name': providerName,
      // pi 的 Anthropic 客户端自己拼接 /v1/messages，baseUrl 不能带 /v1。
      'baseUrl': 'http://127.0.0.1:$port',
      'api': 'anthropic-messages',
      // apiKey 默认以 x-api-key 发送（authHeader 默认 false），与本地代理
      // 的令牌校验一致，不需要额外配置。
      'apiKey': authToken,
      'models': [
        for (final (_, modelId) in config.familyEntries) _buildModel(modelId),
      ],
    };
  }

  Future<void> _update({required String authToken, required int port}) async {
    // 未安装 pi 时静默跳过，检测方式与 Claude Desktop 一致。
    if (!await Directory(_rootDirectory).exists()) return;

    final file = File(settingsPath);
    final settings = await _readJsonObject(file);
    final rawProviders = settings['providers'];
    if (rawProviders != null && rawProviders is! Map) {
      throw const FormatException('Pi providers must be a JSON object');
    }
    final providers = rawProviders == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(rawProviders as Map);

    final provider = _buildProvider(authToken: authToken, port: port);
    // 内容未变化时不重写：models.json 是用户手写文件，可能含注释与自定义
    // 排版，无谓的写入会把它们整体抹掉。
    if (jsonEncode(providers[providerId]) == jsonEncode(provider)) return;

    providers[providerId] = provider;
    settings['providers'] = providers;
    settings.putIfAbsent(r'$schema', () => _schemaUrl);
    await ProxySettingsFile.write(
      file,
      utf8.encode(JsonEncoder.withIndent('  ').convert(settings)),
    );
  }

  static Future<Map<String, dynamic>> _readJsonObject(File file) async {
    if (!await file.exists()) return <String, dynamic>{};

    final content = await file.readAsString();
    if (content.trim().isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(_stripJsonComments(content));
      if (decoded is! Map) {
        throw const FormatException('root value must be a JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      throw FormatException(
        'Cannot update ${file.path}: existing models.json is invalid ($error)',
      );
    }
  }

  /// pi 读取 models.json 时会剥掉 `//` 行注释与尾逗号，这里做同样处理，
  /// 否则用户带注释的文件会被误判为损坏而无法同步。
  static String _stripJsonComments(String input) => input
      .replaceAllMapped(
        RegExp(r'"(?:\\.|[^"\\])*"|//[^\n]*'),
        (match) => match[0]!.startsWith('"') ? match[0]! : '',
      )
      .replaceAllMapped(
        RegExp(r'"(?:\\.|[^"\\])*"|,(\s*[}\]])'),
        (match) => match[1] ?? (match[0]!.startsWith('"') ? match[0]! : ''),
      );
}
