import 'package:flutter/material.dart';

import '../services/bluetooth_service.dart';

/// Daftar template layar perangkat.
///  - Sakelar     : template ikut berputar saat tombol di perangkat ditekan.
///  - Ikon layar  : tampilkan template itu di perangkat sekarang juga.
///
/// Id template harus sama dengan nama di firmware (TemplateController::nameOf).
/// Widget ini berdiri sendiri; kalau sudah punya kartu template dengan
/// pratinjau sendiri, bagian logikanya (setEnabledTemplates / showTemplate)
/// bisa dipakai ulang di sana.
class TemplateListSection extends StatelessWidget {
  const TemplateListSection({super.key});

  static const List<_TemplateInfo> _catalog = [
    _TemplateInfo('clock', 'Waktu', 'Jam dan tanggal', Icons.access_time),
    _TemplateInfo('weather', 'Cuaca', 'Cuaca, angin, kualitas udara', Icons.wb_sunny_outlined),
    _TemplateInfo('environment', 'Lingkungan', 'Suhu, kelembapan, tekanan', Icons.thermostat_auto),
    _TemplateInfo('pressure', 'Tekanan & Cuaca', 'Tren tekanan dan indikasi cuaca', Icons.speed),
    _TemplateInfo('comfort', 'Kenyamanan', 'Titik embun dan suhu terasa', Icons.water_drop_outlined),
    _TemplateInfo('env_minmax', 'Min / Max', 'Nilai terendah dan tertinggi', Icons.swap_vert),
    _TemplateInfo('ir_temp', 'Suhu Kulit', 'Suhu permukaan kulit (GY-906)', Icons.device_thermostat),
    _TemplateInfo('pulse', 'Detak Jantung', 'Detak jantung dan gelombang denyut', Icons.favorite_border),
    _TemplateInfo('spot', 'Ukur Sekarang', 'Pengukuran sekali jalan dengan ibu jari', Icons.touch_app),
    _TemplateInfo('finance', 'Keuangan', 'Data keuangan', Icons.attach_money),
    _TemplateInfo('jadwal_sholat', 'Jadwal Sholat', 'Waktu sholat hari ini', Icons.mosque_outlined),
    _TemplateInfo('catface', 'Wajah', 'Animasi wajah', Icons.face),
  ];

  @override
  Widget build(BuildContext context) {
    final ble = BleService.instance;

    return AnimatedBuilder(
      animation: ble,
      builder: (context, _) {
        final connected = ble.connectedDevice != null;
        final enabled = ble.enabledTemplates;
        final listKnown = enabled.isNotEmpty; // sudah menerima daftar dari perangkat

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
                  const Icon(Icons.dashboard_customize_outlined),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Template Layar',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Muat ulang dari perangkat',
                    icon: const Icon(Icons.refresh),
                    onPressed: connected ? ble.requestTemplates : null,
                  ),
                ],
              ),
              Text(
                !connected
                    ? 'Hubungkan perangkat lewat Bluetooth dulu.'
                    : !listKnown
                        ? 'Menunggu daftar dari perangkat...'
                        : 'Pilih template yang ikut berputar saat tombol perangkat ditekan. '
                            'Ketuk ikon layar untuk menampilkannya langsung.',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 8),
              for (final info in _catalog)
                _TemplateTile(
                  info: info,
                  isCurrent: ble.currentTemplate == info.id,
                  isEnabled: enabled.contains(info.id),
                  controlsEnabled: connected && listKnown,
                  onToggle: (on) {
                    final next = {...enabled};
                    on ? next.add(info.id) : next.remove(info.id);
                    ble.setEnabledTemplates(next); // diabaikan kalau kosong
                  },
                  onShow: () => ble.showTemplate(info.id),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TemplateInfo {
  const _TemplateInfo(this.id, this.title, this.subtitle, this.icon);

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
}

class _TemplateTile extends StatelessWidget {
  const _TemplateTile({
    required this.info,
    required this.isCurrent,
    required this.isEnabled,
    required this.controlsEnabled,
    required this.onToggle,
    required this.onShow,
  });

  final _TemplateInfo info;
  final bool isCurrent;
  final bool isEnabled;
  final bool controlsEnabled;
  final ValueChanged<bool> onToggle;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: isCurrent ? const Color(0xFFE8F1FE) : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ListTile(
        dense: true,
        leading: Icon(info.icon),
        title: Text(
          info.title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(info.subtitle, style: const TextStyle(fontSize: 11)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Tampilkan di perangkat',
              icon: const Icon(Icons.cast_connected, size: 20),
              onPressed: controlsEnabled ? onShow : null,
            ),
            Switch(
              value: isEnabled,
              onChanged: controlsEnabled ? onToggle : null,
            ),
          ],
        ),
      ),
    );
  }
}