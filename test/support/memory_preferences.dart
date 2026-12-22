import 'package:code_proxy/model/proxy_client.dart';
import 'package:code_proxy/util/shared_preference_util.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryPreferences extends Fake implements SharedPreferenceUtil {
  int port = 9000;
  int timeout = 600000;
  int threshold = 5;
  int recoveryMs = 60000;
  int auditDays = 14;
  final Map<ProxyClientId, bool> clientEnabled = {};
  bool backgroundDataCollection = false;
  bool clientAttribution = true;
  bool experimentalApiFeatures = false;
  bool enableAgentTeams = false;
  bool? deepLinkRegistration;
  bool aiCommitAttribution = true;
  bool autoModeServerChecks = true;
  @override
  Future<bool> getAiCommitAttribution() async => aiCommitAttribution;
  @override
  Future<int> getApiTimeout() async => timeout;

  @override
  Future<int> getAuditRetainDays() async => auditDays;
  @override
  Future<bool> getAutoModeServerChecks() async => autoModeServerChecks;

  @override
  Future<bool> getBackgroundDataCollection() async => backgroundDataCollection;
  @override
  Future<int> getCircuitBreakerFailureThreshold() async => threshold;

  @override
  Future<int> getCircuitBreakerRecoveryTimeout() async => recoveryMs;
  @override
  Future<bool> getClientAttribution() async => clientAttribution;

  @override
  Future<bool?> getDeepLinkRegistration() async => deepLinkRegistration;
  @override
  Future<bool> getEnableAgentTeams() async => enableAgentTeams;

  @override
  Future<bool> getExperimentalApiFeatures() async => experimentalApiFeatures;

  @override
  Future<String> getOrCreateProxyAuthToken() async => 'local-test-token';
  @override
  Future<int> getPort() async => port;

  @override
  Future<bool> getProxyClientEnabled(ProxyClientId client) async =>
      clientEnabled[client] ?? true;
  @override
  Future<void> setAiCommitAttribution(bool value) async {
    aiCommitAttribution = value;
  }

  @override
  Future<void> setApiTimeout(int value) async {
    timeout = value;
  }

  @override
  Future<void> setAuditRetainDays(int value) async {
    auditDays = value;
  }

  @override
  Future<void> setAutoModeServerChecks(bool value) async {
    autoModeServerChecks = value;
  }

  @override
  Future<void> setBackgroundDataCollection(bool value) async {
    backgroundDataCollection = value;
  }

  @override
  Future<void> setCircuitBreakerFailureThreshold(int value) async {
    threshold = value;
  }

  @override
  Future<void> setCircuitBreakerRecoveryTimeout(int value) async {
    recoveryMs = value;
  }

  @override
  Future<void> setClientAttribution(bool value) async {
    clientAttribution = value;
  }

  @override
  Future<void> setDeepLinkRegistration(bool value) async {
    deepLinkRegistration = value;
  }

  @override
  Future<void> setEnableAgentTeams(bool value) async {
    enableAgentTeams = value;
  }

  @override
  Future<void> setExperimentalApiFeatures(bool value) async {
    experimentalApiFeatures = value;
  }

  @override
  Future<void> setPort(int value) async {
    port = value;
  }

  @override
  Future<void> setProxyClientEnabled(ProxyClientId client, bool value) async {
    clientEnabled[client] = value;
  }
}
