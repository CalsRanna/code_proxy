import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/model/default_model_config.dart';
import 'package:code_proxy/model/model_pricing_entity.dart';
import 'package:code_proxy/service/pi_setting_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory root;
  late PiSettingService service;
  late DefaultModelConfig config;
  late File file;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('pi-settings-test-');
    root = Directory(p.join(temp.path, '.pi', 'agent'));
    await root.create(recursive: true);
    config = DefaultModelConfig.defaultConfig;
    service = PiSettingService(
      rootDirectory: root.path,
      readModelConfig: () => config,
      getPricing: (id) => id == config.sonnetModel
          ? ModelPricingEntity(
              modelId: id,
              provider: 'anthropic',
              inputPrice: 3,
              outputPrice: 15,
              contextWindow: 200000,
            )
          : null,
    );
    file = File(service.settingsPath);
  });
  tearDown(() => temp.delete(recursive: true));

  Future<void> update({String token = 'cp-test', int port = 9001}) =>
      service.updateProxySetting(authToken: token, port: port);
  Future<Map<String, dynamic>> read() async =>
      jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  Future<void> seed(String content) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  Map<String, dynamic> provider(Map<String, dynamic> settings) =>
      (settings['providers']
              as Map<String, dynamic>)[PiSettingService.providerId]
          as Map<String, dynamic>;

  test(
    'missing pi agent directory is skipped without reading models',
    () async {
      await root.delete(recursive: true);
      service = PiSettingService(
        rootDirectory: root.path,
        readModelConfig: () => throw StateError('must not read models'),
      );
      await update();
      expect(await root.exists(), isFalse);
    },
  );

  test(
    'creates messages provider with actual credentials and entry models',
    () async {
      await update();
      final raw = await read();
      expect(raw[r'$schema'], 'https://pi.dev/schemas/models.schema.json');
      final entry = provider(raw);
      expect(entry['name'], 'Code Proxy');
      // pi 的 Anthropic 客户端自己拼 /v1/messages，baseUrl 不能带 /v1。
      expect(entry['baseUrl'], 'http://127.0.0.1:9001');
      expect(entry['api'], 'anthropic-messages');
      expect(entry['apiKey'], 'cp-test');
      expect(entry.containsKey('authHeader'), isFalse);
      final models = entry['models'] as List;
      expect(models.map((m) => m['id']), config.familyEntries.map((e) => e.$2));
      expect(models.map((m) => m['name']), [
        'Claude Fable 5.1',
        'Claude Opus 4.5',
        'Claude Sonnet 4.5',
        'Claude Haiku 4.5',
      ]);
      // 未知上下文省略键，已知则写入 models.dev 的 limit.context。
      expect(models[0].containsKey('contextWindow'), isFalse);
      expect(models[2]['contextWindow'], 200000);
      expect(models.every((m) => m['reasoning'] == true), isTrue);
      expect(models.every((m) => m['maxTokens'] == 32000), isTrue);
      if (!Platform.isWindows) expect((await file.stat()).mode & 0x1ff, 0x180);
    },
  );

  test('restarts update port and token without duplicating provider', () async {
    await update();
    await update(token: 'cp-new', port: 9200);
    final raw = await read();
    expect(provider(raw)['apiKey'], 'cp-new');
    expect(provider(raw)['baseUrl'], 'http://127.0.0.1:9200');
    expect((raw['providers'] as Map).keys, [PiSettingService.providerId]);
    expect((provider(raw)['models'] as List), hasLength(4));
  });

  test('preserves other providers, unknown fields and the schema', () async {
    await seed(
      jsonEncode({
        r'$schema': 'custom-schema',
        'providers': {
          'anthropic': {'baseUrl': 'https://proxy.example.com/v1'},
          'yescode': {
            'baseUrl': 'https://co.yes.vg/v1',
            'api': 'openai-responses',
            'apiKey': 'key',
          },
          PiSettingService.providerId: {'baseUrl': 'http://127.0.0.1:1'},
        },
      }),
    );
    await update();
    final raw = await read();
    expect(raw[r'$schema'], 'custom-schema');
    final providers = raw['providers'] as Map;
    expect(providers['anthropic'], {'baseUrl': 'https://proxy.example.com/v1'});
    expect(providers['yescode'], {
      'baseUrl': 'https://co.yes.vg/v1',
      'api': 'openai-responses',
      'apiKey': 'key',
    });
    expect(provider(raw)['apiKey'], 'cp-test');
  });

  test('unchanged credentials do not rewrite a commented file', () async {
    await update();
    final content =
        '''
{
  // 用户手写的注释：端口与令牌未变化时不应被抹掉
  "providers": {
    "code-proxy": ${jsonEncode(provider(await read()))},
  },
}
''';
    await seed(content);
    await update();
    expect(await file.readAsString(), content);
    await update(port: 9100);
    // 端口变化后才重写，注释随整份文件重写而丢失（README 已注明）。
    expect(await file.readAsString(), isNot(contains('用户手写的注释')));
    expect(provider(await read())['baseUrl'], 'http://127.0.0.1:9100');
  });

  test(
    'empty legacy family is omitted and stale managed model is removed',
    () async {
      await update();
      config = DefaultModelConfig(
        haikuModel: config.haikuModel,
        sonnetModel: config.sonnetModel,
        opusModel: config.opusModel,
      );
      await update();
      final models = provider(await read())['models'] as List;
      expect(models, hasLength(3));
      expect(models.map((m) => m['id']), isNot(contains('claude-fable-5-1')));
    },
  );

  test('invalid JSON or provider structure preserves original bytes', () async {
    for (final content in ['{"providers": [', '[]', '{"providers": []}']) {
      await seed(content);
      await expectLater(update(), throwsA(isA<FormatException>()));
      expect(await file.readAsString(), content);
    }
    // 失败的操作必须释放串行队列。
    await seed('{}');
    await update();
    expect(provider(await read())['apiKey'], 'cp-test');
  });

  test('concurrent updates commit complete configurations in order', () async {
    await Future.wait(
      List.generate(5, (i) => update(token: 'cp-$i', port: 9000 + i)),
    );
    final raw = await read();
    expect(provider(raw)['apiKey'], 'cp-4');
    expect(provider(raw)['baseUrl'], 'http://127.0.0.1:9004');
    expect(provider(raw)['models'], hasLength(4));
  });
}
