import 'package:flutter/material.dart';
import 'history_store.dart';
import 'ppg_models.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final HistoryStore _store = HistoryStore();
  List<MeasurementRecord> _records = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await _store.loadRecords();
    if (!mounted) return;
    setState(() {
      _records = list;
      _loading = false;
    });
  }

  Future<void> _delete(String id) async {
    await _store.deleteRecord(id);
    await _load();
  }

  Future<void> _clearAll() async {
    await _store.clearAll();
    await _load();
  }

  String _formatDate(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}.${two(dt.month)}.${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final avgAllBpm = _records.isEmpty
        ? null
        : _records.map((e) => e.avgBpm).reduce((a, b) => a + b) /
            _records.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ölçüm Geçmişi'),
        actions: [
          if (_records.isNotEmpty)
            IconButton(
              tooltip: 'Tümünü Sil',
              onPressed: _clearAll,
              icon: const Icon(Icons.delete_sweep),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _records.isEmpty
              ? const Center(
                  child: Text('Henüz kayıtlı ölçüm yok.'),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Card(
                        child: ListTile(
                          leading: const Icon(Icons.analytics_outlined),
                          title: Text(
                            'Genel Ortalama: ${avgAllBpm!.toStringAsFixed(0)} BPM',
                          ),
                          subtitle: Text('Toplam ${_records.length} kayıt'),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _records.length,
                        itemBuilder: (context, index) {
                          final r = _records[index];
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                child: Text(r.avgBpm.toStringAsFixed(0)),
                              ),
                              title: Text(
                                '${r.avgBpm.toStringAsFixed(0)} BPM • ${r.stressLabel}',
                              ),
                              subtitle: Text(
                                '${_formatDate(r.timestamp)} • RMSSD: ${r.rmssdMs?.toStringAsFixed(0) ?? '--'} ms'
                                '${r.note.isNotEmpty ? '\nNot: ${r.note}' : ''}',
                              ),
                              isThreeLine: r.note.isNotEmpty,
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _delete(r.id),
                              ),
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