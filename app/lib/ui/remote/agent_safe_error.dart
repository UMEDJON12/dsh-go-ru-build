import 'package:dsh_client/dsh_client.dart';

import '../../l10n/l10n.dart';

const _agentCodes = {
  'api-key-invalid',
  'api-key-url-invalid',
  'api-key-store-failed',
  'auth-already-signed-in',
  'auth-busy',
  'auth-command-failed',
  'auth-flow-not-found',
  'auth-output-unsupported',
  'bad-request',
  'channel-unfit',
  'custom-agents-invalid',
  'disposed',
  'models-unavailable',
  'not-found',
  'not-installed',
  'unknown-api-key',
  'unknown-backend',
  'unknown-channel',
  'unknown-custom-agent',
  'unknown-op',
  'unknown-provider',
  'unsupported',
};

/// An exact allowlist. Raw remote codes, messages, response bodies and
/// diagnostic logs may contain credentials and are not returned.
String? safeAgentDiagnosticCode(Object? error) {
  final code = switch (error) {
    DshRemoteException(:final code) => code,
    DshCarrierRefusedException(:final code) => code,
    final String code => code,
    _ => null,
  };
  if (code != null) {
    final stable = code.replaceFirst(RegExp(r'^agent-backends/'), '');
    if (_agentCodes.contains(stable)) return stable;
    return switch (stable) {
      'ACCOUNT_AUTH_REQUIRED' ||
      'PEER_IDENTITY_MISMATCH' ||
      'CONNECTION_REPLACED' ||
      'HARNESS_VERSION_INCOMPATIBLE' => stable,
      _ => null,
    };
  }
  return switch (error) {
    DshHttpException(:final statusCode) when statusCode >= 400 && statusCode <= 599 => 'HTTP $statusCode',
    DshTransportException() || DshCarrierLostException() || DshClosedException() => 'TRANSPORT',
    DshProtocolException() => 'PROTOCOL',
    _ => null,
  };
}

String safeAgentErrorText(L10n l10n, Object? error, {bool includeCode = true}) {
  final code = safeAgentDiagnosticCode(error);
  final text = switch (code) {
    'api-key-invalid' => l10n.agentApiKeyInvalid,
    'api-key-url-invalid' => l10n.agentApiKeyUrlInvalid,
    'api-key-store-failed' => l10n.commonSaveFailedRetry,
    'auth-already-signed-in' => l10n.agentApiKeyAccountSignedIn,
    'auth-busy' => l10n.agentLoginBusy,
    'auth-command-failed' || 'auth-output-unsupported' => l10n.agentLoginFailed,
    'auth-flow-not-found' || 'ACCOUNT_AUTH_REQUIRED' || 'HTTP 401' => l10n.agentLoginExpired,
    'channel-unfit' => l10n.modelChannelsUnsupported,
    'not-installed' => l10n.agentBackendNotInstalled,
    'not-found' ||
    'unknown-api-key' ||
    'unknown-backend' ||
    'unknown-channel' ||
    'unknown-custom-agent' ||
    'unknown-provider' => l10n.agentSettingsGone,
    'unknown-op' || 'unsupported' || 'HARNESS_VERSION_INCOMPATIBLE' => l10n.agentSettingsUnavailable,
    'TRANSPORT' || 'disposed' => l10n.remoteErrHostUnreachable,
    'PEER_IDENTITY_MISMATCH' => l10n.remoteErrFingerprintChanged,
    'CONNECTION_REPLACED' => l10n.remoteErrConnectionReplaced,
    'HTTP 429' => l10n.remoteWebBusy,
    _ => l10n.commonFailedTryAgain,
  };
  if (!includeCode || error == null) return text;
  return "$text (${code ?? 'UNKNOWN'})";
}
