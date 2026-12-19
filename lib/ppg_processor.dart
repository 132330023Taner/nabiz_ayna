import 'dart:math';
import 'ppg_models.dart';

enum FingerStatus {
  waiting,
  tooDark,
  tooBright,
  ok,
}

class PpgSample {
  final double timeSec;
  final double rawRed;
  final double filtered;

  const PpgSample({
    required this.timeSec,
    required this.rawRed,
    required this.filtered,
  });
}

class PpgMetrics {
  final double? bpm;
  final double? minBpm;
  final double? maxBpm;
  final double? rmssdMs;
  final double signalQuality; // 0.0 - 1.0
  final FingerStatus fingerStatus;
  final int? stressScore; // 0 - 100

  const PpgMetrics({
    required this.bpm,
    required this.minBpm,
    required this.maxBpm,
    required this.rmssdMs,
    required this.signalQuality,
    required this.fingerStatus,
    required this.stressScore,
  });

  static const empty = PpgMetrics(
    bpm: null,
    minBpm: null,
    maxBpm: null,
    rmssdMs: null,
    signalQuality: 0,
    fingerStatus: FingerStatus.waiting,
    stressScore: null,
  );
}

class PpgProcessor {
  final List<double> _times = [];
  final List<double> _raw = [];
  final List<double> _filtered = [];
  final List<double> _peakTimes = [];
  final List<double> _bpmHistory = [];

  double _emaSlow = 0;
  double _emaFast = 0;
  bool _initialized = false;

  void reset() {
    _times.clear();
    _raw.clear();
    _filtered.clear();
    _peakTimes.clear();
    _bpmHistory.clear();
    _emaSlow = 0;
    _emaFast = 0;
    _initialized = false;
  }

  PpgSample addSample(double timeSec, double redMean) {
    if (!_initialized) {
      _emaSlow = redMean;
      _emaFast = redMean;
      _initialized = true;
    }

    _emaSlow = 0.94 * _emaSlow + 0.06 * redMean;
    _emaFast = 0.65 * _emaFast + 0.35 * redMean;

    final wave = -(_emaFast - _emaSlow);

    _times.add(timeSec);
    _raw.add(redMean);
    _filtered.add(wave);

    while (_times.isNotEmpty && timeSec - _times.first > 15.0) {
      _times.removeAt(0);
      _raw.removeAt(0);
      _filtered.removeAt(0);
    }

    _detectPeakIfAny();

    return PpgSample(timeSec: timeSec, rawRed: redMean, filtered: wave);
  }

  void _detectPeakIfAny() {
    final n = _filtered.length;
    if (n < 5) return;

    final prev2 = _filtered[n - 3];
    final prev1 = _filtered[n - 2];
    final curr = _filtered[n - 1];
    final tPeak = _times[n - 2];

    if (!(prev1 > prev2 && prev1 >= curr)) return;

    final window = _filtered.sublist(max(0, n - 90), n);
    final mean = window.reduce((a, b) => a + b) / window.length;
    final variance =
        window.map((v) => pow(v - mean, 2)).reduce((a, b) => a + b) /
            window.length;
    final std = sqrt(variance);

    if (std < 0.08 || prev1 < mean + 0.5 * std) return;

    if (_peakTimes.isNotEmpty) {
      final dt = tPeak - _peakTimes.last;
      if (dt < 0.35) return;
      if (dt <= 1.5) {
        final instantBpm = 60.0 / dt;
        if (instantBpm >= 40 && instantBpm <= 185) {
          _bpmHistory.add(instantBpm);
        }
      }
    }

    _peakTimes.add(tPeak);
    while (_peakTimes.isNotEmpty && tPeak - _peakTimes.first > 25.0) {
      _peakTimes.removeAt(0);
    }
  }

  PpgMetrics computeMetrics() {
    if (_raw.length < 20) return PpgMetrics.empty;

    final avgRed = _raw.reduce((a, b) => a + b) / _raw.length;
    final FingerStatus status;
    if (avgRed < 70) {
      status = FingerStatus.tooDark;
    } else if (avgRed > 250) {
      status = FingerStatus.tooBright;
    } else {
      status = FingerStatus.ok;
    }

    if (status != FingerStatus.ok) {
      return PpgMetrics(
        bpm: null,
        minBpm: null,
        maxBpm: null,
        rmssdMs: null,
        signalQuality: 0.05,
        fingerStatus: status,
        stressScore: null,
      );
    }

    if (_peakTimes.length < 4) {
      return const PpgMetrics(
        bpm: null,
        minBpm: null,
        maxBpm: null,
        rmssdMs: null,
        signalQuality: 0.25,
        fingerStatus: FingerStatus.ok,
        stressScore: null,
      );
    }

    final ibiSec = <double>[];
    for (int i = 1; i < _peakTimes.length; i++) {
      final dt = _peakTimes[i] - _peakTimes[i - 1];
      if (dt >= 0.35 && dt <= 1.5) ibiSec.add(dt);
    }

    if (ibiSec.length < 3) {
      return const PpgMetrics(
        bpm: null,
        minBpm: null,
        maxBpm: null,
        rmssdMs: null,
        signalQuality: 0.3,
        fingerStatus: FingerStatus.ok,
        stressScore: null,
      );
    }

    final meanIbi = ibiSec.reduce((a, b) => a + b) / ibiSec.length;
    final bpm = 60.0 / meanIbi;

    double sumSqDiff = 0;
    for (int i = 1; i < ibiSec.length; i++) {
      final diffMs = (ibiSec[i] - ibiSec[i - 1]) * 1000.0;
      sumSqDiff += diffMs * diffMs;
    }
    final rmssd = sqrt(sumSqDiff / (ibiSec.length - 1));
    final quality = (ibiSec.length / 12.0).clamp(0.0, 1.0);

    final hrvFactor = ((90.0 - rmssd) / 70.0).clamp(0.0, 1.0);
    final bpmFactor = ((bpm - 60.0) / 50.0).clamp(0.0, 1.0);
    final stressScore =
        ((0.65 * hrvFactor + 0.35 * bpmFactor) * 100).round().clamp(0, 100);

    final minBpm =
        _bpmHistory.isNotEmpty ? _bpmHistory.reduce(min) : bpm;
    final maxBpm =
        _bpmHistory.isNotEmpty ? _bpmHistory.reduce(max) : bpm;

    return PpgMetrics(
      bpm: bpm,
      minBpm: minBpm,
      maxBpm: maxBpm,
      rmssdMs: rmssd,
      signalQuality: quality,
      fingerStatus: FingerStatus.ok,
      stressScore: stressScore,
    );
  }

  MeasurementRecord buildRecord({
    required int durationSec,
    required PpgMetrics metrics,
    String note = '',
  }) {
    final avg = metrics.bpm ?? 72.0;
    return MeasurementRecord(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
      durationSec: durationSec,
      avgBpm: avg,
      minBpm: metrics.minBpm ?? avg,
      maxBpm: metrics.maxBpm ?? avg,
      rmssdMs: metrics.rmssdMs,
      stressScore: metrics.stressScore,
      signalQuality: metrics.signalQuality,
      note: note,
    );
  }

  List<PpgSample> get recentSamples {
    final len = _times.length;
    return List.generate(
      len,
      (i) => PpgSample(
        timeSec: _times[i],
        rawRed: _raw[i],
        filtered: _filtered[i],
      ),
    );
  }
}