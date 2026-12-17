class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'RECORDS_API_URL',
    defaultValue: 'https://pocket-status-api.iwanfaiber1.workers.dev',
  );

  static const String recordsApiKey = String.fromEnvironment('RECORDS_API_KEY');
  static const String deviceId = String.fromEnvironment(
    'DEVICE_ID',
    defaultValue: 'pocket-status-01',
  );
  static const Duration requestTimeout = Duration(seconds: 12);
  static const String recordsBaseUrl = baseUrl;

  static const String endpointCuaca = '$baseUrl/api/cuaca';
  static const String endpointFinance = '$baseUrl/api/finance';
  static const String endpointSholat = '$baseUrl/api/sholat';
  static const String endpointSport = '$baseUrl/api/sport';

  static Map<String, String> get recordsHeaders => {
    'Content-Type': 'application/json',
    'X-API-Key': recordsApiKey,
  };
}
