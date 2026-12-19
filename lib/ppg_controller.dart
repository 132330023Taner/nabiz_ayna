import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:permission_handler/permission_handler.dart';
import 'ppg_models.dart';
import 'ppg_processor.dart';

class _WorkerRequest {
  final int width;
  final int height;
  final int formatGroupIndex;
  final List<Uint8List> planesBytes;
  final List<int> bytesPerRow;
  final List<int> bytesPerPixel;

  _WorkerRequest({
    required this.width,
    required this.height,
    required this.formatGroupIndex,
    required this.planesBytes,
    required this.bytesPerRow,
    required this.bytesPerPixel,
  });
}

class PpgController {
  CameraController? _camera;
  final PpgProcessor _processor = PpgProcessor();

  final _samplesController = StreamController<List<PpgSample>>.broadcast();
  final _metricsController = StreamController<PpgMetrics>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  Stream<List<PpgSample>> get samplesStream => _samplesController.stream;
  Stream<PpgMetrics> get metricsStream => _metricsController.stream;
  Stream<String> get errorStream => _errorController.stream;

  Isolate? _workerIsolate;
  SendPort? _workerSendPort;
  ReceivePort? _workerReplyPort;
  Completer<void>? _workerReady;

  DateTime? _startTime;
  PpgMetrics _lastMetrics = PpgMetrics.empty;
  bool _busy = false;
  bool _disposed = false;
  int _frameCounter = 0;

  CameraController? get cameraController => _camera;
  PpgMetrics get lastMetrics => _lastMetrics;

  Future<void> _ensureWorker() async {
    if (_workerSendPort != null) return;
    _workerReady = Completer<void>();
    _workerReplyPort = ReceivePort();

    _workerIsolate = await Isolate.spawn(
      _workerEntry,
      _workerReplyPort!.sendPort,
    );

    _workerReplyPort!.listen((message) {
      if (message is SendPort) {
        _workerSendPort = message;
        if (!(_workerReady?.isCompleted ?? true)) {
          _workerReady!.complete();
        }
      } else if (message is double && !_disposed) {
        final t = _startTime == null
            ? 0.0
            : DateTime.now().difference(_startTime!).inMilliseconds / 1000.0;

        _processor.addSample(t, message);
        _frameCounter++;

        if (_frameCounter % 2 == 0) {
          _samplesController.add(_processor.recentSamples);
          final metrics = _processor.computeMetrics();
          _lastMetrics = metrics;
          _metricsController.add(metrics);
        }
        _busy = false;
      }
    });

    await _workerReady!.future;
  }

  static void _workerEntry(SendPort mainSendPort) {
    final port = ReceivePort();
    mainSendPort.send(port.sendPort);

    port.listen((msg) {
      if (msg is _WorkerRequest) {
        mainSendPort.send(_extractRedChannelMean(msg));
      }
    });
  }

  static double _extractRedChannelMean(_WorkerRequest req) {
    final width = req.width;
    final height = req.height;
    final roiW = (width * 0.3).toInt().clamp(1, width);
    final roiH = (height * 0.3).toInt().clamp(1, height);
    final startX = (width - roiW) ~/ 2;
    final startY = (height - roiH) ~/ 2;

    if (req.formatGroupIndex == ImageFormatGroup.bgra8888.index &&
        req.planesBytes.isNotEmpty) {
      final bytes = req.planesBytes[0];
      final stride = req.bytesPerRow[0];
      double sum = 0;
      int count = 0;
      for (int y = startY; y < startY + roiH; y += 2) {
        final row = y * stride;
        for (int x = startX; x < startX + roiW; x += 2) {
          final idx = row + x * 4;
          if (idx + 2 < bytes.length) {
            sum += bytes[idx + 2];
            count++;
          }
        }
      }
      return count > 0 ? sum / count : 0;
    }

    final planeIdx = req.planesBytes.length > 2 ? 2 : 0;
    final bytes = req.planesBytes[planeIdx];
    final stride = req.bytesPerRow[planeIdx];
    final pixelStride =
        req.bytesPerPixel[planeIdx] > 0 ? req.bytesPerPixel[planeIdx] : 1;
    final isChroma = planeIdx == 2;

    double sum = 0;
    int count = 0;
    for (int y = startY; y < startY + roiH; y += 2) {
      final sy = isChroma ? y ~/ 2 : y;
      final row = sy * stride;
      for (int x = startX; x < startX + roiW; x += 2) {
        final sx = isChroma ? x ~/ 2 : x;
        final idx = row + sx * pixelStride;
        if (idx >= 0 && idx < bytes.length) {
          sum += bytes[idx];
          count++;
        }
      }
    }
    return count > 0 ? sum / count : 0;
  }

  Future<void> start() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      _errorController.add('Kamera izni verilmedi.');
      return;
    }

    await _ensureWorker();

    final cameras = await availableCameras();
    final backCam = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
    );

    final formatGroup =
        Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420;

    _camera = CameraController(
      backCam,
      ResolutionPreset.low,
      enableAudio: false,
      imageFormatGroup: formatGroup,
    );

    await _camera!.initialize();
    try {
      await _camera!.setExposureMode(ExposureMode.locked);
      await _camera!.setFocusMode(FocusMode.locked);
    } catch (_) {}
    await _camera!.setFlashMode(FlashMode.torch);

    _processor.reset();
    _lastMetrics = PpgMetrics.empty;
    _frameCounter = 0;
    _startTime = DateTime.now();

    await _camera!.startImageStream((CameraImage image) {
      if (_busy || _disposed || _workerSendPort == null) return;
      _busy = true;

      final req = _WorkerRequest(
        width: image.width,
        height: image.height,
        formatGroupIndex: image.format.group.index,
        planesBytes:
            image.planes.map((p) => Uint8List.fromList(p.bytes)).toList(),
        bytesPerRow: image.planes.map((p) => p.bytesPerRow).toList(),
        bytesPerPixel:
            image.planes.map((p) => p.bytesPerPixel ?? 1).toList(),
      );
      _workerSendPort!.send(req);
    });
  }

  MeasurementRecord buildSummaryRecord({
    required int durationSec,
    String note = '',
  }) {
    return _processor.buildRecord(
      durationSec: durationSec,
      metrics: _lastMetrics,
      note: note,
    );
  }

  Future<void> stop() async {
    try {
      if (_camera != null && _camera!.value.isStreamingImages) {
        await _camera!.stopImageStream();
      }
      await _camera?.setFlashMode(FlashMode.off);
    } catch (_) {}
    await _camera?.dispose();
    _camera = null;
    _busy = false;
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    _workerIsolate?.kill(priority: Isolate.immediate);
    _workerReplyPort?.close();
    await _samplesController.close();
    await _metricsController.close();
    await _errorController.close();
  }
}