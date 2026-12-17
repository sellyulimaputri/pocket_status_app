import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/sensor_model.dart';
import '../services/bluetooth_service.dart';
import '../services/api_service.dart';

/// Halaman detail sensor: detak jantung, suhu kulit, dan kondisi lingkungan,
/// lengkap dengan grafik beberapa menit terakhir (riwayat sementara di memori).
class SensorDetailPage extends StatefulWidget {
  const SensorDetailPage({super.key});

  @override
  State<SensorDetailPage> createState() => _SensorDetailPageState();
}

class _SensorDetailPageState extends State<SensorDetailPage> {
  final RecordsApiService _api = RecordsApiService();
  final List<SensorRecord> _records = [];
  RecordStats? _stats7;
  RecordStats? _stats30;
  int _pendingCount = 0;
  int? _nextCursor;
  String? _tag;
  bool _qualityOnly = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reloadHistory(syncFirst: true);
  }

  Future<void> _reloadHistory({bool syncFirst = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (syncFirst) {
        await _api.syncPendingRecords();
      }
      final quality = _qualityOnly ? 'baik' : null;
      final results = await Future.wait([
        _api.fetchRecords(limit: 20, tag: _tag, quality: quality),
        _api.fetchStats(days: 7, tag: _tag, quality: quality),
        _api.fetchStats(days: 30, tag: _tag, quality: quality),
      ]);
      if (!mounted) return;
      setState(() {
        _records
          ..clear()
          ..addAll((results[0] as RecordsPage).items);
        _nextCursor = (results[0] as RecordsPage).nextCursor;
        _stats7 = results[1] as RecordStats;
        _stats30 = results[2] as RecordStats;
      });
      await _refreshPendingCount();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshPendingCount() async {
    final count = await _api.getPendingCount();
    if (mounted) setState(() => _pendingCount = count);
  }

  Future<void> _sync() async {
    setState(() => _loading = true);
    await _api.syncPendingRecords();
    await _reloadHistory();
  }

  Future<void> _loadMore() async {
    if (_nextCursor == null) return;
    try {
      final page = await _api.fetchRecords(
        limit: 20,
        before: _nextCursor,
        tag: _tag,
        quality: _qualityOnly ? 'baik' : null,
      );
      if (!mounted) return;
      setState(() {
        _records.addAll(page.items);
        _nextCursor = page.nextCursor;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _delete(SensorRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus riwayat?'),
        content: Text(record.id),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final deleted = await _api.deleteRecord(record.id);
    if (!mounted) return;
    if (!deleted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Gagal menghapus riwayat')));
      return;
    }
    await _reloadHistory();
  }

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

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (ble.connectedDevice != null &&
                  ble.isLiveOn &&
                  latest != null) ...[
                _heartSection(latest, history),
                const SizedBox(height: 12),
                _skinSection(latest, history),
                const SizedBox(height: 12),
                _envSection(latest),
                const SizedBox(height: 12),
              ],
              _cloudHistorySection(),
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

  Widget _cloudHistorySection() {
    String fmt(double? value) =>
        value == null ? '-' : value.toStringAsFixed(value % 1 == 0 ? 0 : 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Riwayat cloud',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              onPressed: () => _reloadHistory(syncFirst: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_pendingCount > 0)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4CC),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text('$_pendingCount rekaman menunggu sinkronisasi'),
                ),
                TextButton(
                  onPressed: _loading ? null : _sync,
                  child: const Text('Sync sekarang'),
                ),
              ],
            ),
          ),
        Row(
          children: [
            Expanded(child: _statCard('7 hari', _stats7, fmt)),
            const SizedBox(width: 8),
            Expanded(child: _statCard('30 hari', _stats30, fmt)),
          ],
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final tag in const [
                'umum',
                'istirahat',
                'aktivitas',
                'cek_demam',
                'indoor',
                'outdoor',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(tag),
                    selected: _tag == tag,
                    onSelected: (selected) {
                      setState(() => _tag = selected ? tag : null);
                      _reloadHistory();
                    },
                  ),
                ),
            ],
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Hanya sinyal baik'),
          value: _qualityOnly,
          onChanged: (value) {
            setState(() => _qualityOnly = value);
            _reloadHistory();
          },
        ),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_error != null)
          Text(_error!, style: const TextStyle(color: Colors.redAccent))
        else ...[
          for (final record in _records) _recordCard(record),
          if (_nextCursor != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: _loadMore,
                child: const Text('Muat lagi'),
              ),
            ),
        ],
      ],
    );
  }

  Widget _statCard(
    String title,
    RecordStats? stats,
    String Function(double?) fmt,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('Total: ${stats?.totalRecords ?? 0}'),
          Text('BPM: ${fmt(stats?.bpmAvg)}'),
          Text('SpO2: ${fmt(stats?.spo2Avg)}'),
          Text('Suhu: ${fmt(stats?.skinTempAvg)}'),
        ],
      ),
    );
  }

  Widget _recordCard(SensorRecord record) {
    final local = record.recordedAtLocal;
    final time =
        '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  time,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                tooltip: 'Hapus',
                onPressed: () => _delete(record),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          Text(
            'BPM ${record.bpmAvg?.toStringAsFixed(1) ?? '-'}'
            '  |  SpO2 ${record.spo2Avg?.toStringAsFixed(1) ?? '-'}%',
          ),
          Text(
            'Suhu ${record.skinTempC?.toStringAsFixed(1) ?? '-'} °C'
            '  |  ${record.tag}',
          ),
          if (record.note != null && record.note!.isNotEmpty)
            Text(record.note!, style: const TextStyle(color: Colors.grey)),
        ],
      ),
    );
  }

  Widget _heartSection(SensorSnapshot latest, List<SensorSnapshot> history) {
    final bpmValues = history
        .map((s) => s.hasHeartRate ? s.bpm.toDouble() : null)
        .toList();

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
        _InfoRow(
          'SpO2 (perkiraan)',
          latest.hasSpo2 ? '${latest.spo2} %' : '--',
        ),
        _InfoRow(
          'Kualitas sinyal',
          latest.contact ? '${latest.quality} %' : '--',
        ),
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
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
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
  const _BigValue({
    required this.value,
    required this.unit,
    required this.note,
  });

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
            Text(
              unit,
              style: const TextStyle(fontSize: 14, color: Colors.grey),
            ),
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

    _drawText(
      canvas,
      '${maxV.toStringAsFixed(1)} $unit',
      const Offset(0, 0),
      Colors.grey,
    );
    _drawText(
      canvas,
      '${minV.toStringAsFixed(1)} $unit',
      Offset(0, size.height - 12),
      Colors.grey,
    );
  }

  void _drawText(Canvas canvas, String text, Offset offset, Color textColor) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: 10, color: textColor),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _LinePainter oldDelegate) => true;
}
