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