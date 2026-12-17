import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/cuaca_model.dart';
import '../models/finance_model.dart';
import '../models/sholat_model.dart';
import '../models/sport_model.dart';
import '../models/sensor_model.dart';

class ApiService {
  static Future<CuacaModel?> fetchCuaca() async {
    try {
      final response = await http.get(Uri.parse(ApiConfig.endpointCuaca));
      debugPrint('CUACA STATUS: ${response.statusCode}');
      debugPrint('CUACA BODY: ${response.body}');
      if (response.statusCode == 200) {
        return CuacaModel.fromJson(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('ERROR FETCH CUACA: $e');
    }
    return null;
  }

  static Future<FinanceModel?> fetchFinance() async {
    try {
      final response = await http.get(Uri.parse(ApiConfig.endpointFinance));
      debugPrint('FINANCE STATUS: ${response.statusCode}');
      if (response.statusCode == 200) {
        return FinanceModel.fromJson(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('ERROR FETCH FINANCE: $e');
    }
    return null;
  }

  static Future<SholatModel?> fetchSholat() async {
    try {
      final response = await http.get(Uri.parse(ApiConfig.endpointSholat));
      debugPrint('SHOLAT STATUS: ${response.statusCode}');
      if (response.statusCode == 200) {
        return SholatModel.fromJson(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('ERROR FETCH SHOLAT: $e');
    }
    return null;
  }

  static Future<SportModel?> fetchSport() async {
    try {
      final response = await http.get(Uri.parse(ApiConfig.endpointSport));
      debugPrint('SPORT STATUS: ${response.statusCode}');
      if (response.statusCode == 200) {
        return SportModel.fromJson(jsonDecode(response.body));
      }
    } catch (e) {
      debugPrint('ERROR FETCH SPORT: $e');
    }
    return null;
  }
}

class RecordsApiService {
  static const _pendingKey = 'pending_sensor_records';

  void _ensureApiKeyConfigured() {
    if (ApiConfig.recordsApiKey.isEmpty ||
        ApiConfig.recordsApiKey == 'ROTATE_AND_FILL_BEFORE_USE') {
      throw Exception(
        'RECORDS_API_KEY tidak terbaca. Jalankan aplikasi dengan '
        '--dart-define-from-file=dart_define.json.',
      );
    }
  }

  void _throwIfUnauthorized(http.Response response) {
    if (response.statusCode == 401) {
      throw Exception(
        'Unauthorized (401): API key ditolak. Pastikan RECORDS_API_KEY '
        'di dart_define.json cocok dengan secret di Cloudflare Worker, '
        'lalu jalankan ulang aplikasi.',
      );
    }
  }

  static String createRecordId() {
    final epoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final suffix = Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0');
    return 'rec_${epoch}_$suffix';
  }

  Future<bool> saveRecordOrQueue(SensorRecord record) async {
    try {
      final saved = await saveRecord(record);
      if (!saved) {
        await enqueuePending(record);
        return false;
      }
      return true;
    } on SocketException {
      await enqueuePending(record);
      return false;
    } on TimeoutException {
      await enqueuePending(record);
      return false;
    }
  }

  Future<bool> saveRecord(SensorRecord record) async {
    _ensureApiKeyConfigured();

    final uri = Uri.parse('${ApiConfig.recordsBaseUrl}/api/records');
    final response = await http
        .post(
          uri,
          headers: ApiConfig.recordsHeaders,
          body: jsonEncode(record.toJson()),
        )
        .timeout(ApiConfig.requestTimeout);

    _throwIfUnauthorized(response);
    if (response.statusCode == 200 || response.statusCode == 201) {
      return true;
    }
    if (response.statusCode == 400) {
      throw Exception('Error ${response.statusCode}: ${response.body}');
    }
    return false;
  }

  Future<RecordsPage> fetchRecords({
    int limit = 20,
    int? before,
    String? tag,
    String? quality,
  }) async {
    _ensureApiKeyConfigured();
    final params = <String, String>{
      'device_id': ApiConfig.deviceId,
      'limit': '$limit',
      if (before != null) 'before': '$before',
      if (tag != null && tag.isNotEmpty) 'tag': tag,
      if (quality != null && quality.isNotEmpty) 'quality': quality,
    };
    final uri = Uri.parse(
      '${ApiConfig.recordsBaseUrl}/api/records',
    ).replace(queryParameters: params);
    final response = await http
        .get(uri, headers: ApiConfig.recordsHeaders)
        .timeout(ApiConfig.requestTimeout);

    _throwIfUnauthorized(response);
    if (response.statusCode != 200) {
      throw Exception(
        'Gagal ambil riwayat (${response.statusCode}): ${response.body}',
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final data = (body['data'] as List<dynamic>? ?? [])
        .map((item) => SensorRecord.fromJson(item as Map<String, dynamic>))
        .toList();
    return RecordsPage(
      items: data,
      nextCursor: (body['next_cursor'] as num?)?.toInt(),
    );
  }

  Future<RecordStats> fetchStats({
    int days = 7,
    String? tag,
    String? quality,
  }) async {
    _ensureApiKeyConfigured();
    final params = <String, String>{
      'device_id': ApiConfig.deviceId,
      'days': '$days',
      if (tag != null && tag.isNotEmpty) 'tag': tag,
      if (quality != null && quality.isNotEmpty) 'quality': quality,
    };
    final uri = Uri.parse(
      '${ApiConfig.recordsBaseUrl}/api/records/stats',
    ).replace(queryParameters: params);
    final response = await http
        .get(uri, headers: ApiConfig.recordsHeaders)
        .timeout(ApiConfig.requestTimeout);

    _throwIfUnauthorized(response);
    if (response.statusCode != 200) {
      throw Exception(
        'Gagal ambil statistik (${response.statusCode}): ${response.body}',
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return RecordStats.fromResponse(body, days);
  }

  Future<bool> deleteRecord(String id) async {
    _ensureApiKeyConfigured();
    final uri = Uri.parse(
      '${ApiConfig.recordsBaseUrl}/api/records/${Uri.encodeComponent(id)}',
    );
    final response = await http
        .delete(uri, headers: ApiConfig.recordsHeaders)
        .timeout(ApiConfig.requestTimeout);
    _throwIfUnauthorized(response);
    return response.statusCode == 200;
  }

  Future<void> enqueuePending(SensorRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_pendingKey) ?? [];
    final exists = list.any(
      (raw) => (jsonDecode(raw) as Map<String, dynamic>)['id'] == record.id,
    );
    if (!exists) {
      list.add(jsonEncode(record.toJson()));
      await prefs.setStringList(_pendingKey, list);
    }
  }

  Future<int> getPendingCount() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_pendingKey) ?? []).length;
  }

  Future<int> syncPendingRecords({int maxBatch = 15}) async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_pendingKey) ?? [];
    if (rawList.isEmpty) return 0;

    final remaining = <String>[];
    var syncedCount = 0;
    var stopBatch = false;

    for (final raw in rawList) {
      if (stopBatch || syncedCount >= maxBatch) {
        remaining.add(raw);
        continue;
      }
      try {
        final record = SensorRecord.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        final saved = await saveRecord(record);
        if (saved) {
          syncedCount++;
          await Future.delayed(const Duration(milliseconds: 500));
        } else {
          remaining.add(raw);
          stopBatch = true;
        }
      } on SocketException {
        remaining.add(raw);
        stopBatch = true;
      } on TimeoutException {
        remaining.add(raw);
        stopBatch = true;
      } catch (error) {
        if (error.toString().contains('401')) {
          remaining.add(raw);
          stopBatch = true;
        } else if (!error.toString().contains('400')) {
          remaining.add(raw);
        }
      }
    }

    await prefs.setStringList(_pendingKey, remaining);
    return syncedCount;
  }
}
