import 'package:flutter/material.dart';

import '../models/sensor_model.dart';
import '../services/bluetooth_service.dart';
import 'sensor_detail_page.dart';

/// Bagian "Live Monitor" untuk layar utama: sakelar nyala/mati + tiga kartu
/// ringkas (detak jantung, suhu kulit, lingkungan). Ketuk kartu untuk detail.
///
/// Widget ini hanya membaca data dari [BleService]. Semua gaya (warna, jarak,
/// font) ada di bagian bawah file ini supaya mudah diubah tanpa menyentuh logika.
class LiveMonitorSection extends StatelessWidget {
  const LiveMonitorSection({super.key});

  @override
  Widget build(BuildContext context) {
    final ble = BleService.instance;

    return AnimatedBuilder(
      animation: ble,
      builder: (context, _) {
        final connected = ble.connectedDevice != null;
        final sensor = ble.latestSensor;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _SensorStyle.cardColor,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.monitor_heart_outlined),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Live Monitor', style: _SensorStyle.title),
                  ),
                  Switch(
                    value: ble.isLiveOn,
                    onChanged: connected ? (on) => ble.setLiveMonitor(on) : null,
                  ),
                ],
              ),
              if (!connected)
                const _Hint('Hubungkan perangkat lewat Bluetooth untuk melihat data.')
              else if (!ble.isLiveOn)
                const _Hint(
                    'Nyalakan untuk melihat detak jantung, suhu kulit, dan kondisi sekitar secara real time.')
              else ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: _HeartCard(sensor: sensor)),
                    const SizedBox(width: 8),
                    Expanded(child: _SkinCard(sensor: sensor)),
                    const SizedBox(width: 8),
                    Expanded(child: _EnvCard(sensor: sensor)),
                  ],
                ),
                const SizedBox(height: 8),
                const _Hint('Perkiraan sensor, bukan alat medis. Ketuk kartu untuk detail.'),
              ],
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// KARTU
// -----------------------------------------------------------------------------

class _HeartCard extends StatelessWidget {
  const _HeartCard({required this.sensor});

  final SensorSnapshot? sensor;

  @override
  Widget build(BuildContext context) {
    final s = sensor;

    String caption;
    if (s == null) {
      caption = 'Menunggu data';
    } else if (s.hasSpo2) {
      caption = 'SpO2 ~${s.spo2}%'; // tanda ~ = perkiraan
    } else {
      caption = s.qualityLabel;
    }

    return _MetricCard(
      icon: Icons.favorite,
      color: Colors.redAccent,
      label: 'Detak jantung',
      value: (s != null && s.hasHeartRate) ? '${s.bpm}' : '--',
      unit: 'BPM',
      caption: caption,
    );
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard({required this.sensor});

  final SensorSnapshot? sensor;

  @override
  Widget build(BuildContext context) {
    final skin = sensor?.skinTemp;

    return _MetricCard(
      icon: Icons.thermostat,
      color: Colors.orange,
      label: 'Suhu kulit',
      value: skin != null ? skin.toStringAsFixed(1) : '--',
      unit: '°C',
      caption: 'Permukaan kulit',
    );
  }
}

class _EnvCard extends StatelessWidget {
  const _EnvCard({required this.sensor});

  final SensorSnapshot? sensor;

  @override
  Widget build(BuildContext context) {
    final s = sensor;

    String caption = 'Menunggu data';
    if (s?.humidity != null && s?.pressure != null) {
      caption =
          '${s!.humidity!.toStringAsFixed(0)}% · ${s.pressure!.toStringAsFixed(0)} hPa';
    }

    return _MetricCard(
      icon: Icons.cloud_outlined,
      color: Colors.blue,
      label: 'Lingkungan',
      value: s?.roomTemp != null ? s!.roomTemp!.toStringAsFixed(1) : '--',
      unit: '°C',
      caption: caption,
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.unit,
    required this.caption,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String unit;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const SensorDetailPage()),
      ),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _SensorStyle.tileColor,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(height: 6),
            Text(label, style: _SensorStyle.label, maxLines: 1),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(value, style: _SensorStyle.value),
                  const SizedBox(width: 3),
                  Text(unit, style: _SensorStyle.unit),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              caption,
              style: _SensorStyle.caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(text, style: _SensorStyle.hint),
    );
  }
}

// -----------------------------------------------------------------------------
// GAYA (ubah di sini saja)
// -----------------------------------------------------------------------------

class _SensorStyle {
  static const Color cardColor = Colors.white;
  static final Color tileColor = Colors.grey.shade100;

  static const TextStyle title =
      TextStyle(fontWeight: FontWeight.bold, fontSize: 16);
  static const TextStyle label = TextStyle(fontSize: 11, color: Colors.grey);
  static const TextStyle value =
      TextStyle(fontWeight: FontWeight.bold, fontSize: 22);
  static const TextStyle unit = TextStyle(fontSize: 11, color: Colors.grey);
  static const TextStyle caption = TextStyle(fontSize: 11, color: Colors.grey);
  static const TextStyle hint = TextStyle(fontSize: 12, color: Colors.grey);
}