import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;

enum _Step { blink, turn, smile }

/// Asks the user to do random actions in front of the camera, then takes their photo.
/// Pops with the path of a small JPG, or null if cancelled.
class LivenessCaptureScreen extends StatefulWidget {
  const LivenessCaptureScreen({super.key});

  @override
  State<LivenessCaptureScreen> createState() => _LivenessCaptureScreenState();
}

class _LivenessCaptureScreenState extends State<LivenessCaptureScreen> {
  final FaceDetector _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      enableTracking: true,
      performanceMode: FaceDetectorMode.fast,
    ),
  );
  final List<_Step> _steps = List.of(_Step.values)..shuffle(Random.secure());

  CameraController? _camera;
  int _index = 0;
  int? _faceId;
  bool _eyesWereOpen = false;
  bool _eyesClosed = false;
  bool _busy = false;
  bool _capturing = false;
  String _hint = 'Look straight at the camera';
  String? _error;
  int _frames = 0;
  DateTime _lastRun = DateTime.fromMillisecondsSinceEpoch(0);
  String _debug = 'starting';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cameras = await availableCameras();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      final controller = CameraController(
        front,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
      await controller.startImageStream(_onFrame);
    } catch (e) {
      debugPrint('Liveness camera error: $e');
      if (mounted) {
        setState(
          () => _error =
              'Couldn\'t open the front camera. Allow camera access in Settings and try again.',
        );
      }
    }
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || _capturing || !mounted) return;
    final now = DateTime.now();
    if (now.difference(_lastRun).inMilliseconds < 200)
      return; // about 5 checks a second
    _lastRun = now;
    _busy = true;
    _frames++;
    try {
      final rotation = InputImageRotationValue.fromRawValue(
        _camera!.description.sensorOrientation,
      );
      final format = InputImageFormatValue.fromRawValue(image.format.raw);
      if (rotation == null || format == null) {
        _setDebug(
          'frame $_frames: bad format ${image.format.raw} / rotation ${_camera!.description.sensorOrientation}',
        );
        return;
      }

      final faces = await _detector.processImage(
        InputImage.fromBytes(
          bytes: image.planes.first.bytes,
          metadata: InputImageMetadata(
            size: Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: format,
            bytesPerRow: image.planes.first.bytesPerRow,
          ),
        ),
      );
      _setDebug(
        'frame $_frames: ${faces.length} face(s), ${image.width}x${image.height}, ${format.name}',
      );
      if (mounted && !_capturing) await _check(faces);
    } catch (e) {
      debugPrint('Face detection error: $e');
      _setDebug('frame $_frames error: $e');
    } finally {
      _busy = false;
    }
  }

  void _setDebug(String text) {
    if (mounted && _frames % 5 == 0 ||
        text.contains('error') ||
        text.contains('bad')) {
      setState(() => _debug = text);
    }
  }

  void _restart(String hint) {
    setState(() {
      _index = 0;
      _faceId = null;
      _eyesWereOpen = false;
      _eyesClosed = false;
      _hint = hint;
    });
  }

  Future<void> _check(List<Face> faces) async {
    if (faces.length != 1) {
      _restart(
        faces.isEmpty ? 'Put your face in the frame' : 'Only one face, please',
      );
      return;
    }
    final face = faces.first;
    if (_faceId != null && face.trackingId != _faceId) {
      _restart('Let\'s start again. Stay in the frame');
      return;
    }
    _faceId = face.trackingId;

    final left = face.leftEyeOpenProbability ?? 0.5;
    final right = face.rightEyeOpenProbability ?? 0.5;
    final open = left > 0.8 && right > 0.8;
    final closed = left < 0.2 && right < 0.2;
    final yaw = (face.headEulerAngleY ?? 0).abs();

    if (_index >= _steps.length) {
      if (open && yaw < 10) {
        await _capture();
      } else {
        setState(() => _hint = 'Now look straight and keep still');
      }
      return;
    }

    var done = false;
    switch (_steps[_index]) {
      case _Step.blink:
        if (open && _eyesClosed) done = true;
        if (open) _eyesWereOpen = true;
        if (closed && _eyesWereOpen) _eyesClosed = true;
      case _Step.turn:
        done = yaw > 25;
      case _Step.smile:
        done = (face.smilingProbability ?? 0) > 0.8;
    }

    setState(() {
      if (done) _index++;
      _hint = _index >= _steps.length
          ? 'Now look straight and keep still'
          : switch (_steps[_index]) {
              _Step.blink => 'Blink your eyes',
              _Step.turn => 'Turn your head to one side',
              _Step.smile => 'Smile',
            };
    });
  }

  Future<void> _capture() async {
    _capturing = true;
    try {
      await _camera!.stopImageStream();
      final shot = await _camera!.takePicture();
      final path = await compute(_shrink, shot.path);
      if (mounted) Navigator.of(context).pop(path);
    } catch (e) {
      debugPrint('Capture error: $e');
      if (mounted) {
        setState(
          () => _error = 'Couldn\'t take your photo. Go back and try again.',
        );
      }
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    _detector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Scaffold(
      appBar: AppBar(title: const Text('Face check')),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : camera == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(child: Center(child: CameraPreview(camera))),
                Text(_debug, style: const TextStyle(fontSize: 11)),
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _hint,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Keeps the photo small (about 30-60KB).
String _shrink(String path) {
  final decoded = img.decodeImage(File(path).readAsBytesSync())!;
  final small = img.copyResize(img.bakeOrientation(decoded), width: 480);
  final out = '${path}_small.jpg';
  File(out).writeAsBytesSync(img.encodeJpg(small, quality: 65));
  return out;
}
