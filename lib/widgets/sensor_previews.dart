import 'package:flutter/material.dart';

import '../models/sensor_model.dart';
import '../services/bluetooth_service.dart';

enum SensorPreviewKind { environment, pressure, comfort, minMax, skinTemp, pulse }

/// Pratinjau gaya layar OLED untuk template sensor, dipakai di dalam
/// [TemplateCardWrapper]. Datanya hidup dari Live Monitor; kalau Live Monitor
/// mati, nilainya tampil "--".
class SensorPreview extends StatelessWidget {
  const SensorPreview(this.kind, {super.key});

  final SensorPreviewKind kind;

  @override
  Widget build(BuildContext context) {
    final ble = BleService.instance;

    return AnimatedBuilder(
      animation: ble,
      builder: (context, _) {
        final s = ble.latestSensor;

        switch (kind) {
          case SensorPreviewKind.environment:
            return _environment(s);
          case SensorPreviewKind.pressure:
            return _pressure(s);
          case SensorPreviewKind.comfort:
            return _comfort(s);
          case SensorPreviewKind.minMax:
            return _minMax(ble.sensorHistory);
          case SensorPreviewKind.skinTemp:
            return _skin(s);
          case SensorPreviewKind.pulse:
            return _pulse(s);
        }
      },
    );
  }

  // ---------------------------------------------------------------------------
  // PRATINJAU
  // ---------------------------------------------------------------------------

  Widget _environment(SensorSnapshot? s) {
    return _frame(
      title: 'LINGKUNGAN',
      color: Colors.tealAccent,
      body: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _big(_f(s?.roomTemp), '°C', 'SUHU'),
          _big(_f(s?.humidity, digits: 0), '%', 'KELEMBAPAN'),
        ],
      ),
      footer: '${_f(s?.pressure)} hPa',
      live: s != null,
    );
  }

  Widget _pressure(SensorSnapshot? s) {
    final trend = s?.pressureTrend;
    final trendText = trend == null
        ? 'Tren: mengumpulkan data'
        : '${trend >= 0 ? '+' : ''}${trend.toStringAsFixed(1)} hPa/3j · ${s?.forecast ?? '-'}';

    return _frame(
      title: 'TEKANAN & CUACA',
      color: Colors.lightBlueAccent,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _big(_f(s?.pressure), 'hPa', 'TEKANAN'),
          const SizedBox(height: 6),
          Text(
            'Laut: ${_f(s?.seaLevelPressure)} hPa',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
      footer: trendText,
      live: s != null,
    );
  }

  Widget _comfort(SensorSnapshot? s) {
    return _frame(
      title: 'KENYAMANAN',
      color: Colors.greenAccent,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _row('Titik embun', '${_f(s?.dewPoint)} °C'),
          const SizedBox(height: 4),
          _row('Terasa', '${_f(s?.heatIndex)} °C'),
          const SizedBox(height: 4),
          _row('Kelembapan', '${_f(s?.humidity, digits: 0)} %'),
        ],
      ),
      footer: '',
      live: s != null,
    );
  }

  Widget _minMax(List<SensorSnapshot> history) {
    String range(double? Function(SensorSnapshot) pick, String unit, {int digits = 1}) {
      final values = history.map(pick).whereType<double>().toList();
      if (values.isEmpty) return '-- ~ -- $unit';
      values.sort();
      return '${values.first.toStringAsFixed(digits)} ~ ${values.last.toStringAsFixed(digits)} $unit';
    }

    return _frame(
      title: 'MIN / MAX',
      color: Colors.purpleAccent,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _row('Suhu', range((s) => s.roomTemp, '°C')),
          const SizedBox(height: 4),
          _row('Lembap', range((s) => s.humidity, '%', digits: 0)),
          const SizedBox(height: 4),
          _row('Tekanan', range((s) => s.pressure, '')),
        ],
      ),
      footer: 'sejak Live Monitor menyala',
      live: history.isNotEmpty,
    );
  }

  Widget _skin(SensorSnapshot? s) {
    return _frame(
      title: 'SUHU KULIT',
      color: Colors.orangeAccent,
      body: Center(child: _big(_f(s?.skinTemp), '°C', 'KULIT')),
      footer: 'Permukaan kulit',
      live: s != null,
    );
  }

  Widget _pulse(SensorSnapshot? s) {
    return _frame(
      title: 'DETAK & SpO2',
      color: Colors.redAccent,
      body: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _big(
            (s != null && s.hasHeartRate) ? '${s.bpm}' : '--',
            '',
            'BPM',
          ),
          _big(
            (s != null && s.hasSpo2) ? '~${s.spo2}' : '--',
            '%',
            'SpO2 (perkiraan)',
          ),
        ],
      ),
      footer: s == null ? '' : s.qualityLabel,
      live: s != null,
    );
  }

  // ---------------------------------------------------------------------------
  // KOMPONEN
  // ---------------------------------------------------------------------------

  Widget _frame({
    required String title,
    required Color color,
    required Widget body,
    required String footer,
    required bool live,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold),
        ),
        Center(child: body),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            live
                ? footer
                : 'Nyalakan Live Monitor untuk pratinjau data',
            style: const TextStyle(color: Colors.grey, fontSize: 10),
          ),
        ),
      ],
    );
  }

  Widget _big(String value, String unit, String label) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 3),
              Text(unit, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ],
        ),
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 9)),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  String _f(double? v, {int digits = 1}) =>
      v == null ? '--' : v.toStringAsFixed(digits);
}