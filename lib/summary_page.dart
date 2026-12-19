import 'package:flutter/material.dart';
import 'history_store.dart';
import 'ppg_models.dart';

class SummaryPage extends StatefulWidget {
  final MeasurementRecord initialRecord;

  const SummaryPage({super.key, required this.initialRecord});

  @override
  State<SummaryPage> createState() => _SummaryPageState();
}

class _SummaryPageState extends State<SummaryPage> {
  final TextEditingController _noteCtrl = TextEditingController();
  final HistoryStore _store = HistoryStore();
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _noteCtrl.text = widget.initialRecord.note;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saved) return;
    final updated = MeasurementRecord(
      id: widget.initialRecord.id,
      timestamp: widget.initialRecord.timestamp,
      durationSec: widget.initialRecord.durationSec,
      avgBpm: widget.initialRecord.avgBpm,
      minBpm: widget.initialRecord.minBpm,
      maxBpm: widget.initialRecord.maxBpm,
      rmssdMs: widget.initialRecord.rmssdMs,
      stressScore: widget.initialRecord.stressScore,
      signalQuality: widget.initialRecord.signalQuality,
      note: _noteCtrl.text.trim(),
    );
    await _store.addRecord(updated);
    if (!mounted) return;
    setState(() => _saved = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Ölçüm geçmişe kaydedildi.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.initialRecord;

    return Scaffold(
      appBar: AppBar(title: const Text('Ölçüm Özeti')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      r.stressLabel,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Süre: ${r.durationSec} sn • Sinyal Kalitesi: ${(r.signalQuality * 100).toStringAsFixed(0)}%',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _StatTile(
                    title: 'Ort. BPM',
                    value: r.avgBpm.toStringAsFixed(0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatTile(
                    title: 'Min / Max',
                    value:
                        '${r.minBpm.toStringAsFixed(0)} / ${r.maxBpm.toStringAsFixed(0)}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _StatTile(
                    title: 'HRV (RMSSD)',
                    value: r.rmssdMs != null
                        ? '${r.rmssdMs!.toStringAsFixed(0)} ms'
                        : '--',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatTile(
                    title: 'Stres Skoru',
                    value: r.stressScore != null
                        ? '${r.stressScore} / 100'
                        : '--',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Not ekle (ör. Sunum öncesi, kahve sonrası)',
                border: OutlineInputBorder(),
              ),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: _saved ? null : _save,
              icon: Icon(_saved ? Icons.check : Icons.save),
              label: Text(_saved ? 'Kaydedildi' : 'Geçmişe Kaydet'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Ölçüm Ekranına Dön'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String title;
  final String value;

  const _StatTile({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Text(title, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 6),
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