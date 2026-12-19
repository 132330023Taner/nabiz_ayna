import 'package:shared_preferences/shared_preferences.dart';
import 'ppg_models.dart';

class HistoryStore {
  static const _storageKey = 'nabiz_ayna_records_v1';

  Future<List<MeasurementRecord>> loadRecords() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = MeasurementRecord.decodeList(raw);
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> addRecord(MeasurementRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await loadRecords();
    current.insert(0, record);
    // Son 100 ölçümü sakla
    final trimmed = current.take(100).toList();
    await prefs.setString(_storageKey, MeasurementRecord.encodeList(trimmed));
  }

  Future<void> deleteRecord(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await loadRecords();
    current.removeWhere((r) => r.id == id);
    await prefs.setString(_storageKey, MeasurementRecord.encodeList(current));
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}