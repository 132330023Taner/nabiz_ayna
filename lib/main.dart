import 'dart:async';
import 'package:camera/camera.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'history_page.dart';
import 'ppg_controller.dart';
import 'ppg_models.dart';
import 'ppg_processor.dart';
import 'summary_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NabizAynaApp());
}

class NabizAynaApp extends StatelessWidget {
  const NabizAynaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NabızAyna',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.red, useMaterial3: true),
      home: const RootShellPage(),
    );
  }
}

class RootShellPage extends StatefulWidget {
  const RootShellPage({super.key});

  @override
  State<RootShellPage> createState() => _RootShellPageState();
}

class _RootShellPageState extends State<RootShellPage> {
  int _selectedIndex = 0;
  int _historyRefreshKey = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          MeasurePage(
            onSavedToHistory: () {
              setState(() {
                _historyRefreshKey++;
                _selectedIndex = 1;
              });
            },
          ),
          HistoryPage(key: ValueKey(_historyRefreshKey)),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => setState(() => _selectedIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.favorite_border),
            selectedIcon: Icon(Icons.favorite),
            label: 'Ölçüm',
          ),
          NavigationDestination(
            icon: Icon(Icons.history),
            selectedIcon: Icon(Icons.history),
            label: 'Geçmiş',
          ),
        ],
      ),
    );
  }
}

class MeasurePage extends StatefulWidget {
  final VoidCallback onSavedToHistory;

  const MeasurePage({super.key, required this.onSavedToHistory});

  @override
  State<MeasurePage> createState() => _MeasurePageState();
}

class _MeasurePageState extends State<MeasurePage> {
  static const int _targetSeconds = 15;

  final PpgController _controller = PpgController();
  StreamSubscription<List<PpgSample>>? _samplesSub;
  StreamSubscription<PpgMetrics>? _metricsSub;
  StreamSubscription<String>? _errorSub;
  Timer? _countdownTimer;

  bool _running = false;
  int _elapsedSec = 0;
  String? _errorText;
  List<PpgSample> _samples = [];
  PpgMetrics _metrics = PpgMetrics.empty;

  Future<void> _startMeasurement() async {
    setState(() {
      _running = true;
      _elapsedSec = 0;
      _errorText = null;
      _samples = [];
      _metrics = PpgMetrics.empty;
    });

    _samplesSub = _controller.samplesStream.listen((samples) {
      if (mounted) setState(() => _samples = samples);
    });
    _metricsSub = _controller.metricsStream.listen((metrics) {
      if (mounted) setState(() => _metrics = metrics);
    });
    _errorSub = _controller.errorStream.listen((err) {
      if (mounted) {
        setState(() {
          _errorText = err;
          _running = false;
        });
      }
    });

    await _controller.start();

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted || !_running) {
        timer.cancel();
        return;
      }
      setState(() => _elapsedSec++);
      if (_elapsedSec >= _targetSeconds) {
        timer.cancel();
        await _finishAndOpenSummary();
      }
    });
  }

  Future<void> _finishAndOpenSummary() async {
    final duration = _elapsedSec > 0 ? _elapsedSec : _targetSeconds;
    final record = _controller.buildSummaryRecord(durationSec: duration);

    await _stopMeasurement();
    if (!mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SummaryPage(initialRecord: record)),
    );
    widget.onSavedToHistory();
  }

  Future<void> _stopMeasurement() async {
    _countdownTimer?.cancel();
    await _samplesSub?.cancel();
    await _metricsSub?.cancel();
    await _errorSub?.cancel();
    await _controller.stop();
    if (mounted) setState(() => _running = false);
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _samplesSub?.cancel();
    _metricsSub?.cancel();
    _errorSub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  String _fingerMessage(FingerStatus status) {
    switch (status) {
      case FingerStatus.waiting:
        return 'İşaret parmağını arka kamera + flaş üzerine yerleştir.';
      case FingerStatus.tooDark:
        return 'Kamera kapalı değil veya ışık yetersiz; parmağını hizala.';
      case FingerStatus.tooBright:
        return 'Aşırı parlaklık; parmağını biraz daha sabit kapat.';
      case FingerStatus.ok:
        return 'Sinyal alınıyor — kıpırdamadan bekle.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final spots = _samples.map((s) => FlSpot(s.timeSec, s.filtered)).toList();
    final minX = spots.isNotEmpty ? spots.first.x : 0.0;
    final maxX = spots.isNotEmpty ? spots.last.x : 10.0;
    final cam = _controller.cameraController;

    return Scaffold(
      appBar: AppBar(
        title: const Text('NabızAyna'),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Text(
                '$_elapsedSec / $_targetSeconds sn',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (_errorText != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_errorText!)),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    label: 'BPM',
                    value: _metrics.bpm != null
                        ? _metrics.bpm!.toStringAsFixed(0)
                        : '--',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MetricCard(
                    label: 'HRV (RMSSD)',
                    value: _metrics.rmssdMs != null
                        ? '${_metrics.rmssdMs!.toStringAsFixed(0)} ms'
                        : '--',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _MetricCard(
                    label: 'Stres',
                    value: _metrics.stressScore != null
                        ? '${_metrics.stressScore}/100'
                        : '--',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 76,
                  height: 76,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _running && cam != null && cam.value.isInitialized
                        ? CameraPreview(cam)
                        : Container(
                            color: Colors.black12,
                            child: const Icon(Icons.camera_alt_outlined),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_fingerMessage(_metrics.fingerStatus)),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: _metrics.signalQuality),
                      const SizedBox(height: 4),
                      Text(
                        'Sinyal kalitesi: ${(_metrics.signalQuality * 100).toStringAsFixed(0)}%',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: LineChart(
                    LineChartData(
                      minX: minX,
                      maxX: maxX > minX ? maxX : minX + 1,
                      titlesData: const FlTitlesData(show: false),
                      gridData: const FlGridData(show: true),
                      borderData: FlBorderData(show: false),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: true,
                          dotData: const FlDotData(show: false),
                          barWidth: 2.5,
                          color: Colors.redAccent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: _running ? _stopMeasurement : _startMeasurement,
                      icon: Icon(_running ? Icons.stop : Icons.favorite),
                      label: Text(
                        _running ? 'İptal Et' : '15 sn Ölçüm Başlat',
                      ),
                    ),
                  ),
                ),
                if (_running) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      onPressed: _finishAndOpenSummary,
                      child: const Text('Bitir'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Tıbbi cihaz değildir; eğitim/demo ve genel bilgilendirme amaçlıdır.',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;

  const _MetricCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          children: [
            Text(label, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(
              value,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}