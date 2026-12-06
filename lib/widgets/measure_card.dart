import 'package:flutter/material.dart';

import '../models/sensor_model.dart';
import '../services/bluetooth_service.dart';

/// Kartu "Ukur Sekarang" untuk layar utama: tekan tombol, tempelkan ibu jari
/// ke sensor di perangkat, tunggu 10-20 detik, hasil muncul di sini.
///
/// Widget ini hanya membaca [BleService]. Semua gaya ada di [_MeasureStyle]
/// di bagian bawah file supaya mudah diubah tanpa menyentuh logika.
class MeasureCard extends StatelessWidget {
  const MeasureCard({super.key});

  @override
  Widget build(BuildContext context) {
    final ble = BleService.instance;

    return AnimatedBuilder(
      animation: ble,
      builder: (context, _) {
        final connected = ble.connectedDevice != null;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _MeasureStyle.cardColor,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.touch_app),
                  SizedBox(width: 8),
                  Text('Ukur Sekarang', style: _MeasureStyle.title),
                ],
              ),
              const SizedBox(height: 8),
              if (!connected)
                const Text(
                  'Hubungkan perangkat lewat Bluetooth untuk mulai mengukur.',
                  style: _MeasureStyle.hint,
                )
              else
                _body(ble),
              const SizedBox(height: 8),
              const Text(
                'Perkiraan dari sensor hobi, bukan alat medis.',
                style: _MeasureStyle.hint,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _body(BleService ble) {
    switch (ble.measureState) {
      case 'waiting':
        return _Running(
          message: 'Tempelkan ibu jari pada sensor di perangkat…',
          progress: null,
          onCancel: ble.cancelMeasure,
        );

      case 'measuring':
        return _Running(
          message: 'Tahan, jangan bergerak (sisa maks ${ble.measureSecondsLeft} detik)',
          progress: ble.measureProgress / 100,
          liveBpm: ble.measureLiveBpm,
          quality: ble.measureQuality,
          onCancel: ble.cancelMeasure,
        );

      case 'done':
        final result = ble.lastMeasure;
        if (result != null) {
          return _Result(result: result, onAgain: ble.startMeasure);
        }
        return _IdleView(last: null, onStart: ble.startMeasure);

      case 'failed':
        return _Failed(reason: ble.measureFailReason, onAgain: ble.startMeasure);

      default: // idle / cancelled
        return _IdleView(last: ble.lastMeasure, onStart: ble.startMeasure);
    }
  }
}

// -----------------------------------------------------------------------------
// TAMPILAN PER KEADAAN
// -----------------------------------------------------------------------------

class _IdleView extends StatelessWidget {
  const _IdleView({required this.last, required this.onStart});

  final MeasureResult? last;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          last == null
              ? 'Tekan tombol, lalu tempelkan ibu jari ke sensor.'
              : 'Terakhir: ${last!.bpm} BPM · ${_clock(last!.time)}',
          style: _MeasureStyle.hint,
        ),
        const SizedBox(height: 8),
        _StartButton(label: 'Ukur sekarang', onPressed: onStart),
      ],
    );
  }
}

class _Running extends StatelessWidget {
  const _Running({
    required this.message,
    required this.progress,
    required this.onCancel,
    this.liveBpm,
    this.quality,
  });

  final String message;
  final double? progress; // null = indeterminate
  final VoidCallback onCancel;
  final int? liveBpm;
  final int? quality;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (liveBpm != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                liveBpm! > 0 ? '$liveBpm' : '--',
                style: _MeasureStyle.bigValue,
              ),
              const SizedBox(width: 6),
              const Text('BPM', style: _MeasureStyle.unit),
              const Spacer(),
              Text('Sinyal ${quality ?? 0}%', style: _MeasureStyle.hint),
            ],
          ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(value: progress, minHeight: 8),
        ),
        const SizedBox(height: 6),
        Text(message, style: _MeasureStyle.hint),
        const SizedBox(height: 4),
        TextButton(onPressed: onCancel, child: const Text('Batal')),
      ],
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.result, required this.onAgain});

  final MeasureResult result;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    String fmt(double? v, String unit, {int digits = 1}) =>
        v == null ? '--' : '${v.toStringAsFixed(digits)} $unit';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              result.bpm > 0 ? '${result.bpm}' : '--',
              style: _MeasureStyle.bigValue,
            ),
            const SizedBox(width: 6),
            const Text('BPM', style: _MeasureStyle.unit),
            const Spacer(),
            Text(_clock(result.time), style: _MeasureStyle.hint),
          ],
        ),
        const SizedBox(height: 6),
        _row('SpO2 (perkiraan)', result.hasSpo2 ? '${result.spo2} %' : 'tidak cukup andal'),
        _row('Suhu kulit', fmt(result.skinTemp, '°C')),
        _row('Suhu ruang', fmt(result.roomTemp, '°C')),
        _row('Kelembapan', fmt(result.humidity, '%', digits: 0)),
        _row('Tekanan', fmt(result.pressure, 'hPa')),
        _row('Kualitas sinyal', '${result.quality} %'),
        const SizedBox(height: 8),
        _StartButton(label: 'Ukur lagi', onPressed: onAgain),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: _MeasureStyle.hint),
          Text(value, style: _MeasureStyle.rowValue),
        ],
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.reason, required this.onAgain});

  final String reason;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final message = reason == 'no_contact'
        ? 'Ibu jari tidak terdeteksi di sensor.'
        : 'Sinyal terlalu lemah. Tempelkan lebih pas dan jangan bergerak.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: _MeasureStyle.error),
        const SizedBox(height: 8),
        _StartButton(label: 'Coba lagi', onPressed: onAgain),
      ],
    );
  }
}

class _StartButton extends StatelessWidget {
  const _StartButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.play_arrow),
        label: Text(label),
        style: ElevatedButton.styleFrom(
          backgroundColor: _MeasureStyle.accent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

// -----------------------------------------------------------------------------
// GAYA (ubah di sini saja)
// -----------------------------------------------------------------------------

class _MeasureStyle {
  static const Color cardColor = Colors.white;
  static const Color accent = Color(0xFF2F80ED);

  static const TextStyle title =
      TextStyle(fontWeight: FontWeight.bold, fontSize: 16);
  static const TextStyle bigValue =
      TextStyle(fontWeight: FontWeight.bold, fontSize: 36);
  static const TextStyle unit = TextStyle(fontSize: 13, color: Colors.grey);
  static const TextStyle hint = TextStyle(fontSize: 12, color: Colors.grey);
  static const TextStyle rowValue =
      TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
  static const TextStyle error = TextStyle(fontSize: 13, color: Colors.redAccent);
}