import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import 'storage_service.dart';

class AudioPickResult {
  final String path;
  final String title;
  final int durationMs;

  const AudioPickResult({
    required this.path,
    required this.title,
    required this.durationMs,
  });
}

class AudioService {
  final StorageService _storage = const StorageService();
  final StreamController<PlayerState> _stateController =
      StreamController<PlayerState>.broadcast();

  AudioRecorder? _recorder;
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _playerStateSub;

  bool _isRecording = false;
  DateTime? _recordStartTime;
  String? _currentRecordingPath;

  bool get isRecording => _isRecording;

  Stream<PlayerState> get onPlayerStateChanged => _stateController.stream;

  AudioRecorder _ensureRecorder() {
    return _recorder ??= AudioRecorder();
  }

  AudioPlayer _ensurePlayer() {
    if (_player == null) {
      final p = AudioPlayer();
      _player = p;
      _playerStateSub = p.onPlayerStateChanged.listen((state) {
        if (!_stateController.isClosed) {
          _stateController.add(state);
        }
      });
    }
    return _player!;
  }

  Future<bool> startRecording() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      return false;
    }
    final recorder = _ensureRecorder();
    if (!await recorder.hasPermission()) {
      return false;
    }

    await stopPlayback();
    final audioDir = await _storage.getAudioDir();
    final filePath =
        '${audioDir.path}/rec_${DateTime.now().millisecondsSinceEpoch}.m4a';

    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 96000,
        sampleRate: 44100,
      ),
      path: filePath,
    );
    _isRecording = true;
    _recordStartTime = DateTime.now();
    _currentRecordingPath = filePath;
    return true;
  }

  Future<AudioPickResult?> stopRecording() async {
    if (!_isRecording || _recorder == null) return null;
    final path = await _recorder!.stop() ?? _currentRecordingPath;
    _isRecording = false;
    final elapsedMs = _recordStartTime != null
        ? DateTime.now().difference(_recordStartTime!).inMilliseconds
        : 2000;
    _recordStartTime = null;

    if (path == null || !await File(path).exists()) return null;
    return AudioPickResult(
      path: path,
      title: 'Rekaman Suara (${(elapsedMs / 1000).toStringAsFixed(1)} dtk)',
      durationMs: elapsedMs.clamp(500, 15000),
    );
  }

  Future<AudioPickResult?> pickAudioFile() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Pilih Audio untuk Stiker',
      type: FileType.audio,
    );
    if (picked == null || picked.path == null) return null;

    // Copy to internal audio directory so the file stays accessible reliably
    final audioDir = await _storage.getAudioDir();
    final ext = picked.extension?.isNotEmpty == true ? picked.extension : 'm4a';
    final destPath =
        '${audioDir.path}/audio_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await File(picked.path!).copy(destPath);

    final durationMs = await probeDurationMs(destPath);
    return AudioPickResult(
      path: destPath,
      title: picked.name,
      durationMs: durationMs,
    );
  }

  Future<int> probeDurationMs(String filePath) async {
    final probe = AudioPlayer();
    try {
      await probe.setSourceDeviceFile(filePath);
      final duration = await probe.getDuration();
      return (duration?.inMilliseconds ?? 3000).clamp(500, 15000);
    } catch (_) {
      return 3000;
    } finally {
      await probe.dispose();
    }
  }

  Future<void> playAudio(String path, {bool loop = false}) async {
    final player = _ensurePlayer();
    await player.stop();
    await player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
    await player.play(DeviceFileSource(path));
  }

  Future<void> stopPlayback() async {
    if (_player != null) {
      await _player!.stop();
    }
  }

  Future<void> dispose() async {
    if (_isRecording && _recorder != null) {
      await _recorder!.stop();
      _isRecording = false;
    }
    await _recorder?.dispose();
    await _playerStateSub?.cancel();
    await _player?.dispose();
    await _stateController.close();
  }
}
