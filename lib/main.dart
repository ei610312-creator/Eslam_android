import 'dart:io';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  runApp(const AttendanceApp());
}

class AttendanceApp extends StatelessWidget {
  const AttendanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Attendance & Check-in',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const AttendanceHomePage(),
    );
  }
}

class AttendanceLog {
  final String date;
  final String checkIn;
  final String? checkOut;
  final bool eveningShift;
  final double latIn;
  final double lngIn;
  final double? latOut;
  final double? lngOut;
  final double lateHours;
  final double earlyLeaveHours;
  final double overtimeHours;
  final double nightHours;

  AttendanceLog({
    required this.date,
    required this.checkIn,
    this.checkOut,
    required this.eveningShift,
    required this.latIn,
    required this.lngIn,
    this.latOut,
    this.lngOut,
    required this.lateHours,
    required this.earlyLeaveHours,
    required this.overtimeHours,
    required this.nightHours,
  });

  Map<String, dynamic> toMap() => {
        'date': date,
        'checkIn': checkIn,
        'checkOut': checkOut,
        'eveningShift': eveningShift,
        'latIn': latIn,
        'lngIn': lngIn,
        'latOut': latOut,
        'lngOut': lngOut,
        'lateHours': lateHours,
        'earlyLeaveHours': earlyLeaveHours,
        'overtimeHours': overtimeHours,
        'nightHours': nightHours,
      };
}

class AttendanceHomePage extends StatefulWidget {
  const AttendanceHomePage({super.key});

  @override
  State<AttendanceHomePage> createState() => _AttendanceHomePageState();
}

class _AttendanceHomePageState extends State<AttendanceHomePage> {
  final LocalAuthentication _auth = LocalAuthentication();
  final List<AttendanceLog> _logs = [];
  bool _eveningShift = false;
  bool _busy = false;
  String _status = 'Ready';

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList('attendance_logs') ?? [];
    final parsed = <AttendanceLog>[];
    for (final item in rawList) {
      final parts = item.split('|');
      if (parts.length >= 12) {
        parsed.add(
          AttendanceLog(
            date: parts[0],
            checkIn: parts[1],
            checkOut: parts[2].isEmpty ? null : parts[2],
            eveningShift: parts[3] == '1',
            latIn: double.tryParse(parts[4]) ?? 0.0,
            lngIn: double.tryParse(parts[5]) ?? 0.0,
            latOut: parts[6].isEmpty ? null : double.tryParse(parts[6]),
            lngOut: parts[7].isEmpty ? null : double.tryParse(parts[7]),
            lateHours: double.tryParse(parts[8]) ?? 0.0,
            earlyLeaveHours: double.tryParse(parts[9]) ?? 0.0,
            overtimeHours: double.tryParse(parts[10]) ?? 0.0,
            nightHours: double.tryParse(parts[11]) ?? 0.0,
          ),
        );
      }
    }
    setState(() {
      _logs.clear();
      _logs.addAll(parsed);
    });
  }

  Future<void> _saveLogs() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = _logs
        .map((e) => [
              e.date,
              e.checkIn,
              e.checkOut ?? '',
              e.eveningShift ? '1' : '0',
              e.latIn.toString(),
              e.lngIn.toString(),
              e.latOut?.toString() ?? '',
              e.lngOut?.toString() ?? '',
              e.lateHours.toStringAsFixed(2),
              e.earlyLeaveHours.toStringAsFixed(2),
              e.overtimeHours.toStringAsFixed(2),
              e.nightHours.toStringAsFixed(2),
            ].join('|'))
        .toList();
    await prefs.setStringList('attendance_logs', encoded);
  }

  Future<bool> _verifyBiometric() async {
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final isSupported = await _auth.isDeviceSupported();
      if (!canCheck && !isSupported) {
        return true;
      }
      return await _auth.authenticate(
        localizedReason: 'Verify fingerprint to record attendance',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } on PlatformException {
      return false;
    }
  }

  Future<Position?> _getLocation() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return null;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
  }

  String _fmtDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String _fmtTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  DateTime? _parseTimeOnDate(String dateStr, String? timeStr) {
    if (timeStr == null || timeStr.isEmpty) return null;
    final dParts = dateStr.split('-');
    final tParts = timeStr.split(':');
    if (dParts.length != 3 || tParts.length != 2) return null;
    return DateTime(
      int.parse(dParts[0]),
      int.parse(dParts[1]),
      int.parse(dParts[2]),
      int.parse(tParts[0]),
      int.parse(tParts[1]),
    );
  }

  double _round2(double v) => double.parse((v < 0 ? 0.0 : v).toStringAsFixed(2));

  Map<String, double> _calculateHours({
    required String dateStr,
    required String checkInStr,
    String? checkOutStr,
    required bool eveningShift,
  }) {
    final inDt = _parseTimeOnDate(dateStr, checkInStr);
    if (inDt == null) {
      return {'late': 0.0, 'early': 0.0, 'overtime': 0.0, 'night': 0.0};
    }

    // Standard shift: 09:00 AM to 05:00 PM, grace until 09:15 AM
    final shiftStart = DateTime(inDt.year, inDt.month, inDt.day, 9, 0);
    final graceEnd = DateTime(inDt.year, inDt.month, inDt.day, 9, 15);
    final shiftEnd = DateTime(inDt.year, inDt.month, inDt.day, 17, 0);

    double lateHours = 0.0;
    if (!eveningShift && inDt.isAfter(graceEnd)) {
      lateHours = inDt.difference(shiftStart).inMinutes / 60.0;
    }

    double earlyLeaveHours = 0.0;
    double overtimeHours = 0.0;
    double nightHours = 0.0;

    final outDtRaw = _parseTimeOnDate(dateStr, checkOutStr);
    if (outDtRaw != null) {
      final outDt = outDtRaw.isBefore(inDt)
          ? outDtRaw.add(const Duration(days: 1))
          : outDtRaw;

      if (!eveningShift && outDt.isBefore(shiftEnd)) {
        earlyLeaveHours = shiftEnd.difference(outDt).inMinutes / 60.0;
      }

      if (eveningShift) {
        final totalHours = outDt.difference(inDt).inMinutes / 60.0;
        nightHours = totalHours;
        if (totalHours > 8.0) {
          overtimeHours = totalHours - 8.0;
        }
      } else {
        if (outDt.isAfter(shiftEnd)) {
          overtimeHours = outDt.difference(shiftEnd).inMinutes / 60.0;
        }
        // Night window: 21:00 to 06:00
        DateTime cursor = inDt;
        int nightMins = 0;
        while (cursor.isBefore(outDt)) {
          if (cursor.hour >= 21 || cursor.hour < 6) {
            nightMins++;
          }
          cursor = cursor.add(const Duration(minutes: 1));
        }
        nightHours = nightMins / 60.0;
      }
    }

    return {
      'late': _round2(lateHours),
      'early': _round2(earlyLeaveHours),
      'overtime': _round2(overtimeHours),
      'night': _round2(nightHours),
    };
  }

  Future<void> _recordCheckIn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Verifying fingerprint...';
    });

    final ok = await _verifyBiometric();
    if (!ok) {
      setState(() {
        _busy = false;
        _status = 'Fingerprint verification failed';
      });
      return;
    }

    setState(() => _status = 'Fetching GPS location...');
    final pos = await _getLocation();
    if (pos == null) {
      setState(() {
        _busy = false;
        _status = 'GPS location unavailable';
      });
      return;
    }

    final now = DateTime.now();
    final dateStr = _fmtDate(now);
    final timeStr = _fmtTime(now);
    final calc = _calculateHours(
      dateStr: dateStr,
      checkInStr: timeStr,
      eveningShift: _eveningShift,
    );

    final log = AttendanceLog(
      date: dateStr,
      checkIn: timeStr,
      eveningShift: _eveningShift,
      latIn: pos.latitude,
      lngIn: pos.longitude,
      lateHours: calc['late']!,
      earlyLeaveHours: calc['early']!,
      overtimeHours: calc['overtime']!,
      nightHours: calc['night']!,
    );

    setState(() {
      _logs.insert(0, log);
      _busy = false;
      _status = 'Checked in at $timeStr';
    });
    await _saveLogs();
  }

  Future<void> _recordCheckOut() async {
    if (_busy || _logs.isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Verifying fingerprint...';
    });

    final ok = await _verifyBiometric();
    if (!ok) {
      setState(() {
        _busy = false;
        _status = 'Fingerprint verification failed';
      });
      return;
    }

    setState(() => _status = 'Fetching GPS location...');
    final pos = await _getLocation();
    if (pos == null) {
      setState(() {
        _busy = false;
        _status = 'GPS location unavailable';
      });
      return;
    }

    final now = DateTime.now();
    final outTimeStr = _fmtTime(now);
    final current = _logs.first;
    final calc = _calculateHours(
      dateStr: current.date,
      checkInStr: current.checkIn,
      checkOutStr: outTimeStr,
      eveningShift: current.eveningShift,
    );

    final updated = AttendanceLog(
      date: current.date,
      checkIn: current.checkIn,
      checkOut: outTimeStr,
      eveningShift: current.eveningShift,
      latIn: current.latIn,
      lngIn: current.lngIn,
      latOut: pos.latitude,
      lngOut: pos.longitude,
      lateHours: calc['late']!,
      earlyLeaveHours: calc['early']!,
      overtimeHours: calc['overtime']!,
      nightHours: calc['night']!,
    );

    setState(() {
      _logs[0] = updated;
      _busy = false;
      _status = 'Checked out at $outTimeStr';
    });
    await _saveLogs();
  }

  Future<void> _exportExcel() async {
    if (_logs.isEmpty) return;
    final excel = Excel.createExcel();
    final sheet = excel['Attendance'];
    excel.delete('Sheet1');

    sheet.appendRow([
      TextCellValue('Date'),
      TextCellValue('Shift'),
      TextCellValue('Check In'),
      TextCellValue('Check Out'),
      TextCellValue('Late (h)'),
      TextCellValue('Early Leave (h)'),
      TextCellValue('Overtime (h)'),
      TextCellValue('Night / Sahrat (h)'),
      TextCellValue('In Lat'),
      TextCellValue('In Lng'),
      TextCellValue('In Maps Link'),
      TextCellValue('Out Lat'),
      TextCellValue('Out Lng'),
      TextCellValue('Out Maps Link'),
    ]);

    for (final r in _logs) {
      final inLink = 'https://maps.google.com/?q=${r.latIn},${r.lngIn}';
      final outLink = (r.latOut != null && r.lngOut != null)
          ? 'https://maps.google.com/?q=${r.latOut},${r.lngOut}'
          : '';
      sheet.appendRow([
        TextCellValue(r.date),
        TextCellValue(r.eveningShift ? 'Evening / Sahrat' : 'Day (09:00-17:00)'),
        TextCellValue(r.checkIn),
        TextCellValue(r.checkOut ?? ''),
        DoubleCellValue(r.lateHours),
        DoubleCellValue(r.earlyLeaveHours),
        DoubleCellValue(r.overtimeHours),
        DoubleCellValue(r.nightHours),
        DoubleCellValue(r.latIn),
        DoubleCellValue(r.lngIn),
        TextCellValue(inLink),
        r.latOut != null ? DoubleCellValue(r.latOut!) : TextCellValue(''),
        r.lngOut != null ? DoubleCellValue(r.lngOut!) : TextCellValue(''),
        TextCellValue(outLink),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) return;

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/attendance_report.xlsx');
    await file.writeAsBytes(bytes, flush: true);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'Attendance Report (.xlsx)',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance & Check-in'),
        actions: [
          IconButton(
            onPressed: _logs.isEmpty ? null : _exportExcel,
            icon: const Icon(Icons.file_download),
            tooltip: 'Export Excel',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            SwitchListTile(
              title: const Text('Evening / Sahrat Shift'),
              subtitle: const Text('Default: 09:00 - 17:00 (Grace: 09:15)'),
              value: _eveningShift,
              onChanged: (v) => setState(() => _eveningShift = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _recordCheckIn,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Check In'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _recordCheckOut,
                    icon: const Icon(Icons.logout),
                    label: const Text('Check Out'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_status, style: Theme.of(context).textTheme.bodyMedium),
            const Divider(),
            Expanded(
              child: _logs.isEmpty
                  ? const Center(child: Text('No attendance records yet'))
                  : ListView.builder(
                      itemCount: _logs.length,
                      itemBuilder: (context, idx) {
                        final item = _logs[idx];
                        return Card(
                          child: ListTile(
                            title: Text('${item.date} | In: ${item.checkIn} | Out: ${item.checkOut ?? '-'}'),
                            subtitle: Text(
                              'Late: ${item.lateHours.toStringAsFixed(2)}h | '
                              'Early: ${item.earlyLeaveHours.toStringAsFixed(2)}h | '
                              'OT: ${item.overtimeHours.toStringAsFixed(2)}h | '
                              'Night: ${item.nightHours.toStringAsFixed(2)}h\n'
                              'GPS: ${item.latIn.toStringAsFixed(5)}, ${item.lngIn.toStringAsFixed(5)}',
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
