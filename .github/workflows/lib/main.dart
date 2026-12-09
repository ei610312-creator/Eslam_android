import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AttendanceApp());
}

class AttendanceApp extends StatelessWidget {
  const AttendanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'حضور وانصراف',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const AttendanceHomePage(),
    );
  }
}

class AttendanceRecord {
  final String id;
  final String employeeName;
  final String type; // 'حضور', 'انصراف', 'سهرة'
  final String timestampIso;
  final double lateHours;
  final double earlyLeaveHours;
  final double overtimeHours;
  final double nightHours;
  final String lat;
  final String lng;
  final String mapUrl;

  AttendanceRecord({
    required this.id,
    required this.employeeName,
    required this.type,
    required this.timestampIso,
    required this.lateHours,
    required this.earlyLeaveHours,
    required this.overtimeHours,
    required this.nightHours,
    required this.lat,
    required this.lng,
    required this.mapUrl,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'employeeName': employeeName,
        'type': type,
        'timestampIso': timestampIso,
        'lateHours': lateHours,
        'earlyLeaveHours': earlyLeaveHours,
        'overtimeHours': overtimeHours,
        'nightHours': nightHours,
        'lat': lat,
        'lng': lng,
        'mapUrl': mapUrl,
      };

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) {
    return AttendanceRecord(
      id: json['id'] ?? '',
      employeeName: json['employeeName'] ?? 'موظف',
      type: json['type'] ?? 'حضور',
      timestampIso: json['timestampIso'] ?? DateTime.now().toIso8601String(),
      lateHours: (json['lateHours'] ?? 0.0).toDouble(),
      earlyLeaveHours: (json['earlyLeaveHours'] ?? 0.0).toDouble(),
      overtimeHours: (json['overtimeHours'] ?? 0.0).toDouble(),
      nightHours: (json['nightHours'] ?? 0.0).toDouble(),
      lat: json['lat'] ?? '',
      lng: json['lng'] ?? '',
      mapUrl: json['mapUrl'] ?? '',
    );
  }
}

class AttendanceHomePage extends StatefulWidget {
  const AttendanceHomePage({super.key});

  @override
  State<AttendanceHomePage> createState() => _AttendanceHomePageState();
}

class _AttendanceHomePageState extends State<AttendanceHomePage> {
  final LocalAuthentication _auth = LocalAuthentication();
  final TextEditingController _nameController = TextEditingController();

  static const String _storageKey = 'attendance_records_v1';
  static const String _nameKey = 'saved_employee_name_v1';

  List<AttendanceRecord> _records = [];
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _loadSavedData();
  }

  Future<void> _loadSavedData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedName = prefs.getString(_nameKey) ?? '';
    _nameController.text = savedName;

    final rawList = prefs.getStringList(_storageKey) ?? [];
    final loaded = rawList
        .map((item) => AttendanceRecord.fromJson(jsonDecode(item)))
        .toList();

    setState(() {
      _records = loaded.reversed.toList();
    });
  }

  Future<void> _saveRecords() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey, _nameController.text.trim());
    final encoded =
        _records.reversed.map((r) => jsonEncode(r.toJson())).toList();
    await prefs.setStringList(_storageKey, encoded);
  }

  Future<bool> _authenticateBiometric() async {
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final isSupported = await _auth.isDeviceSupported();
      if (!canCheck && !isSupported) {
        _showSnack('الجهاز لا يدعم التحقق بالبصمة أو الأمان');
        return false;
      }

      return await _auth.authenticate(
        localizedReason: 'يرجى تأكيد البصمة لتسجيل الحركة',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
    } on PlatformException catch (e) {
      _showSnack('تعذر التحقق بالبصمة: ${e.message ?? e.code}');
      return false;
    }
  }

  Future> _getLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return {
          'lat': '',
          'lng': '',
          'mapUrl': 'GPS غير مفعل',
        };
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        return {
          'lat': '',
          'lng': '',
          'mapUrl': 'تم رفض صلاحية الموقع',
        };
      }

      if (permission == LocationPermission.deniedForever) {
        return {
          'lat': '',
          'lng': '',
          'mapUrl': 'صلاحية الموقع مرفوضة نهائيًا',
        };
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      final latStr = pos.latitude.toStringAsFixed(6);
      final lngStr = pos.longitude.toStringAsFixed(6);
      return {
        'lat': latStr,
        'lng': lngStr,
        'mapUrl': 'https://maps.google.com/?q=$latStr,$lngStr',
      };
    } catch (e) {
      return {
        'lat': '',
        'lng': '',
        'mapUrl': 'تعذر تحديد الموقع',
      };
    }
  }

  double _round2(double val) => double.parse(val.toStringAsFixed(2));

  Future<void> _registerEvent(String type) async {
    final empName = _nameController.text.trim();
    if (empName.isEmpty) {
      _showSnack('من فضلك اكتب اسم الموظف / المهندس أولًا');
      return;
    }

    setState(() => _isBusy = true);

    try {
      final authenticated = await _authenticateBiometric();
      if (!authenticated) {
        setState(() => _isBusy = false);
        return;
      }

      final loc = await _getLocation();
      final now = DateTime.now();

      // المواعيد الأساسية: 09:00 AM إلى 05:00 PM، وسماح حتى 09:15 AM
      final graceEnd = DateTime(now.year, now.month, now.day, 9, 15);
      final officialEnd = DateTime(now.year, now.month, now.day, 17, 0);

      double lateHours = 0.0;
      double earlyLeaveHours = 0.0;
      double overtimeHours = 0.0;
      double nightHours = 0.0;

      if (type == 'حضور') {
        if (now.isAfter(graceEnd)) {
          lateHours = _round2(now.difference(graceEnd).inMinutes / 60.0);
        }
      } else if (type == 'انصراف') {
        if (now.isBefore(officialEnd)) {
          earlyLeaveHours =
              _round2(officialEnd.difference(now).inMinutes / 60.0);
        } else if (now.isAfter(officialEnd)) {
          overtimeHours = _round2(now.difference(officialEnd).inMinutes / 60.0);
        }
      } else if (type == 'سهرة') {
        // احتساب ساعات السهرة المسائية بعد 05:00 PM
        final eveningStart =
            now.isAfter(officialEnd) ? now : officialEnd;
        final mins = eveningStart.difference(officialEnd).inMinutes;
        nightHours = _round2(mins > 0 ? mins / 60.0 : 1.0);
      }

      final record = AttendanceRecord(
        id: now.microsecondsSinceEpoch.toString(),
        employeeName: empName,
        type: type,
        timestampIso: now.toIso8601String(),
        lateHours: lateHours,
        earlyLeaveHours: earlyLeaveHours,
        overtimeHours: overtimeHours,
        nightHours: nightHours,
        lat: loc['lat'] ?? '',
        lng: loc['lng'] ?? '',
        mapUrl: loc['mapUrl'] ?? '',
      );

      setState(() {
        _records.insert(0, record);
      });
      await _saveRecords();
      _showSnack('تم تسجيل "$type" مع الموقع بنجاح');
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _exportToExcel() async {
    if (_records.isEmpty) {
      _showSnack('لا توجد سجلات لتصديرها');
      return;
    }

    setState(() => _isBusy = true);
    try {
      final excel = Excel.createExcel();
      const sheetName = 'Attendance';
      final sheet = excel[sheetName];
      if (excel.tables.containsKey('Sheet1')) {
        excel.delete('Sheet1');
      }

      final headers = [
        'الاسم',
        'النوع',
        'التاريخ والوقت',
        'تأخير (ساعة)',
        'انصراف مبكر (ساعة)',
        'إضافي (ساعة)',
        'سهرة (ساعة)',
        'Latitude',
        'Longitude',
        'Google Maps',
      ];

      sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());

      for (final r in _records.reversed) {
        final dt = DateTime.tryParse(r.timestampIso) ?? DateTime.now();
        final formattedDt =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

        sheet.appendRow([
          TextCellValue(r.employeeName),
          TextCellValue(r.type),
          TextCellValue(formattedDt),
          DoubleCellValue(r.lateHours),
          DoubleCellValue(r.earlyLeaveHours),
          DoubleCellValue(r.overtimeHours),
          DoubleCellValue(r.nightHours),
          TextCellValue(r.lat),
          TextCellValue(r.lng),
          TextCellValue(r.mapUrl),
        ]);
      }

      final bytes = excel.encode();
      if (bytes == null) {
        _showSnack('تعذر إنشاء ملف الإكسيل');
        return;
      }

      final dir = await getTemporaryDirectory();
      final filePath = '${dir.path}/attendance_report.xlsx';
      final file = File(filePath);
      await file.writeAsBytes(bytes, flush: true);

      await Share.shareXFiles(
        [XFile(filePath)],
        text: 'تقرير الحضور والانصراف واللوكيشن',
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _clearRecords() async {
    setState(() => _records.clear());
    await _saveRecords();
    _showSnack('تم مسح السجلات');
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تسجيل الحضور واللوكيشن'),
        actions: [
          IconButton(
            onPressed: _isBusy ? null : _exportToExcel,
            icon: const Icon(Icons.table_chart),
            tooltip: 'تصدير Excel',
          ),
          IconButton(
            onPressed: _isBusy ? null : _clearRecords,
            icon: const Icon(Icons.delete_outline),
            tooltip: 'مسح السجل',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'اسم الموظف / المهندس',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'الدوام الأساسي: 09:00 ص – 05:00 م (سماح حتى 09:15 ص)',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed:
                            _isBusy ? null : () => _registerEvent('حضور'),
                        icon: const Icon(Icons.fingerprint),
                        label: const Text('حضور'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed:
                            _isBusy ? null : () => _registerEvent('انصراف'),
                        icon: const Icon(Icons.logout),
                        label: const Text('انصراف'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _isBusy ? null : () => _registerEvent('سهرة'),
                        icon: const Icon(Icons.nightlight_round),
                        label: const Text('سهرة'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isBusy ? null : _exportToExcel,
                    icon: const Icon(Icons.file_download),
                    label: const Text('تصدير ومشاركة ملف Excel (.xlsx)'),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _records.isEmpty
                ? const Center(child: Text('لا توجد بصمات مسجلة بعد'))
                : ListView.builder(
                    itemCount: _records.length,
                    itemBuilder: (context, index) {
                      final r = _records[index];
                      final dt =
                          DateTime.tryParse(r.timestampIso) ?? DateTime.now();
                      final timeStr =
                          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
                          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        child: ListTile(
                          title: Text('${r.employeeName} — ${r.type}'),
                          subtitle: Text(
                            'الوقت: $timeStr\n'
                            'تأخير: ${r.lateHours.toStringAsFixed(2)} | مبكر: ${r.earlyLeaveHours.toStringAsFixed(2)} | إضافي: ${r.overtimeHours.toStringAsFixed(2)} | سهرة: ${r.nightHours.toStringAsFixed(2)}\n'
                            'الموقع: ${r.lat.isNotEmpty ? "${r.lat}, ${r.lng}" : r.mapUrl}',
                          ),
                          isThreeLine: true,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
