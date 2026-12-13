import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/sensor_model.dart';

/// Service untuk memindai, melakukan pairing, dan mengelola koneksi
/// perangkat Bluetooth Low Energy (BLE).
class BleService extends ChangeNotifier {
  BleService._();

  static final BleService instance = BleService._();
  static const targetDeviceName = 'PocketStatus Hafid';
  static final pocketStatusServiceUuid = Guid(
    '7b5e0001-4f4f-4f4f-8b5a-000000000001',
  );

  BluetoothAdapterState _adapterState = BluetoothAdapterState.unknown;
  List<ScanResult> _scanResults = [];
  BluetoothDevice? _connectedDevice;
  bool _isScanning = false;
  bool _isConnecting = false;
  bool _initStarted = false;

  // --- VARIABEL PENAMPUNG DATA ESP32 ---
  bool _isEspWifiConnected = false;
  String _espWifiSsid = "";
  String _espWifiIp = "";
  bool _hasEspStatus = false; // true setelah ESP membalas status minimal sekali
  List<Map<String, dynamic>> _scannedWifiList = [];
  bool _isEspScanningWifi = false;
  bool _scanFailed = false; // perangkat melaporkan scan Wi-Fi gagal

  // Getters agar bisa dibaca oleh UI
  bool get isEspWifiConnected => _isEspWifiConnected;
  String get espWifiSsid => _espWifiSsid;
  String get espWifiIp => _espWifiIp;
  bool get hasEspStatus => _hasEspStatus;
  String get wifiChangeState => _wifiChangeState;
  String get wifiChangePrevious => _wifiChangePrevious;

  SensorSnapshot? get latestSensor => _sensor;
  List<SensorSnapshot> get sensorHistory => List.unmodifiable(_sensorHistory);
  bool get isLiveOn => _isLiveOn;
  Set<String> get enabledTemplates => _enabledTemplates;
  String get currentTemplate => _currentTemplate;
  String get templateMode => _templateMode;
  bool get templateAutoAdvance => _templateAutoAdvance;
  int get templateIntervalSeconds => _templateIntervalSeconds;

  String get measureState => _measureState;
  int get measureProgress => _measureProgress;
  int get measureLiveBpm => _measureLiveBpm;
  int get measureQuality => _measureQuality;
  int get measureSecondsLeft => _measureSecondsLeft;
  String get measureFailReason => _measureFailReason;
  MeasureResult? get lastMeasure => _lastMeasure;
  List<MeasureResult> get measureResults => List.unmodifiable(_measureResults);
  List<Map<String, dynamic>> get scannedWifiList => _scannedWifiList;
  bool get isEspScanningWifi => _isEspScanningWifi;
  bool get scanFailed => _scanFailed;

  // --- KONFIGURASI UUID ESP32 ---
  final String _serviceUuid = "7b5e0001-4f4f-4f4f-8b5a-000000000001";
  final String _cmdCharacteristicUuid = "7b5e0002-4f4f-4f4f-8b5a-000000000001";
  final String _dataCharacteristicUuid = "7b5e0003-4f4f-4f4f-8b5a-000000000001";

  BluetoothCharacteristic? _cmdCharacteristic;
  BluetoothCharacteristic? _dataCharacteristic;
  StreamSubscription<List<int>>? _dataSubscription;
  Completer<Map<String, dynamic>>? _locationCommandCompleter;
  String? _locationExpectedEvent;
  String _rxBuffer = ""; // penampung JSON yang datang terpotong-potong
  int? _currentScanId; // id scan Wi-Fi yang sedang berjalan di ESP

  // --- LIVE MONITOR & TEMPLATE ---
  SensorSnapshot? _sensor;
  final List<SensorSnapshot> _sensorHistory = [];
  bool _isLiveOn = false;
  Set<String> _enabledTemplates = {};
  String _currentTemplate = "";
  String _templateMode = "auto"; // auto | manual
  bool _templateAutoAdvance = true;
  int _templateIntervalSeconds = 10;

  // --- UKUR SEKARANG (spot-check) ---
  // idle | waiting | measuring | done | failed | cancelled
  String _measureState = "idle";
  int _measureProgress = 0;
  int _measureLiveBpm = 0;
  int _measureQuality = 0;
  int _measureSecondsLeft = 0;
  String _measureFailReason = "";
  MeasureResult? _lastMeasure;
  final List<MeasureResult> _measureResults = [];

  // Hasil percobaan pindah Wi-Fi dari ESP:
  // sending | connecting | success | failed_restoring | failed_no_previous |
  // restored | restore_failed | busy
  String _wifiChangeState = "";
  String _wifiChangePrevious = "";
  String? _errorMessage;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  BluetoothAdapterState get adapterState => _adapterState;
  bool get isBluetoothOn => _adapterState == BluetoothAdapterState.on;
  List<ScanResult> get scanResults => List.unmodifiable(_scanResults);
  BluetoothDevice? get connectedDevice => _connectedDevice;
  bool get isScanning => _isScanning;
  bool get isConnecting => _isConnecting;
  String? get errorMessage => _errorMessage;

  /// Bersihkan semua data ESP32 + listener (dipanggil saat BLE putus).
  void _resetEspState() {
    _dataSubscription?.cancel();
    _dataSubscription = null;
    _locationCommandCompleter?.complete({
      'event': 'error',
      'message': 'Koneksi BLE terputus sebelum respons lokasi diterima.',
    });
    _locationCommandCompleter = null;
    _locationExpectedEvent = null;
    _cmdCharacteristic = null;
    _dataCharacteristic = null;
    _rxBuffer = "";

    _hasEspStatus = false;
    _isEspWifiConnected = false;
    _espWifiSsid = "";
    _espWifiIp = "";
    _wifiChangeState = "";
    _wifiChangePrevious = "";
    _sensor = null;
    _sensorHistory.clear();
    _isLiveOn = false;
    _enabledTemplates = {};
    _currentTemplate = "";
    _templateMode = "auto";
    _templateAutoAdvance = true;
    _templateIntervalSeconds = 10;
    _measureState = "idle";
    _measureProgress = 0;
    _measureLiveBpm = 0;
    _measureQuality = 0;
    _measureSecondsLeft = 0;
    _measureFailReason = "";
    _scannedWifiList = [];
    _isEspScanningWifi = false;
  }

  /// Inisialisasi plugin dilakukan saat pertama kali dibutuhkan supaya
  /// aplikasi tetap aman berjalan di platform yang tidak mendukung BLE
  /// (misalnya saat widget test).
  Future<bool> _initIfNeeded() async {
    if (_initStarted) return true;

    try {
      if (!await FlutterBluePlus.isSupported) return false;
    } catch (e) {
      debugPrint('Bluetooth tidak tersedia: $e');
      return false;
    }

    try {
      _subscriptions.add(
        FlutterBluePlus.adapterState.listen((state) {
          _adapterState = state;
          if (state != BluetoothAdapterState.on) {
            _scanResults = [];
          }
          notifyListeners();
        }),
      );

      _subscriptions.add(
        FlutterBluePlus.isScanning.listen((scanning) {
          _isScanning = scanning;
          notifyListeners();
        }),
      );

      _subscriptions.add(
        FlutterBluePlus.scanResults.listen((results) {
          _scanResults = List<ScanResult>.from(results)
            ..sort((a, b) => b.rssi.compareTo(a.rssi));
          if (results.any(isPocketStatusDevice)) {
            unawaited(stopScan());
            debugPrint('[BLE] Target device found; scan stopped');
          }
          notifyListeners();
        }),
      );

      FlutterBluePlus.events.onConnectionStateChanged.listen((event) {
        if (_connectedDevice != null && event.device == _connectedDevice) {
          if (event.connectionState == BluetoothConnectionState.disconnected) {
            _connectedDevice = null;
            _resetEspState();
            notifyListeners();
          }
        }
      });

      _initStarted = true;
      return true;
    } catch (e) {
      debugPrint('Gagal inisialisasi Bluetooth: $e');
      return false;
    }
  }

  Future<BluetoothAdapterState> _currentAdapterState() async {
    if (_adapterState != BluetoothAdapterState.unknown) {
      return _adapterState;
    }

    try {
      return await FlutterBluePlus.adapterState
          .firstWhere((state) => state != BluetoothAdapterState.unknown)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return _adapterState;
    }
  }

  /// Nama perangkat yang aman untuk ditampilkan.
  String deviceName(BluetoothDevice device) {
    final platformName = device.platformName.trim();
    if (platformName.isNotEmpty) return platformName;

    final advName = device.advName.trim();
    if (advName.isNotEmpty) return advName;

    return 'Perangkat tanpa nama';
  }

  bool isPocketStatusDevice(ScanResult result) {
    final advertisedName = result.advertisementData.advName.trim();
    final platformName = result.device.platformName.trim();
    final hasName =
        advertisedName == targetDeviceName || platformName == targetDeviceName;
    final hasService = result.advertisementData.serviceUuids.contains(
      pocketStatusServiceUuid,
    );
    return hasName || hasService;
  }

  /// Minta izin Bluetooth lalu mulai memindai perangkat di sekitar.
  Future<void> startScan() async {
    _errorMessage = null;
    notifyListeners();

    try {
      if (!await _initIfNeeded()) {
        _errorMessage =
            'Bluetooth tidak tersedia di platform ini atau perangkat tidak mendukung BLE.';
        notifyListeners();
        return;
      }

      if (!await _ensurePermissions()) {
        _errorMessage =
            'Izin Bluetooth ditolak. Aktifkan izin Bluetooth di pengaturan aplikasi.';
        notifyListeners();
        return;
      }

      _adapterState = await _currentAdapterState();
      if (_adapterState == BluetoothAdapterState.unauthorized) {
        _errorMessage =
            'Izin Bluetooth ditolak. Aktifkan izin Bluetooth di pengaturan aplikasi.';
        notifyListeners();
        return;
      }

      if (_adapterState == BluetoothAdapterState.unavailable) {
        _errorMessage =
            'Bluetooth tidak tersedia di perangkat ini atau perangkat tidak mendukung BLE.';
        notifyListeners();
        return;
      }

      if (!isBluetoothOn) {
        // Banner "Bluetooth mati" yang akan ditampilkan oleh dialog.
        notifyListeners();
        return;
      }

      await stopScan();
      _scanResults = [];
      notifyListeners();

      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 15),
        continuousUpdates: true,
        removeIfGone: const Duration(seconds: 8),
      );
    } catch (e) {
      _errorMessage = 'Gagal memindai perangkat: ${_friendlyError(e)}';
      notifyListeners();
    }
  }

  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {
      // Abaikan jika scan memang sudah berhenti.
    }
  }

  /// Membuka dialog sistem untuk menyalakan Bluetooth (Android).
  Future<void> turnOnBluetooth() async {
    _errorMessage = null;
    notifyListeners();

    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        await FlutterBluePlus.turnOn();
      } else {
        _errorMessage = 'Nyalakan Bluetooth secara manual dari pengaturan.';
        notifyListeners();
      }
    } catch (e) {
      _errorMessage = 'Gagal menyalakan Bluetooth: ${_friendlyError(e)}';
      notifyListeners();
    }
  }

  /// Connect ke perangkat lalu memicu proses pairing/bonding (Android).
  Future<BluetoothDevice?> pairDevice(BluetoothDevice device) async {
    _isConnecting = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await FlutterBluePlus.stopScan();

      final previousDevice = _connectedDevice;
      if (previousDevice != null) {
        try {
          debugPrint(
            '[BLE] Clearing previous connection: ${previousDevice.remoteId}',
          );
          await previousDevice.disconnect();
        } catch (error) {
          debugPrint('[BLE] Previous disconnect ignored: $error');
        }
        _resetEspState();
      }

      debugPrint('[BLE] Connecting to ${device.remoteId}');
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 25),
        // MTU besar supaya JSON daftar Wi-Fi dari ESP tidak terpotong.
        mtu: 512,
      );

      // Android: munculkan dialog pairing sistem (PIN/konfirmasi).
      // iOS tidak membutuhkan bonding manual.
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          await device.createBond(timeout: 60);
        } catch (e) {
          debugPrint('Bluetooth bonding dilewati: $e');
        }
      }

      _connectedDevice = device;

      // --- CARI SERVICE & SETUP NOTIFY ---
      try {
        final services = await device.discoverServices();
        for (final service in services) {
          if (service.uuid.toString().toLowerCase() !=
              _serviceUuid.toLowerCase()) {
            continue;
          }

          for (final char in service.characteristics) {
            final cUuid = char.uuid.toString().toLowerCase();

            if (cUuid == _cmdCharacteristicUuid.toLowerCase()) {
              _cmdCharacteristic = char;
            } else if (cUuid == _dataCharacteristicUuid.toLowerCase()) {
              _dataCharacteristic = char;

              // Batalkan listener lama supaya balasan tidak diproses dobel.
              await _dataSubscription?.cancel();
              _rxBuffer = "";

              // Pasang listener dulu, baru aktifkan notify.
              _dataSubscription = char.onValueReceived.listen(_onDataReceived);
              await char.setNotifyValue(true);
            }
          }
        }

        if (_cmdCharacteristic == null || _dataCharacteristic == null) {
          debugPrint('Characteristic ESP32 tidak ditemukan. Cek UUID.');
        }
      } catch (e) {
        debugPrint("Gagal setup characteristics: $e");
      }
      // ------------------------------------

      // Minta daftar template, status Live Monitor, dan mode template dari perangkat.
      Future(() async {
        await Future.delayed(const Duration(milliseconds: 400));
        await requestTemplates();
        await Future.delayed(const Duration(milliseconds: 300));
        await requestLiveState();
        await Future.delayed(const Duration(milliseconds: 300));
        await requestTemplateMode();
      });

      return device;
    } catch (e) {
      _errorMessage =
          'Gagal pairing dengan ${deviceName(device)}: ${_friendlyError(e)}';
      return null;
    } finally {
      _isConnecting = false;
      notifyListeners();
    }
  }

  /// Memproses data notify dari ESP32. JSON bisa datang terpotong-potong,
  /// jadi potongan digabung dulu sampai bisa di-decode.
  void _onDataReceived(List<int> value) {
    if (value.isEmpty) return;

    final chunk = utf8.decode(value, allowMalformed: true);

    // Pesan baru selalu diawali '{' -> buang sisa buffer yang rusak.
    if (chunk.trimLeft().startsWith('{')) {
      _rxBuffer = chunk;
    } else {
      _rxBuffer += chunk;
    }

    if (_rxBuffer.length > 8192) {
      _rxBuffer = "";
      return;
    }

    final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(_rxBuffer);
      if (decoded is! Map<String, dynamic>) return;
      data = decoded;
    } catch (_) {
      // Belum lengkap, tunggu potongan berikutnya.
      return;
    }

    debugPrint("Balasan ESP32: $_rxBuffer");
    _rxBuffer = "";

    final event = data['event'];

    if (event == _locationExpectedEvent ||
        (event == 'error' && _locationCommandCompleter != null)) {
      _locationCommandCompleter?.complete(data);
    }

    if (event == 'status') {
      // {"event":"status","state":"idle","wifi_connected":true,
      //  "ssid":"Biznet","ip":"192.168.1.12","scan_id":1}
      _isEspWifiConnected = data['wifi_connected'] == true;
      _espWifiSsid = (data['ssid'] ?? "").toString();
      _espWifiIp = (data['ip'] ?? "").toString();
      _hasEspStatus = true;
      notifyListeners();
    } else if (event == 'scan_start') {
      // {"event":"scan_start","scan_id":1}
      _currentScanId = (data['scan_id'] as num?)?.toInt();
      _scannedWifiList = [];
      _isEspScanningWifi = true;
      _scanFailed = false;
      notifyListeners();
    } else if (event == 'wifi_result') {
      // ESP mengirim satu jaringan per notifikasi:
      // {"event":"wifi_result","scan_id":1,"index":0,"total":8,
      //  "ssid":"Kosan","rssi":-50,"channel":6,"security":"WPA2_PSK"}
      final scanId = (data['scan_id'] as num?)?.toInt();
      if (_currentScanId != null && scanId != _currentScanId) return;

      final security = (data['security'] ?? "").toString();
      _scannedWifiList = [
        ..._scannedWifiList,
        {
          'ssid': (data['ssid'] ?? "").toString(),
          'rssi': data['rssi'],
          'channel': data['channel'],
          'secure': security != 'OPEN',
        },
      ];
      notifyListeners();
    } else if (event == 'scan_complete') {
      _isEspScanningWifi = false;
      notifyListeners();
    } else if (event == 'wifi_connecting') {
      // ESP menerima perintah ganti Wi-Fi dan mulai mencoba.
      _wifiChangeState = 'connecting';
      notifyListeners();
    } else if (event == 'wifi_change') {
      // {"event":"wifi_change","state":"success","ssid":"Baru","previous_ssid":"Lama"}
      _wifiChangeState = (data['state'] ?? "").toString();
      _wifiChangePrevious = (data['previous_ssid'] ?? "").toString();
      notifyListeners();
    } else if (event == 'sensor_data') {
      final snapshot = SensorSnapshot.fromJson(data);
      _sensor = snapshot;
      _sensorHistory.add(snapshot);
      if (_sensorHistory.length > 600) {
        _sensorHistory.removeAt(0); // simpan ±10 menit terakhir
      }
      notifyListeners();
    } else if (event == 'live_state') {
      _isLiveOn = data['on'] == true;
      if (!_isLiveOn) _sensor = null;
      notifyListeners();
    } else if (event == 'templates') {
      final list = data['enabled'];
      _enabledTemplates =
          list is List ? list.map((e) => e.toString()).toSet() : {};
      _currentTemplate = (data['current'] ?? "").toString();
      notifyListeners();
    } else if (event == 'template_mode') {
      final mode = (data['mode'] ?? '').toString();
      if (mode == 'auto' || mode == 'manual') {
        _templateMode = mode;
      }
      if (data['auto_advance'] is bool) {
        _templateAutoAdvance = data['auto_advance'] as bool;
      } else {
        _templateAutoAdvance = _templateMode == 'auto';
      }
      final interval = data['interval_seconds'];
      if (interval is num && interval > 0) {
        _templateIntervalSeconds = interval.toInt();
      }
      notifyListeners();
    } else if (event == 'measure') {
      final state = (data['state'] ?? "").toString();
      _measureState = state;

      if (state == 'waiting') {
        _measureProgress = 0;
        _measureLiveBpm = 0;
        _measureQuality = 0;
      } else if (state == 'measuring') {
        _measureProgress = (data['progress'] as num?)?.toInt() ?? _measureProgress;
        _measureLiveBpm = (data['bpm'] as num?)?.toInt() ?? 0;
        _measureQuality = (data['q'] as num?)?.toInt() ?? 0;
        _measureSecondsLeft = (data['left'] as num?)?.toInt() ?? 0;
      } else if (state == 'done') {
        _measureProgress = 100;
        final result = MeasureResult.fromJson(data);
        _lastMeasure = result;
        _measureResults.insert(0, result);
      } else if (state == 'failed') {
        _measureFailReason = (data['reason'] ?? "").toString();
      }
      notifyListeners();
    } else if (event == 'error') {
      final code = (data['code'] ?? "").toString();
      _errorMessage =
          (data['message'] ?? 'ESP error: $code').toString();
      // Error yang menghentikan scan -> jangan loading terus.
      if (code == 'scan_failed' ||
          code == 'scan_start_failed' ||
          code == 'mtu_too_small') {
        _isEspScanningWifi = false;
        _scanFailed = true;
      }
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    final device = _connectedDevice;
    if (device == null) {
      debugPrint('[BLE] Disconnect skipped: no connected device');
      return;
    }

    debugPrint('[BLE] Disconnect requested: ${device.remoteId}');
    try {
      await device.disconnect();
      debugPrint('[BLE] Disconnect call completed: ${device.remoteId}');
    } catch (error) {
      debugPrint('[BLE] Disconnect failed: $error');
    }

    _connectedDevice = null;
    _resetEspState();
    notifyListeners();
  }

  Future<bool> _ensurePermissions() async {
    if (kIsWeb) return true;

    if (defaultTargetPlatform == TargetPlatform.android) {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
      ].request();

      final scanGranted =
          statuses[Permission.bluetoothScan]?.isGranted ?? false;
      final connectGranted =
          statuses[Permission.bluetoothConnect]?.isGranted ?? false;

      if (scanGranted && connectGranted) return true;

      // Android 11 dan versi lama dapat membutuhkan lokasi untuk BLE scan.
      final locationStatus = await Permission.locationWhenInUse.request();
      return locationStatus.isGranted;
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final status = await Permission.bluetooth.request();
      return status.isGranted || status.isLimited;
    }

    return true;
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('android-only')) {
      return 'Fitur ini hanya tersedia di Android.';
    }
    return text.replaceFirst('FlutterBluePlusException: ', '');
  }

  /// Fungsi untuk mengirim perintah JSON ke ESP32
  Future<bool> sendJsonCommand(String jsonString) async {
    if (_cmdCharacteristic == null) {
      _errorMessage = "Koneksi ke perangkat belum sempurna.";
      notifyListeners();
      return false;
    }

    try {
      // Ubah teks JSON menjadi byte (UTF-8) sebelum dikirim
      final bytes = utf8.encode(jsonString);
      // Kirim ke Characteristic 0002 (Write)
      await _cmdCharacteristic!.write(bytes, withoutResponse: false);
      return true;
    } catch (e) {
      _errorMessage = 'Gagal mengirim perintah: ${_friendlyError(e)}';
      notifyListeners();
      return false;
    }
  }

  /// Meminta ESP32 mengirimkan status koneksinya saat ini
  Future<void> checkEspStatus() async {
    await sendJsonCommand('{"action": "get_status"}');
  }

  /// Menyuruh ESP32 memindai jaringan Wi-Fi di sekitar
  Future<void> scanEspWifi() async {
    _isEspScanningWifi = true;
    _scanFailed = false;
    _scannedWifiList = []; // Bersihkan daftar lama
    notifyListeners();

    final ok = await sendJsonCommand('{"action": "scan_wifi"}');
    if (!ok) {
      _isEspScanningWifi = false;
      notifyListeners();
    }
  }

  /// Mengirim kredensial Wi-Fi baru ke ESP32
  Future<void> connectEspToWifi(String ssid, String password) async {
    // Hapus hasil percobaan sebelumnya supaya tidak terbaca sebagai hasil baru.
    _wifiChangeState = 'sending';
    _wifiChangePrevious = "";
    notifyListeners();

    // jsonEncode otomatis meng-escape karakter spesial (", \, dll).
    final payload = jsonEncode({
      "action": "set_wifi",
      "ssid": ssid,
      "pass": password,
    });
    await sendJsonCommand(payload);
  }

  Future<Map<String, dynamic>> getWeatherLocation() {
    return _sendLocationCommand({
      'action': 'get_location',
    }, expectedEvent: 'location');
  }

  Future<Map<String, dynamic>> setWeatherLocation({
    required double latitude,
    required double longitude,
    required String name,
  }) {
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      throw ArgumentError.value(
        latitude,
        'latitude',
        'Harus berada di -90..90.',
      );
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      throw ArgumentError.value(
        longitude,
        'longitude',
        'Harus berada di -180..180.',
      );
    }

    final normalizedName = name.trim();
    if (utf8.encode(normalizedName).length > 31) {
      throw ArgumentError.value(
        name,
        'name',
        'Nama lokasi maksimal 31 byte UTF-8.',
      );
    }

    return _sendLocationCommand({
      'action': 'set_location',
      'lat': latitude,
      'lon': longitude,
      if (normalizedName.isNotEmpty) 'name': normalizedName,
    }, expectedEvent: 'location_updated');
  }

  Future<Map<String, dynamic>> _sendLocationCommand(
    Map<String, dynamic> command, {
    required String expectedEvent,
  }) async {
    if (_locationCommandCompleter != null) {
      throw StateError('Perintah lokasi sebelumnya masih diproses.');
    }

    final completer = Completer<Map<String, dynamic>>();
    _locationCommandCompleter = completer;
    _locationExpectedEvent = expectedEvent;

    try {
      final sent = await sendJsonCommand(jsonEncode(command));
      if (!sent) {
        throw StateError(_errorMessage ?? 'Gagal mengirim perintah lokasi.');
      }

      final response = await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () => throw TimeoutException(
          'Perangkat tidak membalas perintah lokasi dalam 20 detik.',
        ),
      );
      if (response['event'] == 'error') {
        final message = (response['message'] ?? response['code'] ?? 'Error')
            .toString();
        throw StateError(message);
      }
      return response;
    } finally {
      if (identical(_locationCommandCompleter, completer)) {
        _locationCommandCompleter = null;
        _locationExpectedEvent = null;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // LIVE MONITOR & TEMPLATE
  // ---------------------------------------------------------------------------

  /// Nyalakan/matikan pengiriman data sensor real time dari ESP32.
  Future<void> setLiveMonitor(bool on) async {
    _isLiveOn = on;
    if (!on) _sensor = null;
    notifyListeners();
    await sendJsonCommand(jsonEncode({"action": "set_live", "on": on}));
  }

  Future<void> requestLiveState() async {
    await sendJsonCommand('{"action": "get_live"}');
  }

  Future<void> requestTemplates() async {
    await sendJsonCommand('{"action": "get_templates"}');
  }

  /// Tentukan template mana yang ikut putaran tombol di perangkat.
  Future<void> setEnabledTemplates(Set<String> ids) async {
    if (ids.isEmpty) return; // minimal satu template aktif
    _enabledTemplates = {...ids};
    notifyListeners();
    await sendJsonCommand(
      jsonEncode({"action": "set_templates", "enabled": ids.toList()}),
    );
  }

  /// Tampilkan template tertentu di layar perangkat sekarang juga.
  Future<void> showTemplate(String id) async {
    _currentTemplate = id;
    notifyListeners();
    await sendJsonCommand(jsonEncode({"action": "set_template", "id": id}));
  }

  /// Baca mode putar template dari perangkat (auto/manual).
  Future<void> requestTemplateMode() async {
    await sendJsonCommand('{"action": "get_template_mode"}');
  }

  /// Atur mode putar template di perangkat.
  /// mode: "auto" atau "manual".
  Future<void> setTemplateMode(String mode) async {
    final normalized = mode == 'manual' ? 'manual' : 'auto';
    _templateMode = normalized;
    _templateAutoAdvance = normalized == 'auto';
    notifyListeners();
    await sendJsonCommand(
      jsonEncode({"action": "set_template_mode", "mode": normalized}),
    );
  }

  /// Mulai pengukuran sekali jalan ("Ukur sekarang") di perangkat.
  Future<void> startMeasure() async {
    _measureState = "waiting";
    _measureProgress = 0;
    _measureLiveBpm = 0;
    _measureQuality = 0;
    _measureFailReason = "";
    notifyListeners();
    await sendJsonCommand('{"action": "start_measure"}');
  }

  Future<void> cancelMeasure() async {
    await sendJsonCommand('{"action": "cancel_measure"}');
  }
}
