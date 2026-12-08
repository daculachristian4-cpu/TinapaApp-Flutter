import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/process_record.dart';

/// Local recovery summaries for experiments that failed to sync.
/// Not a replacement for full sensor logging or a SQLite migration.
class LocalProcessBackup {
  Future<Directory> _directory() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null || !RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(user.id)) {
      throw StateError('A valid authenticated account is required.');
    }
    final root = await getApplicationDocumentsDirectory();
    return Directory('${root.path}/tinapa_unsynced/${user.id}');
  }

  Future<ProcessRecord> save(ProcessRecord record, {
    required bool finalWeightAvailable,
    required bool finalTemperatureAvailable,
  }) async {
    final dir = await _directory();
    await dir.create(recursive: true);
    final key = record.startTime.microsecondsSinceEpoch;
    final data = <String, dynamic>{
      ...record.toMap(),
      'id': -key,
      'cloud_process_id': record.processId > 0 ? record.processId : null,
      'final_weight_available': finalWeightAvailable,
      'final_temperature_available': finalTemperatureAvailable,
      'sync_status': 'UNSYNCED',
    };
    final destination = File('${dir.path}/$key.json');
    final temp = File('${destination.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(destination.path);
    return ProcessRecord.fromMap(data);
  }

  Future<List<ProcessRecord>> load() async {
    final dir = await _directory();
    if (!await dir.exists()) return [];
    final result = <ProcessRecord>[];
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        final raw = jsonDecode(await entry.readAsString());
        final row = Map<String, dynamic>.from(raw as Map);
        final record = ProcessRecord.fromMap(row);
        if (record.processId < 0) result.add(record);
      } catch (error) {
        debugPrint('Local recovery summary unreadable: $error');
      }
    }
    return result;
  }
}
