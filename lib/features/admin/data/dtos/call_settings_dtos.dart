// Call (LiveKit) settings — mirror `crate::calls::*CallSettings*`.

/// `GET /admin/calls`. The API secret never leaves the server; only whether
/// one is stored.
class CallSettings {
  const CallSettings({
    required this.enabled,
    required this.serverUrl,
    required this.apiUrl,
    required this.apiKey,
    required this.apiSecretSet,
    required this.usable,
    required this.updatedAt,
  });

  factory CallSettings.fromJson(Map<String, dynamic> j) => CallSettings(
    enabled: j['enabled'] as bool? ?? false,
    serverUrl: j['server_url'] as String? ?? '',
    apiUrl: j['api_url'] as String? ?? '',
    apiKey: j['api_key'] as String? ?? '',
    apiSecretSet: j['api_secret_set'] as bool? ?? false,
    usable: j['usable'] as bool? ?? false,
    updatedAt: DateTime.parse(j['updated_at'] as String),
  );

  final bool enabled;

  /// What browsers connect to (`wss://…`).
  final String serverUrl;

  /// What the Pilot server uses for the media server's API; empty means
  /// derived from [serverUrl].
  final String apiUrl;
  final String apiKey;
  final bool apiSecretSet;

  /// Enabled and complete: meetings offer calls.
  final bool usable;
  final DateTime updatedAt;
}

/// `PUT /admin/calls`, and the body of `POST /admin/calls/test` (without
/// [enabled]). A null or empty [apiSecret] keeps the stored one.
class UpdateCallSettingsRequest {
  const UpdateCallSettingsRequest({
    required this.enabled,
    required this.serverUrl,
    required this.apiUrl,
    required this.apiKey,
    this.apiSecret,
  });

  final bool enabled;
  final String serverUrl;
  final String apiUrl;
  final String apiKey;
  final String? apiSecret;

  Map<String, dynamic> _connection() => {
    'server_url': serverUrl,
    'api_url': apiUrl,
    'api_key': apiKey,
    if (apiSecret != null && apiSecret!.isNotEmpty) 'api_secret': apiSecret,
  };

  Map<String, dynamic> toJson() => {'enabled': enabled, ..._connection()};

  Map<String, dynamic> toTestJson() => _connection();
}

/// `POST /admin/calls/test`.
class CallSettingsTestResult {
  const CallSettingsTestResult({required this.ok, this.error});

  factory CallSettingsTestResult.fromJson(Map<String, dynamic> j) =>
      CallSettingsTestResult(
        ok: j['ok'] as bool? ?? false,
        error: j['error'] as String?,
      );

  final bool ok;
  final String? error;
}
