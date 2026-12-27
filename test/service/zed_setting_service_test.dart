import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/model/default_model_config.dart';
import 'package:code_proxy/model/model_pricing_entity.dart';
import 'package:code_proxy/service/zed_setting_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory root;
  late ZedSettingService service;
  late DefaultModelConfig config;
  late File file;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('zed-settings-test-');
    root = Directory(p.join(temp.path, '.config', 'zed'));
    await root.create(recursive: true);
    config = DefaultModelConfig.defaultConfig;
    service = ZedSettingService(
      rootDirectory: root.path,
      readModelConfig: () => config,
      getPricing: (id) => id == config.sonnetModel
          ? ModelPricingEntity(
              modelId: id,
              provider: 'anthropic',
              inputPrice: 3,
              outputPrice: 15,
              contextWindow: 180000,
            )
          : null,
    );
    file = File(service.settingsPath);
  });
  tearDown(() => temp.delete(recursive: true));

  Future<void> update({int port = 9001}) =>
      service.updateProxySetting(port: port);
  Future<Map<String, dynamic>> read() async =>
      jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  Future<void> seed(String content) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  Map<String, dynamic> provider(Map<String, dynamic> settings) =>
      ((settings['language_models'] as Map)['anthropic_compatible']
              as Map)[ZedSettingService.providerId]
          as Map<String, dynamic>;

  test('missing zed directory is skipped without reading models', () async {
    await root.delete(recursive: true);
    service = ZedSettingService(
      rootDirectory: root.path,
      readModelConfig: () => throw StateError('must not read models'),
    );
    await update();
    expect(await root.exists(), isFalse);
  });

  test(
    'creates anthropic compatible provider with entry models and no api key',
    () async {
      await update();
      final raw = await read();
      final entry = provider(raw);
      // Zed 的 Anthropic 客户端自己拼 /v1/messages，api_url 不能带 /v1。
      expect(entry['api_url'], 'http://127.0.0.1:9001');
      final models = entry['available_models'] as List;
      expect(
        models.map((m) => m['name']),
        config.familyEntries.map((e) => e.$2),
      );
      expect(models.map((m) => m['display_name']), [
        'Claude Fable 5.1',
        'Claude Opus 4.5',
        'Claude Sonnet 4.5',
        'Claude Haiku 4.5',
      ]);
      // 已配置上下文窗口取 models.dev，未知时用保守默认值。
      expect(models[0]['max_tokens'], 200000);
      expect(models[2]['max_tokens'], 180000);
      expect(models.every((m) => m['max_output_tokens'] == 32000), isTrue);
      expect(models.every((m) => m['capabilities']['tools'] == true), isTrue);
      expect(models.every((m) => m['capabilities']['images'] == true), isTrue);
      expect(
        models.every((m) => m['capabilities']['prompt_caching'] == false),
        isTrue,
      );
      final content = await file.readAsString();
      expect(content, isNot(contains('apiKey')));
      expect(content, isNot(contains('cp-')));
      if (!Platform.isWindows) expect((await file.stat()).mode & 0x1ff, 0x180);
    },
  );

  test('restarts update port without duplicating provider', () async {
    await update();
    await update(port: 9200);
    final raw = await read();
    expect(provider(raw)['api_url'], 'http://127.0.0.1:9200');
    expect(
      ((raw['language_models'] as Map)['anthropic_compatible'] as Map).keys,
      [ZedSettingService.providerId],
    );
    expect(provider(raw)['available_models'] as List, hasLength(4));
  });

  test(
    'preserves other settings, providers and language_models keys',
    () async {
      await seed(
        jsonEncode({
          'theme': 'One Dark',
          'agent': {
            'default_model': {'provider': 'anthropic', 'model': 'claude-x'},
          },
          'language_models': {
            'anthropic': {'api_url': 'https://api.anthropic.com'},
            'anthropic_compatible': {
              'Other Provider': {'api_url': 'https://other.example.com'},
              ZedSettingService.providerId: {'api_url': 'http://127.0.0.1:1'},
            },
          },
        }),
      );
      await update();
      final raw = await read();
      expect(raw['theme'], 'One Dark');
      expect(raw['agent'], {
        'default_model': {'provider': 'anthropic', 'model': 'claude-x'},
      });
      final languageModels = raw['language_models'] as Map;
      expect(languageModels['anthropic'], {
        'api_url': 'https://api.anthropic.com',
      });
      final compatible = languageModels['anthropic_compatible'] as Map;
      expect(compatible['Other Provider'], {
        'api_url': 'https://other.example.com',
      });
      expect(provider(raw)['api_url'], 'http://127.0.0.1:9001');
    },
  );

  test('accepts JSONC comments and trailing commas', () async {
    await seed('''
{
  // 行注释
  "theme": "One Dark", // 尾注释
  /* 块注释，含 // 与逗号 */
  "url_like": "https://example.com/a//b",
  "language_models": {
    "anthropic_compatible": {
      "Other Provider": {
        "api_url": "https://other.example.com", // 注释
      },
    },
  },
}
''');
    await update();
    final raw = await read();
    expect(raw['theme'], 'One Dark');
    expect(raw['url_like'], 'https://example.com/a//b');
    expect(provider(raw)['api_url'], 'http://127.0.0.1:9001');
  });

  test('unchanged content does not rewrite a commented file', () async {
    await update();
    final content =
        '''
{
  // 用户手写的注释：端口与模型未变化时不应被抹掉
  "language_models": {
    "anthropic_compatible": {
      "Code Proxy": ${jsonEncode(provider(await read()))},
    },
  },
}
''';
    await seed(content);
    await update();
    expect(await file.readAsString(), content);
    await update(port: 9100);
    // 端口变化后才重写，注释随整份文件重写而丢失（README 已注明）。
    expect(await file.readAsString(), isNot(contains('用户手写的注释')));
    expect(provider(await read())['api_url'], 'http://127.0.0.1:9100');
  });

  test('omits empty legacy family and follows default model changes', () async {
    await update();
    config = DefaultModelConfig(
      haikuModel: config.haikuModel,
      sonnetModel: config.sonnetModel,
      opusModel: config.opusModel,
    );
    await update();
    var models = provider(await read())['available_models'] as List;
    expect(models, hasLength(3));
    expect(models.map((m) => m['name']), isNot(contains('claude-fable-5-1')));

    config = DefaultModelConfig(
      haikuModel: config.haikuModel,
      sonnetModel: 'claude-sonnet-9-9',
      opusModel: config.opusModel,
    );
    await update();
    models = provider(await read())['available_models'] as List;
    expect(models.map((m) => m['name']), contains('claude-sonnet-9-9'));
  });

  test(
    'invalid JSONC or provider structure preserves original bytes',
    () async {
      for (final content in [
        '{"language_models": [',
        '[]',
        '{"language_models": []}',
        '{"language_models": {"anthropic_compatible": []}}',
      ]) {
        await seed(content);
        await expectLater(update(), throwsA(isA<FormatException>()));
        expect(await file.readAsString(), content);
      }
      // 失败的操作必须释放串行队列。
      await seed('{}');
      await update();
      expect(provider(await read())['api_url'], 'http://127.0.0.1:9001');
    },
  );

  test('empty existing settings file is treated as an empty object', () async {
    await seed('  \n');
    await update();
    expect(provider(await read())['api_url'], 'http://127.0.0.1:9001');
  });

  test('concurrent updates commit complete configurations in order', () async {
    await Future.wait(List.generate(5, (i) => update(port: 9000 + i)));
    final raw = await read();
    expect(provider(raw)['api_url'], 'http://127.0.0.1:9004');
    expect(provider(raw)['available_models'] as List, hasLength(4));
  });
}
