import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/sensor_model.dart';
import '../services/bluetooth_service.dart';

/// Halaman detail sensor: detak jantung, suhu kulit, dan kondisi lingkungan,
/// lengkap dengan grafik beberapa menit terakhir (riwayat sementara di memori).
class SensorDetailPage extends StatelessWidget {
  const SensorDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    final ble = BleService.instance;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      appBar: AppBar(
        title: const Text('Detail Sensor'),
        backgroundColor: const Color(0xFFF5F7FB),
        elevation: 0,
      ),
      body: AnimatedBuilder(
        animation: ble,
        builder: (context, _) {
          final latest = ble.latestSensor;
          final history = ble.sensorHistory;

          if (ble.connectedDevice == null || !ble.isLiveOn || latest == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Nyalakan Live Monitor di layar utama untuk melihat data sensor.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _heartSection(latest, history),
              const SizedBox(height: 12),
              _skinSection(latest, history),
              const SizedBox(height: 12),
              _envSection(latest),
              const SizedBox(height: 12),
              const Text(
                'Nilai berasal dari sensor hobi dan hanya perkiraan. '
                'Bukan alat medis.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _heartSection(SensorSnapshot latest, List<SensorSnapshot> history) {
    final bpmValues =
        history.map((s) => s.hasHeartRate ? s.bpm.toDouble() : null).toList();

    return _Section(
      title: 'Detak jantung',
      icon: Icons.favorite,
      iconColor: Colors.redAccent,
      children: [
        _BigValue(
          value: latest.hasHeartRate ? '${latest.bpm}' : '--',
          unit: 'BPM',
          note: latest.qualityLabel,
        ),
        const SizedBox(height: 8),
        _InfoRow('SpO2 (perkiraan)', latest.hasSpo2 ? '${latest.spo2} %' : '--'),
        _InfoRow('Kualitas sinyal', latest.contact ? '${latest.quality} %' : '--'),
        const SizedBox(height: 8),
        _LineChart(values: bpmValues, color: Colors.redAccent, unit: 'BPM'),
      ],
    );
  }

  Widget _skinSection(SensorSnapshot latest, List<SensorSnapshot> history) {
    final skinValues = history.map((s) => s.skinTemp).toList();

    return _Section(
      title: 'Suhu kulit',
      icon: Icons.thermostat,
      iconColor: Colors.orange,
      children: [
        _BigValue(
          value: latest.skinTemp?.toStringAsFixed(1) ?? '--',
          unit: '°C',
          note: 'Permukaan kulit, bukan suhu tubuh bagian dalam',
        ),
        const SizedBox(height: 8),
        _LineChart(values: skinValues, color: Colors.orange, unit: '°C'),
      ],
    );
  }

  Widget _envSection(SensorSnapshot latest) {
    String fmt(double? v, String unit, {int digits = 1}) =>
        v == null ? '--' : '${v.toStringAsFixed(digits)} $unit';

    final trend = latest.pressureTrend;
    final trendText = trend == null
        ? 'Mengumpulkan data (±30 menit)'
        : '${trend >= 0 ? '+' : ''}${trend.toStringAsFixed(1)} hPa / 3 jam';

    return _Section(
      title: 'Lingkungan',
      icon: Icons.cloud_outlined,
      iconColor: Colors.blue,
      children: [
        _InfoRow('Suhu', fmt(latest.roomTemp, '°C')),
        _InfoRow('Kelembapan', fmt(latest.humidity, '%', digits: 0)),
        _InfoRow('Tekanan', fmt(latest.pressure, 'hPa')),
        _InfoRow('Tekanan permukaan laut', fmt(latest.seaLevelPressure, 'hPa')),
        _InfoRow('Perkiraan ketinggian', fmt(latest.altitude, 'm', digits: 0)),
        _InfoRow('Titik embun', fmt(latest.dewPoint, '°C')),
        _InfoRow('Suhu terasa', fmt(latest.heatIndex, '°C')),
        _InfoRow('Tren tekanan', trendText),
        _InfoRow('Indikasi cuaca', latest.forecast ?? '--'),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// KOMPONEN
// -----------------------------------------------------------------------------

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.children,
  });

  final String title;
  final IconData icon;
  final Color iconColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _BigValue extends StatelessWidget {
  const _BigValue({required this.value, required this.unit, required this.note});

  final String value;
  final String unit;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 6),
            Text(unit, style: const TextStyle(fontSize: 14, color: Colors.grey)),
          ],
        ),
        Text(note, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Grafik garis sederhana (tanpa paket tambahan). Nilai null = ada celah.
class _LineChart extends StatelessWidget {
  const _LineChart({
    required this.values,
    required this.color,
    required this.unit,
  });

  final List<double?> values;
  final Color color;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 120,
      width: double.infinity,
      child: CustomPaint(painter: _LinePainter(values, color, unit)),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.values, this.color, this.unit);

  final List<double?> values;
  final Color color;
  final String unit;

  @override
  void paint(Canvas canvas, Size size) {
    final valid = values.whereType<double>().toList();

    if (valid.length < 2) {
      _drawText(canvas, 'Menunggu data...', const Offset(0, 0), Colors.grey);
      return;
    }

    var minV = valid.reduce(math.min);
    var maxV = valid.reduce(math.max);
    if (maxV - minV < 1) {
      final mid = (maxV + minV) / 2;
      minV = mid - 0.5;
      maxV = mid + 0.5;
    }

    final path = Path();
    var started = false;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        started = false;
        continue;
      }
      final x = size.width * i / (values.length - 1);
      final y = size.height - (v - minV) / (maxV - minV) * size.height;
      if (!started) {
        path.moveTo(x, y);
        started = true;
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    _drawText(canvas, '${maxV.toStringAsFixed(1)} $unit', const Offset(0, 0),
        Colors.grey);
    _drawText(canvas, '${minV.toStringAsFixed(1)} $unit',
        Offset(0, size.height - 12), Colors.grey);
  }

  void _drawText(Canvas canvas, String text, Offset offset, Color textColor) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: 10, color: textColor)),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _LinePainter oldDelegate) => true;
}