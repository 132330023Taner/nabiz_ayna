import 'dart:convert';

class MeasurementRecord {
  final String id;
  final DateTime timestamp;
  final int durationSec;
  final double avgBpm;
  final double minBpm;
  final double maxBpm;
  final double? rmssdMs;
  final int? stressScore;
  final double signalQuality; // 0.0 - 1.0
  final String note;

  const MeasurementRecord({
    required this.id,
    required this.timestamp,
    required this.durationSec,
    required this.avgBpm,
    required this.minBpm,
    required this.maxBpm,
    required this.rmssdMs,
    required this.stressScore,
    required this.signalQuality,
    this.note = '',
  });

  String get stressLabel {
    final s = stressScore;
    if (s == null) return 'Yetersiz Veri';
    if (s < 35) return 'Düşük Stres / Sakin';
    if (s < 65) return 'Orta Stres';
    return 'Yüksek Stres / Yorgunluk';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'durationSec': durationSec,
        'avgBpm': avgBpm,
        'minBpm': minBpm,
        'maxBpm': maxBpm,
        'rmssdMs': rmssdMs,
        'stressScore': stressScore,
        'signalQuality': signalQuality,
        'note': note,
      };

  factory MeasurementRecord.fromJson(Map<String, dynamic> json) {
    return MeasurementRecord(
      id: json['id'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      durationSec: (json['durationSec'] as num).toInt(),
      avgBpm: (json['avgBpm'] as num).toDouble(),
      minBpm: (json['minBpm'] as num).toDouble(),
      maxBpm: (json['maxBpm'] as num).toDouble(),
      rmssdMs: (json['rmssdMs'] as num?)?.toDouble(),
      stressScore: (json['stressScore'] as num?)?.toInt(),
      signalQuality: (json['signalQuality'] as num).toDouble(),
      note: (json['note'] as String?) ?? '',
    );
  }

  static String encodeList(List<MeasurementRecord> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<MeasurementRecord> decodeList(String raw) {
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => MeasurementRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}