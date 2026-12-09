import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import 'native_bridge_service.dart';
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
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  AudioRecorder? _recorder;
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _playerPosSub;
  Timer? _rangeTimer;

  bool _isRecording = false;
  DateTime? _recordStartTime;
  String? _currentRecordingPath;

  bool get isRecording => _isRecording;

  Stream<PlayerState> get onPlayerStateChanged => _stateController.stream;
  Stream<Duration> get onPositionChanged => _positionController.stream;

  AudioRecorder _ensureRecorder() {
    return _recorder ??= AudioRecorder();
  }

  AudioPlayer _ensurePlayer() {
    if (_player == null) {
      final p = AudioPlayer();
      _player = p;
      _playerStateSub = p.onPlayerStateChanged.listen((state) {
        if (state != PlayerState.playing) {
          _rangeTimer?.cancel();
        }
        if (!_stateController.isClosed) {
          _stateController.add(state);
        }
      });
      _playerPosSub = p.onPositionChanged.listen((pos) {
        if (!_positionController.isClosed) {
          _positionController.add(pos);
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
    return pickAudioFileRaw(clampTo15Seconds: true);
  }

  /// Picks an audio file and preserves its true full duration (so the trimmer
  /// sheet can slice any 1-10s segment from long tracks).
  Future<AudioPickResult?> pickAudioFileRaw({
    bool clampTo15Seconds = false,
  }) async {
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

    final durationMs = await probeFullDurationMs(destPath);
    return AudioPickResult(
      path: destPath,
      title: picked.name,
      durationMs: clampTo15Seconds ? durationMs.clamp(500, 15000) : durationMs,
    );
  }

  /// Lets the user pick a video file and extracts its audio track into .m4a
  /// so it can be trimmed directly inside the editor.
  Future<AudioPickResult?> pickVideoAndExtractAudio() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Pilih Video untuk Diambil Audionya',
      type: FileType.video,
    );
    if (picked == null || picked.path == null) return null;

    final videoPath = picked.path!;
    final audioDir = await _storage.getAudioDir();
    final outPath =
        '${audioDir.path}/vid_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
    final rawDuration = await probeFullDurationMs(videoPath);
    final endMs = rawDuration.clamp(1000, 60000);
    final extracted = await NativeBridgeService.extractAudioFromVideo(
      videoPath: videoPath,
      startMs: 0,
      endMs: endMs,
      outputPath: outPath,
    );
    if (extracted == null || !await File(extracted).exists()) {
      return null;
    }
    final durationMs = await probeFullDurationMs(extracted);
    return AudioPickResult(
      path: extracted,
      title: 'Audio dari ${picked.name}',
      durationMs: durationMs,
    );
  }

  Future<int> probeFullDurationMs(String filePath) async {
    if (Platform.isAndroid) {
      final nativeMs = await NativeBridgeService.getAudioDurationMs(filePath);
      if (nativeMs >= 500) return nativeMs;
    }
    final probe = AudioPlayer();
    try {
      await probe.setSourceDeviceFile(filePath);
      final duration = await probe.getDuration();
      return (duration?.inMilliseconds ?? 3000).clamp(500, 3600000);
    } catch (_) {
      return 3000;
    } finally {
      await probe.dispose();
    }
  }

  Future<int> probeDurationMs(String filePath) async {
    final full = await probeFullDurationMs(filePath);
    return full.clamp(500, 15000);
  }

  Future<void> playAudio(String path, {bool loop = false}) async {
    _rangeTimer?.cancel();
    final player = _ensurePlayer();
    await player.stop();
    await player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
    await player.play(DeviceFileSource(path));
  }

  Future<void> playRange(
    String path, {
    required int startMs,
    required int endMs,
    bool loop = false,
  }) async {
    _rangeTimer?.cancel();
    final safeStart = startMs.clamp(0, 3600000);
    final safeEnd = endMs <= safeStart ? safeStart + 1000 : endMs;
    final clipMs = safeEnd - safeStart;

    final player = _ensurePlayer();
    await player.stop();
    await player.setReleaseMode(ReleaseMode.stop);
    await player.play(
      DeviceFileSource(path),
      position: Duration(milliseconds: safeStart),
    );
    _rangeTimer = Timer(Duration(milliseconds: clipMs), () async {
      if (loop) {
        await playRange(path, startMs: safeStart, endMs: safeEnd, loop: true);
      } else {
        await stopPlayback();
      }
    });
  }

  Future<void> stopPlayback() async {
    _rangeTimer?.cancel();
    if (_player != null) {
      await _player!.stop();
    }
  }

  Future<void> dispose() async {
    _rangeTimer?.cancel();
    if (_isRecording && _recorder != null) {
      await _recorder!.stop();
      _isRecording = false;
    }
    await _recorder?.dispose();
    await _playerStateSub?.cancel();
    await _playerPosSub?.cancel();
    await _player?.dispose();
    await _stateController.close();
    await _positionController.close();
  }
}
