import '../config/api_config.dart';

/// Satu paket data sensor dari ESP32 (event "sensor_data", 1x per detik).
///
/// Nilai `bpm` dan `spo2` bernilai 0 kalau tidak valid. Field lain bernilai
/// null kalau sensornya belum memberi pembacaan.
class SensorSnapshot {
  SensorSnapshot({
    required this.time,
    required this.contact,
    required this.bpm,
    required this.spo2,
    required this.quality,
    this.skinTemp,
    this.roomTemp,
    this.humidity,
    this.pressure,
    this.seaLevelPressure,
    this.altitude,
    this.dewPoint,
    this.heatIndex,
    this.pressureTrend,
    this.forecast,
  });

  final DateTime time;

  // Detak jantung (MAX30102)
  final bool contact; // sensor menempel di kulit
  final int bpm;
  final int spo2;
  final int quality; // 0-100

  // Suhu kulit (GY-906, menghadap kulit)
  final double? skinTemp;

  // Lingkungan (BME280)
  final double? roomTemp;
  final double? humidity;
  final double? pressure;
  final double? seaLevelPressure;
  final double? altitude;
  final double? dewPoint;
  final double? heatIndex;
  final double? pressureTrend; // hPa per 3 jam
  final String? forecast;

  bool get hasHeartRate => contact && bpm > 0;
  bool get hasSpo2 => contact && spo2 > 0;

  String get qualityLabel {
    if (!contact) return 'Belum menempel';
    if (quality >= 70) return 'Sinyal baik';
    if (quality >= 40) return 'Sinyal cukup';
    return 'Sinyal lemah';
  }

  factory SensorSnapshot.fromJson(Map<String, dynamic> json) {
    double? asDouble(String key) {
      final value = json[key];
      return value is num ? value.toDouble() : null;
    }

    int asInt(String key) {
      final value = json[key];
      return value is num ? value.toInt() : 0;
    }

    return SensorSnapshot(
      time: DateTime.now(),
      contact: json['contact'] == true,
      bpm: asInt('bpm'),
      spo2: asInt('spo2'),
      quality: asInt('q'),
      skinTemp: asDouble('skin'),
      roomTemp: asDouble('temp'),
      humidity: asDouble('hum'),
      pressure: asDouble('pres'),
      seaLevelPressure: asDouble('slp'),
      altitude: asDouble('alt'),
      dewPoint: asDouble('dew'),
      heatIndex: asDouble('heat'),
      pressureTrend: asDouble('trend'),
      forecast: json['fc']?.toString(),
    );
  }
}

/// Hasil satu kali pengukuran ("Ukur sekarang").
///
/// Satu hasil = satu baris yang nanti bisa disimpan ke database.
class MeasureResult {
  MeasureResult({
    required this.time,
    required this.bpm,
    required this.spo2,
    required this.quality,
    required this.durationSec,
    this.skinTemp,
    this.roomTemp,
    this.humidity,
    this.pressure,
  });

  final DateTime time; // waktu hasil diterima aplikasi
  final int bpm;
  final int spo2; // 0 = tidak cukup andal
  final int quality; // 0-100
  final int durationSec;
  final double? skinTemp;
  final double? roomTemp;
  final double? humidity;
  final double? pressure;

  bool get hasSpo2 => spo2 > 0;

  factory MeasureResult.fromJson(Map<String, dynamic> json) {
    double? asDouble(String key) {
      final value = json[key];
      return value is num ? value.toDouble() : null;
    }

    int asInt(String key) {
      final value = json[key];
      return value is num ? value.toInt() : 0;
    }

    return MeasureResult(
      time: DateTime.now(),
      bpm: asInt('bpm'),
      spo2: asInt('spo2'),
      quality: asInt('q'),
      durationSec: asInt('dur'),
      skinTemp: asDouble('skin'),
      roomTemp: asDouble('temp'),
      humidity: asDouble('hum'),
      pressure: asDouble('pres'),
    );
  }
}

class SensorRecord {
  final String id;
  final String deviceId;
  final int recordedAt;
  final int durationSec;
  final double? bpmAvg;
  final double? bpmMin;
  final double? bpmMax;
  final double? spo2Avg;
  final double? spo2Min;
  final double? skinTempC;
  final double tempOffsetC;
  final double? ambientTempC;
  final double? humidityPct;
  final double? pressureHpa;
  final int sampleCount;
  final String signalQuality;
  final String tag;
  final String? note;
  final double? weatherTempC;
  final String? weatherCondition;
  final String connMode;
  final int? batteryMv;

  const SensorRecord({
    required this.id,
    required this.deviceId,
    required this.recordedAt,
    this.durationSec = 30,
    this.bpmAvg,
    this.bpmMin,
    this.bpmMax,
    this.spo2Avg,
    this.spo2Min,
    this.skinTempC,
    this.tempOffsetC = 0,
    this.ambientTempC,
    this.humidityPct,
    this.pressureHpa,
    this.sampleCount = 0,
    this.signalQuality = 'sedang',
    this.tag = 'umum',
    this.note,
    this.weatherTempC,
    this.weatherCondition,
    this.connMode = 'ble',
    this.batteryMv,
  });

  DateTime get recordedAtLocal => DateTime.fromMillisecondsSinceEpoch(
    recordedAt * 1000,
    isUtc: true,
  ).toLocal();

  factory SensorRecord.fromJson(Map<String, dynamic> json) => SensorRecord(
    id: json['id'] as String,
    deviceId: (json['device_id'] as String?) ?? ApiConfig.deviceId,
    recordedAt: (json['recorded_at'] as num).toInt(),
    durationSec: (json['duration_sec'] as num?)?.toInt() ?? 30,
    bpmAvg: (json['bpm_avg'] as num?)?.toDouble(),
    bpmMin: (json['bpm_min'] as num?)?.toDouble(),
    bpmMax: (json['bpm_max'] as num?)?.toDouble(),
    spo2Avg: (json['spo2_avg'] as num?)?.toDouble(),
    spo2Min: (json['spo2_min'] as num?)?.toDouble(),
    skinTempC: (json['skin_temp_c'] as num?)?.toDouble(),
    tempOffsetC: (json['temp_offset_c'] as num?)?.toDouble() ?? 0,
    ambientTempC: (json['ambient_temp_c'] as num?)?.toDouble(),
    humidityPct: (json['humidity_pct'] as num?)?.toDouble(),
    pressureHpa: (json['pressure_hpa'] as num?)?.toDouble(),
    sampleCount: (json['sample_count'] as num?)?.toInt() ?? 0,
    signalQuality: (json['signal_quality'] as String?) ?? 'sedang',
    tag: (json['tag'] as String?) ?? 'umum',
    note: json['note'] as String?,
    weatherTempC: (json['weather_temp_c'] as num?)?.toDouble(),
    weatherCondition: json['weather_condition'] as String?,
    connMode: (json['conn_mode'] as String?) ?? 'ble',
    batteryMv: (json['battery_mv'] as num?)?.toInt(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'device_id': deviceId,
    'recorded_at': recordedAt,
    'duration_sec': durationSec,
    'bpm_avg': bpmAvg,
    'bpm_min': bpmMin,
    'bpm_max': bpmMax,
    'spo2_avg': spo2Avg,
    'spo2_min': spo2Min,
    'skin_temp_c': skinTempC,
    'temp_offset_c': tempOffsetC,
    'ambient_temp_c': ambientTempC,
    'humidity_pct': humidityPct,
    'pressure_hpa': pressureHpa,
    'sample_count': sampleCount,
    'signal_quality': signalQuality,
    'tag': tag,
    'note': note,
    'weather_temp_c': weatherTempC,
    'weather_condition': weatherCondition,
    'conn_mode': connMode,
    'battery_mv': batteryMv,
  };
}

class RecordsPage {
  final List<SensorRecord> items;
  final int? nextCursor;
  const RecordsPage({required this.items, this.nextCursor});
}

class RecordStats {
  final int days;
  final int totalRecords;
  final double? bpmAvg;
  final double? bpmMin;
  final double? bpmMax;
  final double? spo2Avg;
  final double? skinTempAvg;
  final double? ambientTempAvg;
  final double? humidityAvg;

  const RecordStats({
    required this.days,
    required this.totalRecords,
    this.bpmAvg,
    this.bpmMin,
    this.bpmMax,
    this.spo2Avg,
    this.skinTempAvg,
    this.ambientTempAvg,
    this.humidityAvg,
  });

  factory RecordStats.fromResponse(
    Map<String, dynamic> body,
    int fallbackDays,
  ) {
    final stats = (body['stats'] as Map<String, dynamic>?) ?? {};
    return RecordStats(
      days: (body['days'] as num?)?.toInt() ?? fallbackDays,
      totalRecords: (stats['total_records'] as num?)?.toInt() ?? 0,
      bpmAvg: (stats['bpm_avg'] as num?)?.toDouble(),
      bpmMin: (stats['bpm_min'] as num?)?.toDouble(),
      bpmMax: (stats['bpm_max'] as num?)?.toDouble(),
      spo2Avg: (stats['spo2_avg'] as num?)?.toDouble(),
      skinTempAvg: (stats['skin_temp_avg'] as num?)?.toDouble(),
      ambientTempAvg: (stats['ambient_temp_avg'] as num?)?.toDouble(),
      humidityAvg: (stats['humidity_avg'] as num?)?.toDouble(),
    );
  }
}
