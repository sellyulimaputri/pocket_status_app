import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../services/bluetooth_service.dart';

class WeatherLocationDialog extends StatefulWidget {
  const WeatherLocationDialog({super.key});

  @override
  State<WeatherLocationDialog> createState() => _WeatherLocationDialogState();
}

class _WeatherLocationDialogState extends State<WeatherLocationDialog> {
  final BleService _ble = BleService.instance;
  final Geocoding _geocoding = Geocoding(locale: const Locale('id', 'ID'));
  final _formKey = GlobalKey<FormState>();
  final _latitudeController = TextEditingController();
  final _longitudeController = TextEditingController();
  final _nameController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _gettingGps = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initializeLocation());
  }

  @override
  void dispose() {
    _latitudeController.dispose();
    _longitudeController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _initializeLocation() async {
    if (_ble.connectedDevice != null) {
      try {
        final location = await _ble.getWeatherLocation();
        if (!mounted) return;
        _latitudeController.text = location['lat']?.toString() ?? '';
        _longitudeController.text = location['lon']?.toString() ?? '';
        _nameController.text = location['name']?.toString() ?? '';
      } catch (error) {
        if (!mounted) return;
        _setMessage(_friendlyError(error), isError: true);
      }
    }

    await _fetchGpsLocation();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _fetchGpsLocation() async {
    setState(() {
      _gettingGps = true;
      _message = null;
    });

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Layanan lokasi/GPS belum aktif di perangkat.');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        throw StateError(
          'Izin lokasi ditolak. Izinkan akses lokasi untuk Pocket Status.',
        );
      }
      if (permission == LocationPermission.deniedForever) {
        throw StateError(
          'Izin lokasi ditolak permanen. Aktifkan izin lokasi melalui pengaturan aplikasi.',
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      _latitudeController.text = position.latitude.toStringAsFixed(6);
      _longitudeController.text = position.longitude.toStringAsFixed(6);
      _nameController.clear();

      try {
        final placemarks = await _geocoding.placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        final locationName = _locationName(placemarks);
        if (locationName != null) {
          _nameController.text = locationName;
          _setMessage(
            'Lokasi terdeteksi: $locationName. Tekan Simpan untuk mengirim ke perangkat.',
          );
        } else {
          _setMessage(
            'Koordinat GPS didapat, tetapi nama lokasi tidak tersedia. '
            'Isi nama secara manual atau lanjutkan dengan nama default.',
          );
        }
      } catch (_) {
        if (!mounted) return;
        _setMessage(
          'Koordinat GPS didapat, tetapi nama lokasi tidak dapat ditentukan. '
          'Isi nama secara manual atau lanjutkan dengan nama default.',
        );
      }
    } catch (error) {
      if (!mounted) return;
      _setMessage(_friendlyError(error), isError: true);
    } finally {
      if (mounted) setState(() => _gettingGps = false);
    }
  }

  Future<void> _saveLocation() async {
    if (_saving ||
        _ble.connectedDevice == null ||
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _saving = true;
      _message = null;
    });

    try {
      final response = await _ble.setWeatherLocation(
        latitude: double.parse(_latitudeController.text.trim()),
        longitude: double.parse(_longitudeController.text.trim()),
        name: _nameController.text,
      );
      if (!mounted) return;
      _latitudeController.text = response['lat']?.toString() ?? '';
      _longitudeController.text = response['lon']?.toString() ?? '';
      _nameController.text = response['name']?.toString() ?? '';
      _setMessage('Lokasi cuaca berhasil diperbarui.');
    } catch (error) {
      if (!mounted) return;
      _setMessage(_friendlyError(error), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validateCoordinate(
    String? value, {
    required String label,
    required double minimum,
    required double maximum,
  }) {
    final coordinate = double.tryParse(value?.trim() ?? '');
    if (coordinate == null || !coordinate.isFinite) {
      return 'Masukkan angka $label yang valid.';
    }
    if (coordinate < minimum || coordinate > maximum) {
      return 'Nilai harus berada di $minimum..$maximum.';
    }
    return null;
  }

  String? _validateName(String? value) {
    if (utf8.encode((value ?? '').trim()).length > 31) {
      return 'Nama lokasi maksimal 31 byte UTF-8.';
    }
    return null;
  }

  String? _locationName(List<Placemark> placemarks) {
    if (placemarks.isEmpty) return null;

    final place = placemarks.first;
    final candidates = [
      place.subLocality,
      place.locality,
      place.subAdministrativeArea,
      place.administrativeArea,
    ];
    for (final candidate in candidates) {
      final name = candidate?.trim();
      if (name != null && name.isNotEmpty && utf8.encode(name).length <= 31) {
        return name;
      }
    }

    final firstName = candidates
        .whereType<String>()
        .map((name) => name.trim())
        .firstWhere((name) => name.isNotEmpty, orElse: () => '');
    if (firstName.isEmpty) return null;

    var byteLength = 0;
    final truncated = StringBuffer();
    for (final rune in firstName.runes) {
      final character = String.fromCharCode(rune);
      final characterLength = utf8.encode(character).length;
      if (byteLength + characterLength > 31) break;
      truncated.write(character);
      byteLength += characterLength;
    }
    return truncated.isEmpty ? null : truncated.toString();
  }

  void _setMessage(String message, {bool isError = false}) {
    setState(() {
      _message = message;
      _messageIsError = isError;
    });
  }

  String _friendlyError(Object error) {
    return error.toString().replaceFirst('Bad state: ', '');
  }

  @override
  Widget build(BuildContext context) {
    final busy = _loading || _saving || _gettingGps;

    return AlertDialog(
      title: const Text('Lokasi Cuaca'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Koordinat diambil dari GPS dan nama lokasi dicari otomatis. '
                  'Periksa lalu simpan untuk memperbarui perangkat.',
                  style: TextStyle(fontSize: 13, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: busy ? null : _fetchGpsLocation,
                    icon: const Icon(Icons.my_location, size: 18),
                    label: const Text('Ambil GPS lagi'),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _latitudeController,
                  enabled: !busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Latitude',
                    hintText: '-6.2088',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => _validateCoordinate(
                    value,
                    label: 'latitude',
                    minimum: -90,
                    maximum: 90,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _longitudeController,
                  enabled: !busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Longitude',
                    hintText: '106.8456',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => _validateCoordinate(
                    value,
                    label: 'longitude',
                    minimum: -180,
                    maximum: 180,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameController,
                  enabled: !busy,
                  maxLength: 31,
                  decoration: const InputDecoration(
                    labelText: 'Nama lokasi (opsional)',
                    hintText: 'Jakarta',
                    border: OutlineInputBorder(),
                  ),
                  validator: _validateName,
                ),
                if (_loading || _saving || _gettingGps) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(
                    _loading || _gettingGps
                        ? 'Mengambil koordinat GPS...'
                        : 'Menyimpan lokasi dan menunggu respons perangkat...',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
                if (_ble.connectedDevice == null) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Hubungkan perangkat BLE untuk mengirim lokasi.',
                    style: TextStyle(color: Colors.orange, fontSize: 12),
                  ),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _message!,
                    style: TextStyle(
                      color: _messageIsError
                          ? Colors.red.shade700
                          : Colors.green.shade700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF2F80ED),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text('Tutup'),
        ),
        FilledButton(
          onPressed: busy || _ble.connectedDevice == null
              ? null
              : _saveLocation,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2F80ED),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          ),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
