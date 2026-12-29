import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/model/default_model_config.dart';
import 'package:code_proxy/service/default_model_config_service.dart';
import 'package:code_proxy/service/proxy_settings_file.dart';
import 'package:code_proxy/util/path_util.dart';
import 'package:code_proxy/util/shared_preference_util.dart';
import 'package:path/path.dart';

/// 管理 Claude Code CLI 的 `~/.claude/settings.json`。
///
/// 模型入口:写入网关模型发现开关,并把四个内置别名的目标模型 env 写成
/// `default_model.yaml` 中的真实模型 ID(不是 2026-09 已退役的哨兵值),
/// 让 CLI 内置别名(opus / sonnet / haiku / fable)解析到代理提供的入口
/// ID。别名 env 与网关模型发现并存,同一份配置适配所有端点。
class ClaudeCodeSettingService {
  /// 内置别名 env 键(2026-09 前用于写入哨兵,现写入真实模型 ID):
  /// - 值=变量名自身(最早形态)或 claude-*-proxy(旧哨兵方案形态)→ 清理,
  ///   随后若 default_model 已加载会被新值覆盖
  /// - 其余值每次同步都以 default_model 为准覆盖
  static const _aliasModelEnvKeys = {
    'ANTHROPIC_DEFAULT_FABLE_MODEL',
    'ANTHROPIC_DEFAULT_HAIKU_MODEL',
    'ANTHROPIC_DEFAULT_OPUS_MODEL',
    'ANTHROPIC_DEFAULT_SONNET_MODEL',
  };

  /// 2026-09 哨兵方案曾写入的哨兵值。哨兵已整体退役,此处为残留清理
  /// 所需的最小字面量集合(仅用于判断清理,不再是任何兼容解译)。
  static const _retiredSentinelValues = {
    'claude-fable-proxy',
    'claude-haiku-proxy',
    'claude-sonnet-proxy',
    'claude-opus-proxy',
  };

  static const _retiredKeys = {'ANTHROPIC_MODEL', 'ANTHROPIC_SMALL_FAST_MODEL'};

  /// 已停用的派生显示名 env:模型发现后由 /v1/models 的 display_name
  /// 承担该职责,历史写入值直接清理(非模型入口,用户不会手工配置)。
  static const _deprecatedDerivedKeys = {
    'ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME',
    'ANTHROPIC_DEFAULT_OPUS_MODEL_NAME',
    'ANTHROPIC_DEFAULT_SONNET_MODEL_NAME',
  };

  /// 网关模型发现开关:CLI 从代理 GET /v1/models 获取模型列表
  /// (id = default_model 真实模型 ID),请求携带发现列表 id,由
  /// ProxyServerModelMapper 映射到端点实际模型。
  static const _gatewayModelDiscoveryEnvKey =
      'CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY';

  static const _disableDeepLinkKey = 'disableDeepLinkRegistration';

  final String _settingsPath;

  final DefaultModelConfig Function() _readModelConfig;

  ClaudeCodeSettingService({
    String? settingsPath,
    DefaultModelConfig Function()? readModelConfig,
  }) : _settingsPath =
           settingsPath ??
           join(
             PathUtil.instance.getHomeDirectory(),
             '.claude',
             'settings.json',
           ),
       _readModelConfig =
           readModelConfig ?? (() => DefaultModelConfigService.instance.config);

  List<String> get managedFilePaths => [_settingsPath];

  Future<bool> readDeepLinkRegistration() =>
      ProxySettingsFile.serialized(() async {
        final settings = await _readJsonObject(File(_settingsPath));
        return settings[_disableDeepLinkKey] != 'disable';
      });

  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
  }) => ProxySettingsFile.serialized(
    () => _updateProxySetting(
      authToken: authToken,
      port: port,
      backgroundDataCollection: backgroundDataCollection,
    ),
  );

  Future<void> _updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
  }) async {
    final instance = SharedPreferenceUtil.instance;
    final resolvedPort = port ?? await instance.getPort();
    final apiTimeout = await instance.getApiTimeout();
    final backgroundDataCollectionEnabled =
        backgroundDataCollection ??
        await instance.getBackgroundDataCollection();
    final experimentalApiFeatures = await instance.getExperimentalApiFeatures();
    final clientAttribution = await instance.getClientAttribution();
    final enableAgentTeams = await instance.getEnableAgentTeams();
    final deepLinkRegistration = await instance.getDeepLinkRegistration();
    final aiCommitAttribution = await instance.getAiCommitAttribution();
    final token = authToken ?? await instance.getOrCreateProxyAuthToken();
    final modelConfig = _tryReadModelConfig();

    final file = File(_settingsPath);
    await file.parent.create(recursive: true);

    final existing = await _readJsonObject(file);

    final rawEnv = existing['env'];
    if (rawEnv != null && rawEnv is! Map) {
      throw FormatException(
        'Cannot update ${file.path}: env must be a JSON object',
      );
    }
    final env = rawEnv == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(rawEnv as Map);
    env['ANTHROPIC_AUTH_TOKEN'] = token;
    env['ANTHROPIC_BASE_URL'] = 'http://127.0.0.1:$resolvedPort';
    // 模型入口统一为模型发现：CLI 读该开关并从代理 GET /v1/models 获取
    // 模型列表，请求携带发现列表 id(default_model 真实模型 ID)。同一份
    // settings.json 适配所有端点,切换端点时无需重写。
    //
    // 代价：代理没有运行时,CLI 模型选择器可能为空或回退内置默认。
    env[_gatewayModelDiscoveryEnvKey] = '1';

    // 清理旧哨兵(值=变量名自身 或 2026-09 哨兵值)与旧派生显示名。
    for (final key in _aliasModelEnvKeys) {
      if (env[key] == key || _retiredSentinelValues.contains(env[key])) {
        env.remove(key);
      }
    }
    for (final key in _deprecatedDerivedKeys) {
      env.remove(key);
    }
    for (final key in _retiredKeys) {
      if (env[key] == key) env.remove(key);
    }
    // 让 CLI 内置别名解析到代理提供的入口 ID。每次同步都以 default_model
    // 为准覆盖;配置未加载时保留现有值,不阻断其它 env 写入。
    if (modelConfig != null) {
      _writeAliasModelEnv(env, modelConfig);
    }
    env['API_TIMEOUT_MS'] = apiTimeout;
    env['CLAUDE_CODE_ATTRIBUTION_HEADER'] = clientAttribution ? 1 : 0;
    env['CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS'] = experimentalApiFeatures
        ? 0
        : 1;
    // CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC 语义特殊：任何非空值
    // （包括 0 和 false）都会禁用非必要流量，只有不设置该变量才允许。
    // 因此开启后台数据收集时删除变量，而不是写入 0。
    if (backgroundDataCollectionEnabled) {
      env.remove('CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC');
    } else {
      env['CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'] = 1;
    }
    env['CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS'] = enableAgentTeams ? 1 : 0;
    existing['env'] = env;

    if (aiCommitAttribution) {
      existing.remove('attribution');
    } else {
      existing['attribution'] = {'commit': '', 'pr': ''};
    }

    // 首次同步不覆盖手动设置。开启时移除顶层禁用项，恢复 CLI 默认行为。
    if (deepLinkRegistration != null) {
      if (deepLinkRegistration) {
        existing.remove(_disableDeepLinkKey);
      } else {
        existing[_disableDeepLinkKey] = 'disable';
      }
    }

    final json = JsonEncoder.withIndent('  ').convert(existing);
    await ProxySettingsFile.write(file, utf8.encode(json));
  }

  /// 读取 default_model 配置;未加载或读取失败时返回 null。
  DefaultModelConfig? _tryReadModelConfig() {
    try {
      return _readModelConfig();
    } catch (_) {
      return null;
    }
  }

  /// 将四个内置别名 env 写成 default_model 的真实模型 ID;空值删除。
  static void _writeAliasModelEnv(
    Map<String, dynamic> env,
    DefaultModelConfig config,
  ) {
    final aliasModels = {
      'ANTHROPIC_DEFAULT_FABLE_MODEL': config.fableModel,
      'ANTHROPIC_DEFAULT_HAIKU_MODEL': config.haikuModel,
      'ANTHROPIC_DEFAULT_OPUS_MODEL': config.opusModel,
      'ANTHROPIC_DEFAULT_SONNET_MODEL': config.sonnetModel,
    };
    for (final MapEntry(key: key, value: modelId) in aliasModels.entries) {
      if (modelId.isEmpty) {
        env.remove(key);
      } else {
        env[key] = modelId;
      }
    }
  }

  static Future<Map<String, dynamic>> _readJsonObject(File file) async {
    if (!await file.exists()) return <String, dynamic>{};

    final content = await file.readAsString();
    if (content.trim().isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map) {
        throw const FormatException('root value must be a JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      throw FormatException(
        'Cannot update ${file.path}: existing JSON is invalid ($error)',
      );
    }
  }
}
