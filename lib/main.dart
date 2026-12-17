import 'dart:async';
import 'package:flutter/material.dart';

import 'services/api_service.dart';
import 'services/bluetooth_service.dart'; // Import BLE Service yang baru kita perbaiki

import 'models/cuaca_model.dart';
import 'models/finance_model.dart';
import 'models/sholat_model.dart';
import 'models/sport_model.dart';

import 'widgets/header_widget.dart';
import 'widgets/connection_cards.dart';
import 'widgets/device_dialog.dart';
import 'widgets/wifi_dialog.dart';
import 'widgets/weather_location_dialog.dart';
import 'widgets/template_cards.dart';
import 'widgets/live_sensor_cards.dart';
import 'widgets/measure_card.dart';
import 'widgets/sensor_previews.dart';
import 'widgets/sensor_detail_page.dart';

void main() {
  runApp(const PocketStatusApp());
}

class PocketStatusApp extends StatelessWidget {
  const PocketStatusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Pocket Status',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
        fontFamily: 'Sans-Serif',
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F80ED)),
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      ),
      home: const DashboardScreen(),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  CuacaModel? cuacaData;
  FinanceModel? financeData;
  SholatModel? sholatData;
  SportModel? sportData;
  bool isLoading = true;

  // --- LOGIKA STATE & ROTASI TEMPLATE ---
  // Menyimpan status aktif/nonaktif setiap template.
  // Urutan di sini = urutan rotasi, dan sama dengan urutan tombol di perangkat.
  Map<String, bool> activeTemplates = {
    'clock': true,
    'weather': false,
    'environment': false, // suhu, kelembapan, tekanan (BME280)
    'pressure': false, // tekanan + tren/indikasi cuaca
    'comfort': false, // titik embun, suhu terasa
    'env_minmax': false, // nilai terendah/tertinggi
    'ir_temp': false, // suhu kulit (GY-906)
    'pulse': false, // detak jantung (MAX30102)
    'finance': false,
    'jadwal_sholat': false,
    'catface': false, // Ganti sport jadi catface agar sesuai C++ ESP32
  };

  Timer? _rotationTimer;
  int _currentRotationIndex = 0;

  // Rotasi ditahan selama / sesaat setelah pengukuran "Ukur Sekarang",
  // supaya layar perangkat tidak dipindah di tengah pengukuran.
  DateTime _holdRotationUntil = DateTime.fromMillisecondsSinceEpoch(0);

  // Daftar template aplikasi baru dikirim ke perangkat sekali per koneksi.
  bool _templatesSynced = false;

  // Pengaturan tampilan beranda.
  bool _showLiveMonitor = true;
  bool _autoSlideTemplates = true;

  @override
  void initState() {
    super.initState();
    loadAllData();
    _startRotationTimer(); // Mulai timer saat aplikasi dibuka
    BleService.instance.addListener(_onBleChanged);
  }

  @override
  void dispose() {
    BleService.instance.removeListener(_onBleChanged);
    _rotationTimer?.cancel(); // Matikan timer jika aplikasi ditutup
    super.dispose();
  }

  Future<void> loadAllData() async {
    setState(() => isLoading = true);
    final results = await Future.wait([
      ApiService.fetchCuaca(),
      ApiService.fetchFinance(),
      ApiService.fetchSholat(),
      ApiService.fetchSport(),
    ]);

    setState(() {
      cuacaData = results[0] as CuacaModel?;
      financeData = results[1] as FinanceModel?;
      sholatData = results[2] as SholatModel?;
      sportData = results[3] as SportModel?;
      isLoading = false;
    });
  }

  // Menjalankan rotasi setiap 10 detik
  void _startRotationTimer() {
    _rotationTimer?.cancel();
    if (!_autoSlideTemplates) return;
    // Jika perangkat terhubung, mode slide dikendalikan perangkat (protokol BLE).
    if (BleService.instance.connectedDevice != null) return;
    _rotationTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      _rotateToNextTemplate();
    });
  }

  void _rotateToNextTemplate() {
    if (!_autoSlideTemplates) return;
    final ble = BleService.instance;

    // Tahan rotasi selama pengukuran berjalan, dan 30 detik sesudahnya
    // supaya hasil di layar perangkat sempat terbaca.
    final measuring =
        ble.measureState == 'waiting' || ble.measureState == 'measuring';
    if (measuring) {
      _holdRotationUntil = DateTime.now().add(const Duration(seconds: 30));
      return;
    }
    if (DateTime.now().isBefore(_holdRotationUntil)) {
      return;
    }

    // Ambil daftar ID template yang posisinya "ON"
    final activeIds = activeTemplates.entries
        .where((entry) => entry.value)
        .map((entry) => entry.key)
        .toList();

    if (activeIds.isEmpty) {
      // Jika semua tombol dimatikan, paksa layar ESP32 jadi Idle Face (Kucing)
      ble.sendJsonCommand('{"action": "set_template", "id": "idle"}');
      return;
    }

    // Geser index ke template berikutnya
    _currentRotationIndex = (_currentRotationIndex + 1) % activeIds.length;
    String nextId = activeIds[_currentRotationIndex];

    // Tembak perintah ke ESP32
    ble.sendJsonCommand('{"action": "set_template", "id": "$nextId"}');
  }

  // Fungsi saat tombol switch digeser oleh user
  void _toggleTemplate(String id, bool value) {
    setState(() {
      activeTemplates[id] = value;
    });

    // Samakan daftar putaran tombol di perangkat dengan switch di aplikasi.
    _syncDeviceTemplates();

    // Jika user menyalakan suatu layar, paksa ESP32 untuk langsung menampilkannya detik itu juga
    if (value) {
      BleService.instance.sendJsonCommand(
        '{"action": "set_template", "id": "$id"}',
      );
    }
  }

  // Kirim daftar template aktif ke perangkat, supaya tombol BOOT di perangkat
  // hanya memutar template yang di-ON-kan di aplikasi.
  void _syncDeviceTemplates() {
    final ids = activeTemplates.entries
        .where((entry) => entry.value)
        .map((entry) => entry.key)
        .toSet();

    // "Ukur Sekarang" (spot) bukan layar rotasi, tapi selalu bisa dijangkau
    // lewat tombol di perangkat (model "pocket": genggam lalu ukur).
    ids.add('spot');

    BleService.instance.setEnabledTemplates(ids);
  }

  // Dipanggil setiap data BLE berubah. Begitu perangkat membalas daftar
  // template setelah koneksi, saat itulah jalur komunikasi sudah siap, jadi
  // daftar dari aplikasi dikirim sekali.
  void _onBleChanged() {
    final ble = BleService.instance;

    if (ble.connectedDevice == null) {
      _templatesSynced = false;
      // Saat terputus, jalankan rotasi lokal bila mode otomatis aktif.
      if (_autoSlideTemplates &&
          (_rotationTimer == null || !_rotationTimer!.isActive)) {
        _startRotationTimer();
      }
      return;
    }

    if (!_templatesSynced && ble.enabledTemplates.isNotEmpty) {
      _templatesSynced = true;
      _syncDeviceTemplates();
    }

    // Sinkronkan mode slide template dari notifikasi perangkat.
    final deviceAuto = ble.templateMode == 'auto';
    if (deviceAuto != _autoSlideTemplates) {
      setState(() {
        _autoSlideTemplates = deviceAuto;
      });
      if (deviceAuto) {
        _startRotationTimer();
      } else {
        _rotationTimer?.cancel();
      }
    }
  }

  void _openSettingsDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AnimatedBuilder(
              animation: BleService.instance,
              builder: (context, _) {
                final ble = BleService.instance;
                final connected = ble.connectedDevice != null;
                final autoSlide = connected
                    ? ble.templateMode == 'auto'
                    : _autoSlideTemplates;

                return AlertDialog(
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  titlePadding: const EdgeInsets.fromLTRB(20, 20, 12, 0),
                  contentPadding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                  title: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Pengaturan',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tutup',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwitchListTile.adaptive(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        title: const Text(
                          'Live Monitor',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Tampilkan detail live monitor di halaman awal',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: _showLiveMonitor,
                        activeThumbColor: const Color(0xFF2F80ED),
                        onChanged: (value) {
                          setState(() {
                            _showLiveMonitor = value;
                          });
                          setDialogState(() {});
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile.adaptive(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        title: const Text(
                          'Slide Template Otomatis',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          connected
                              ? 'Mode perangkat: ${autoSlide ? 'otomatis' : 'manual'} (${ble.templateIntervalSeconds} dtk).'
                              : 'Putar template layar secara otomatis. Matikan untuk mode manual.',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: autoSlide,
                        activeThumbColor: const Color(0xFF2F80ED),
                        onChanged: (value) {
                          setState(() {
                            _autoSlideTemplates = value;
                          });
                          setDialogState(() {});
                          if (connected) {
                            ble.setTemplateMode(value ? 'auto' : 'manual');
                          } else {
                            if (value) {
                              _startRotationTimer();
                            } else {
                              _rotationTimer?.cancel();
                            }
                          }
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        leading: const Icon(
                          Icons.location_on_outlined,
                          color: Color(0xFF2F80ED),
                        ),
                        title: const Text(
                          'Lokasi Cuaca',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Ambil koordinat dari GPS dan atur lokasi perangkat',
                          style: TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => const WeatherLocationDialog(),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
  // --------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: loadAllData,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: 20.0,
              vertical: 12.0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                HeaderWidget(onSettingsTap: _openSettingsDialog),
                const SizedBox(height: 24),

                ConnectionCards(
                  onDeviceTap: () => showDialog(
                    context: context,
                    builder: (_) => const DeviceDialog(),
                  ),
                  onWifiTap: () => showDialog(
                    context: context,
                    builder: (_) => const WifiDialog(),
                  ),
                ),
                const SizedBox(height: 20),

                // Data sensor real time + pengukuran sekali jalan
                if (_showLiveMonitor) ...[
                  const LiveMonitorSection(),
                  const SizedBox(height: 16),
                ],
                const MeasureCard(),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SensorDetailPage()),
                  ),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.history, color: Colors.black87),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Riwayat Sensor',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                'Lihat rekaman dan statistik pengukuran',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: Colors.grey),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 28),

                Row(
                  children: const [
                    Icon(
                      Icons.dashboard_customize_outlined,
                      size: 20,
                      color: Colors.black87,
                    ),
                    SizedBox(width: 8),
                    Text(
                      "Konfigurasi Template",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(40.0),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else ...[
                  TemplateCardWrapper(
                    title: "Waktu",
                    subtitle: "Menampilkan waktu dan tanggal",
                    displayWidget: buildTemplate1(cuacaData, sholatData),
                    isEnabled: activeTemplates['clock']!,
                    onToggle: (val) => _toggleTemplate('clock', val),
                  ),
                  TemplateCardWrapper(
                    title: "Cuaca & Air Quality",
                    subtitle: "Suhu, Kelembaban, dan AQI real-time",
                    displayWidget: buildTemplate2(cuacaData),
                    isEnabled: activeTemplates['weather']!,
                    onToggle: (val) => _toggleTemplate('weather', val),
                  ),
                  TemplateCardWrapper(
                    title: "Lingkungan",
                    subtitle: "Suhu, kelembapan, dan tekanan udara sekitar",
                    displayWidget: const SensorPreview(
                      SensorPreviewKind.environment,
                    ),
                    isEnabled: activeTemplates['environment']!,
                    onToggle: (val) => _toggleTemplate('environment', val),
                  ),
                  TemplateCardWrapper(
                    title: "Tekanan & Cuaca",
                    subtitle: "Tekanan udara, tren 3 jam, dan indikasi cuaca",
                    displayWidget: const SensorPreview(
                      SensorPreviewKind.pressure,
                    ),
                    isEnabled: activeTemplates['pressure']!,
                    onToggle: (val) => _toggleTemplate('pressure', val),
                  ),
                  TemplateCardWrapper(
                    title: "Kenyamanan",
                    subtitle: "Titik embun dan suhu terasa",
                    displayWidget: const SensorPreview(
                      SensorPreviewKind.comfort,
                    ),
                    isEnabled: activeTemplates['comfort']!,
                    onToggle: (val) => _toggleTemplate('comfort', val),
                  ),
                  TemplateCardWrapper(
                    title: "Min / Max",
                    subtitle:
                        "Nilai terendah dan tertinggi sejak perangkat menyala",
                    displayWidget: const SensorPreview(
                      SensorPreviewKind.minMax,
                    ),
                    isEnabled: activeTemplates['env_minmax']!,
                    onToggle: (val) => _toggleTemplate('env_minmax', val),
                  ),
                  TemplateCardWrapper(
                    title: "Suhu Kulit",
                    subtitle: "Suhu permukaan kulit dari sensor GY-906",
                    displayWidget: const SensorPreview(
                      SensorPreviewKind.skinTemp,
                    ),
                    isEnabled: activeTemplates['ir_temp']!,
                    onToggle: (val) => _toggleTemplate('ir_temp', val),
                  ),
                  TemplateCardWrapper(
                    title: "Detak Jantung",
                    subtitle:
                        "Detak jantung dan SpO2 (perkiraan) dari MAX30102",
                    displayWidget: const SensorPreview(SensorPreviewKind.pulse),
                    isEnabled: activeTemplates['pulse']!,
                    onToggle: (val) => _toggleTemplate('pulse', val),
                  ),
                  TemplateCardWrapper(
                    title: "Pasar Finansial",
                    subtitle: "Kurs USD, Harga Emas, & Bitcoin",
                    displayWidget: buildTemplate3(financeData),
                    isEnabled: activeTemplates['finance']!,
                    onToggle: (val) => _toggleTemplate('finance', val),
                  ),
                  TemplateCardWrapper(
                    title: "Jadwal Sholat",
                    subtitle: "Countdown & Jadwal Sholat Otomatis",
                    displayWidget: buildTemplate4(sholatData),
                    isEnabled: activeTemplates['jadwal_sholat']!,
                    onToggle: (val) => _toggleTemplate('jadwal_sholat', val),
                  ),
                  // Menggunakan Widget Sport untuk mengaktifkan muka kucing di ESP32
                  TemplateCardWrapper(
                    title: "Mode Idle (Wajah Kucing)",
                    subtitle: "Animasi default saat santai",
                    displayWidget: buildTemplate5(sportData),
                    isEnabled: activeTemplates['catface']!,
                    onToggle: (val) => _toggleTemplate('catface', val),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
