import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sticker_item.dart';
import '../models/sticker_pack.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';

/// Bottom sheet offering all-in-one direct WhatsApp Sound Sticker delivery via
/// embedded native `wa_bridge.aar` (`audioStickerMessage` protobuf field 134),
/// plus an Offline Gallery fallback (`Movies/StikerKu`).
class SoundStickerWaSheet extends StatefulWidget {
  final StickerItem? item;
  final StickerPack? pack;
  final StorageService storage;
  final bool skipAutoPrepare;

  const SoundStickerWaSheet({
    super.key,
    this.item,
    this.pack,
    this.storage = const StorageService(),
    this.skipAutoPrepare = false,
  });

  static Future<void> show(
    BuildContext context, {
    required StickerItem item,
    StickerPack? pack,
    StorageService storage = const StorageService(),
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.tokens(context).surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SoundStickerWaSheet(
        item: item,
        pack: pack,
        storage: storage,
      ),
    );
  }

  static Future<void> showPairingOnly(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.tokens(context).surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const SoundStickerWaSheet(skipAutoPrepare: false),
    );
  }

  @override
  State<SoundStickerWaSheet> createState() => _SoundStickerWaSheetState();
}

class _SoundStickerWaSheetState extends State<SoundStickerWaSheet>
    with WidgetsBindingObserver {
  final _pairPhoneCtrl = TextEditingController();
  final _targetPhoneCtrl = TextEditingController();

  bool _useCompanion = true;

  // Embedded native WhatsApp bridge state
  WaNativeStatus? _waStatus;
  bool _isCheckingStatus = false;
  bool _isRequestingPair = false;
  bool _isSendingDirect = false;
  String? _pairingCode;
  String? _bridgeError;
  String? _bridgeSuccess;
  String? _sendingStageText;
  bool _showGalleryFallbackCta = false;
  Timer? _pairPollTimer;
  Timer? _sendPollTimer;

  // Offline gallery state
  bool _isPreparingGallery = false;
  bool _galleryPrepared = false;
  String? _savedGalleryPath;
  String? _galleryError;

  bool get _isPairingOnly => widget.item == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.skipAutoPrepare) {
      _loadSavedSettingsAndCheck();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _pairingCode != null &&
        _waStatus?.isPaired != true) {
      _checkBridgeStatus(silent: true);
    }
  }

  void _startPairingPoll() {
    _pairPollTimer?.cancel();
    _pairPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted ||
          _pairingCode == null ||
          _waStatus?.isPaired == true) {
        _pairPollTimer?.cancel();
        _pairPollTimer = null;
        return;
      }
      _checkBridgeStatus(silent: true);
    });
  }

  void _stopPairingPoll() {
    _pairPollTimer?.cancel();
    _pairPollTimer = null;
  }

  void _startSendPoll() {
    _sendPollTimer?.cancel();
    var inFlight = false;
    _sendPollTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) async {
      if (!mounted || !_isSendingDirect) {
        _stopSendPoll();
        return;
      }
      if (inFlight) return;
      inFlight = true;
      try {
        final st = await NativeBridgeService.waBridgeGetStatus();
        if (!mounted || !_isSendingDirect) return;
        setState(() {
          _waStatus = st;
          if (st.logs.isNotEmpty) {
            _sendingStageText = st.logs.last;
          }
        });
      } catch (_) {
        // Ignore transient polling errors while send is in progress
      } finally {
        inFlight = false;
      }
    });
  }

  void _stopSendPoll() {
    _sendPollTimer?.cancel();
    _sendPollTimer = null;
  }

  Future<void> _refreshLogsSilently() async {
    try {
      final st = await NativeBridgeService.waBridgeGetStatus();
      if (!mounted) return;
      setState(() {
        _waStatus = st;
      });
    } catch (_) {}
  }

  Future<void> _loadSavedSettingsAndCheck() async {
    final savedTarget = await NativeBridgeService.getSavedWaTargetPhone();
    if (!mounted) return;
    setState(() {
      _targetPhoneCtrl.text = savedTarget;
    });
    await _checkBridgeStatus();
  }

  Future<void> _checkBridgeStatus({bool silent = false}) async {
    if (_isCheckingStatus) return;
    if (!silent) {
      setState(() {
        _isCheckingStatus = true;
        _bridgeError = null;
      });
    } else {
      _isCheckingStatus = true;
    }
    try {
      final st = await NativeBridgeService.waBridgeGetStatus();
      if (!mounted) return;
      final justPaired = st.isPaired && _waStatus?.isPaired != true;
      setState(() {
        _waStatus = st;
        _isCheckingStatus = false;
        if (st.isPaired) {
          _pairingCode = null;
          _stopPairingPoll();
        } else if (st.lastError != null && st.lastError!.isNotEmpty) {
          _bridgeError = 'Pairing gagal: ${st.lastError}. Minta kode baru.';
          _pairingCode = null;
          _stopPairingPoll();
        }
      });
      if (justPaired) {
        HapticFeedback.mediumImpact();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCheckingStatus = false;
        if (!silent) {
          _bridgeError = e.toString().replaceFirst('Exception: ', '');
        }
      });
    }
  }

  Future<void> _requestPairingCode() async {
    final phone = _pairPhoneCtrl.text.trim();
    if (phone.length < 8) {
      setState(
        () => _bridgeError =
            'Masukkan nomor WhatsApp lengkap (contoh: 08123456789 atau 628123456789).',
      );
      return;
    }
    setState(() {
      _isRequestingPair = true;
      _bridgeError = null;
      _bridgeSuccess = null;
      _pairingCode = null;
    });
    _stopPairingPoll();
    try {
      final code = await NativeBridgeService.waBridgeRequestPairingCode(phone);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _pairingCode = code;
        _isRequestingPair = false;
      });
      _startPairingPoll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRequestingPair = false;
        _bridgeError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _copyCodeAndOpenWhatsApp() async {
    final code = _pairingCode;
    if (code == null || code.isEmpty) return;
    HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Kode $code disalin! Tempel di WhatsApp → Perangkat Tertaut.'),
        ),
      );
    }
    await _openWhatsApp();
  }

  Future<void> _logoutBridge() async {
    setState(() {
      _isCheckingStatus = true;
      _bridgeError = null;
      _bridgeSuccess = null;
    });
    try {
      await NativeBridgeService.waBridgeLogout();
      await _checkBridgeStatus();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isCheckingStatus = false;
          _bridgeError = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _sendDirectSoundSticker() async {
    final item = widget.item;
    if (item == null || _isSendingDirect) return;
    if (!item.hasAudio) {
      setState(
        () => _bridgeError = 'Stiker ini belum memiliki track audio.',
      );
      return;
    }

    setState(() {
      _isSendingDirect = true;
      _bridgeError = null;
      _bridgeSuccess = null;
      _showGalleryFallbackCta = false;
      _sendingStageText = 'Menyiapkan pengiriman Sound Sticker...';
    });
    _startSendPoll();

    try {
      final targetPhone = _targetPhoneCtrl.text.trim();
      await NativeBridgeService.saveWaTargetPhone(targetPhone);

      final packId = widget.pack?.identifier ?? 'stikerku_sound_pack';
      final packName = widget.pack?.name ?? 'StikerKu Sound Pack';
      final publisher = widget.pack?.author ?? 'StikerKu';
      final webpPath = widget.pack != null
          ? await widget.storage.resolveStickerFilePath(
              widget.pack!.identifier,
              item.imageFile,
            )
          : (await _findStickerPathFallback(item)) ?? '';

      if (webpPath.isEmpty || !await File(webpPath).exists()) {
        throw Exception('File WebP stiker tidak ditemukan di penyimpanan.');
      }

      final res = await NativeBridgeService.waBridgeSendSoundSticker(
        webpPath: webpPath,
        audioPath: item.audioPath!,
        packId: packId,
        packName: packName,
        publisher: publisher,
        emojis: item.emojis,
        durationMs: item.audioDurationMs > 0 ? item.audioDurationMs : 3000,
        targetPhone: targetPhone,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _isSendingDirect = false;
        _sendingStageText = null;
        _showGalleryFallbackCta = false;
        _bridgeSuccess =
            'Sound Sticker dengan ikon speaker asli terkirim ke ${res.targetJid ?? 'WhatsApp'}! Buka chat tersebut lalu ketuk Tambah ke Favorit.';
      });
      await _checkBridgeStatus();
    } on PlatformException catch (e) {
      if (!mounted) return;
      final msg = e.message ?? e.code;
      final lower = msg.toLowerCase();
      final showFallback =
          e.code == 'AUDIO_OPUS_FAILED' ||
          e.code == 'SEND_TIMEOUT' ||
          lower.contains('opus') ||
          lower.contains('batas waktu') ||
          lower.contains('timeout');
      setState(() {
        _isSendingDirect = false;
        _sendingStageText = null;
        _bridgeError = msg;
        _showGalleryFallbackCta = showFallback;
      });
      await _refreshLogsSilently();
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      final lower = msg.toLowerCase();
      final showFallback =
          lower.contains('opus') ||
          lower.contains('batas waktu') ||
          lower.contains('timeout');
      setState(() {
        _isSendingDirect = false;
        _sendingStageText = null;
        _bridgeError = msg;
        _showGalleryFallbackCta = showFallback;
      });
      await _refreshLogsSilently();
    } finally {
      _stopSendPoll();
    }
  }

  Future<String?> _findStickerPathFallback(StickerItem item) async {
    final packs = await widget.storage.loadPacks();
    for (final p in packs) {
      if (p.stickers.any((s) => s.id == item.id)) {
        return widget.storage.resolveStickerFilePath(
          p.identifier,
          item.imageFile,
        );
      }
    }
    return null;
  }

  Future<void> _prepareClipForGalleryIfNeeded() async {
    final item = widget.item;
    if (item == null ||
        _galleryPrepared ||
        _isPreparingGallery ||
        widget.skipAutoPrepare) {
      return;
    }
    if (!item.hasAudio) {
      setState(
        () => _galleryError = 'Stiker ini belum memiliki track audio.',
      );
      return;
    }

    final frames = item.renderedFramePaths
        .where((p) => File(p).existsSync())
        .toList();
    if (frames.isEmpty &&
        item.previewPngPath != null &&
        File(item.previewPngPath!).existsSync()) {
      frames.add(item.previewPngPath!);
    }
    if (frames.isEmpty) {
      setState(
        () => _galleryError =
            'Frame visual stiker tidak ditemukan untuk ekspor.',
      );
      return;
    }

    setState(() {
      _isPreparingGallery = true;
      _galleryError = null;
    });

    try {
      final safeName = item.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final fileName =
          '${safeName.isEmpty ? 'stikerku' : safeName}_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final saved = await NativeBridgeService.saveSoundStickerClipToGallery(
        framePaths: frames,
        frameDurationMs: item.frameDurationMs,
        audioPath: item.audioPath!,
        fileName: fileName,
      );
      if (mounted) {
        setState(() {
          _isPreparingGallery = false;
          _galleryPrepared = true;
          _savedGalleryPath = saved;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isPreparingGallery = false;
          _galleryError = 'Gagal menyiapkan klip ke Galeri: $e';
        });
      }
    }
  }

  Future<void> _openWhatsApp() async {
    HapticFeedback.lightImpact();
    final opened = await NativeBridgeService.openWhatsApp();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'WhatsApp tidak ditemukan di perangkat ini.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _stopPairingPoll();
    _stopSendPoll();
    WidgetsBinding.instance.removeObserver(this);
    _pairPhoneCtrl.dispose();
    _targetPhoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTheme.tokens(context);
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.md,
          AppSpacing.xl,
          MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: tokens.borderSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: tokens.audioAmber.withValues(alpha: 0.18),
                  child: Icon(Icons.volume_up_rounded, color: tokens.audioAmber),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isPairingOnly
                            ? 'Tautkan WhatsApp (Di HP)'
                            : 'Kirim Sound Sticker Asli WA',
                        style: textTheme.titleMedium,
                      ),
                      Text(
                        _isPairingOnly
                            ? 'Hubungkan sekali pakai Kode 8-Digit agar bisa kirim Sound Sticker 🔊 langsung tanpa PC'
                            : 'Memunculkan ikon speaker asli pada "${widget.item!.name}" langsung dari HP',
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (!_isPairingOnly) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    key: const Key('sound_tab_companion'),
                    label: const Text('Kirim Langsung 🔊 (Di HP)'),
                    selected: _useCompanion,
                    onSelected: (_) => setState(() => _useCompanion = true),
                  ),
                  ChoiceChip(
                    key: const Key('sound_tab_gallery'),
                    label: const Text('Jalur Galeri (Offline)'),
                    selected: !_useCompanion,
                    onSelected: (_) {
                      setState(() => _useCompanion = false);
                      _prepareClipForGalleryIfNeeded();
                    },
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (_isPairingOnly || _useCompanion)
              _buildOnDeviceBody(tokens, textTheme)
            else
              _buildGalleryBody(tokens, textTheme),
          ],
        ),
      ),
    );
  }

  Widget _buildOnDeviceBody(StikerKuTokens tokens, TextTheme textTheme) {
    final isPaired = _waStatus?.isPaired == true;
    final isConnected = _waStatus?.isConnected == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: (isPaired ? tokens.emerald : tokens.surfaceElevated)
                .withValues(alpha: isPaired ? 0.14 : 1.0),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: isPaired ? tokens.emerald : tokens.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              Icon(
                isPaired
                    ? Icons.check_circle_rounded
                    : Icons.phonelink_setup_rounded,
                size: 20,
                color: isPaired ? tokens.emeraldBright : tokens.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isPaired
                          ? (isConnected
                              ? 'Terhubung Langsung (Di HP)'
                              : 'Siap Kirim (Mode Hemat Baterai)')
                          : 'WhatsApp Belum Ditautkan',
                      style: textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (isPaired)
                      Text(
                        _waStatus?.userName?.isNotEmpty == true
                            ? '${_waStatus!.userName} (${_waStatus?.userJid ?? ''})'
                            : (_waStatus?.userJid ?? 'Tersambung otomatis saat kirim'),
                        style: textTheme.labelSmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('companion_check_status_btn'),
                tooltip: 'Periksa Status Koneksi',
                onPressed: _isCheckingStatus ? null : _checkBridgeStatus,
                icon: _isCheckingStatus
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
              if (isPaired)
                TextButton(
                  onPressed: _isCheckingStatus ? null : _logoutBridge,
                  child: const Text('Putus'),
                ),
            ],
          ),
        ),
        if (!isPaired) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('wa_pair_phone_input'),
                  controller: _pairPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor WA Anda (08xxx / 628xxx)',
                    hintText: '628123456789',
                    prefixIcon: Icon(Icons.phone_android_rounded),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                key: const Key('wa_request_pair_btn'),
                onPressed: _isRequestingPair ? null : _requestPairingCode,
                child: _isRequestingPair
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Kode Pair'),
              ),
            ],
          ),
          if (_pairingCode != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.audioAmber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: tokens.audioAmber.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          _pairingCode!,
                          key: const Key('wa_pairing_code_text'),
                          style: textTheme.headlineSmall?.copyWith(
                            color: tokens.audioAmber,
                            letterSpacing: 3,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Salin Kode Pairing',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _pairingCode!));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Kode pairing disalin!'),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded),
                      ),
                    ],
                  ),
                  Text(
                    'Buka WhatsApp → Perangkat Tertaut → Tautkan Perangkat → Tautkan dengan Nomor Telepon, lalu tempel kode ini. Layanan sementara aktif di notifikasi agar koneksi tidak tertidur saat Anda pindah ke WhatsApp (otomatis mati begitu tertaut).',
                    style: textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          key: const Key('wa_copy_and_open_btn'),
                          onPressed: _copyCodeAndOpenWhatsApp,
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('Salin Kode & Buka WA'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Cek Status Sekarang',
                        onPressed: () => _checkBridgeStatus(),
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
        if (!_isPairingOnly) ...[
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('companion_target_input'),
            controller: _targetPhoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Nomor Tujuan (Opsional)',
              hintText: 'Kosongkan = kirim ke Chat Sendiri agar jadi Favorit',
              prefixIcon: Icon(Icons.person_rounded),
            ),
          ),
        ],
        if ((_waStatus?.logs.isNotEmpty ?? false)) ...[
          const SizedBox(height: AppSpacing.sm),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('wa_diagnostic_logs_tile'),
              tilePadding: const EdgeInsets.symmetric(horizontal: 4),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text(
                'Log Koneksi (Diagnostik)',
                style: textTheme.labelMedium?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: tokens.studioCanvasBg,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: tokens.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: _waStatus!.logs.join('\n')),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Log diagnostik disalin!'),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_all_rounded, size: 16),
                          label: const Text('Salin Log'),
                        ),
                      ),
                      SelectableText(
                        _waStatus!.logs.join('\n'),
                        style: textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_bridgeError != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            _bridgeError!,
            style: textTheme.bodySmall?.copyWith(color: tokens.dangerCoral),
          ),
          if (_showGalleryFallbackCta && !_isPairingOnly) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('wa_fallback_gallery_btn'),
              onPressed: () {
                setState(() => _useCompanion = false);
                _prepareClipForGalleryIfNeeded();
              },
              icon: const Icon(Icons.photo_library_rounded, size: 18),
              label: const Text('Pakai Jalur Galeri (Offline)'),
            ),
          ],
        ],
        if (_bridgeSuccess != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.emerald.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: tokens.emerald),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _bridgeSuccess!,
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _openWhatsApp,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Buka WhatsApp'),
                ),
              ],
            ),
          ),
        ],
        if (!_isPairingOnly) ...[
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton.icon(
            key: const Key('companion_send_sound_sticker_btn'),
            onPressed: _isSendingDirect ? null : _sendDirectSoundSticker,
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.audioAmber,
              foregroundColor: tokens.onAudioAmber,
            ),
            icon: _isSendingDirect
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: tokens.onAudioAmber,
                    ),
                  )
                : const Icon(Icons.send_rounded),
            label: Text(
              _isSendingDirect
                  ? 'Mengirim audioStickerMessage...'
                  : 'Kirim Sound Sticker Asli ke WA 🔊',
            ),
          ),
          if (_isSendingDirect && _sendingStageText != null) ...[
            const SizedBox(height: 8),
            Text(
              _sendingStageText!,
              key: const Key('wa_sending_stage_text'),
              textAlign: TextAlign.center,
              style: textTheme.labelSmall?.copyWith(
                color: tokens.textSecondary,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildGalleryBody(StikerKuTokens tokens, TextTheme textTheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_isPreparingGallery)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.surfaceElevated,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: tokens.audioAmber,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Menyiapkan klip ke Galeri (Movies/StikerKu)...',
                    style: textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          )
        else if (_galleryError != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.dangerCoral.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Text(
              _galleryError!,
              style: textTheme.bodySmall?.copyWith(color: tokens.dangerCoral),
            ),
          )
        else if (_savedGalleryPath != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.emerald.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: tokens.emerald.withValues(alpha: 0.4)),
            ),
            child: Text(
              'Klip siap di Galeri ($_savedGalleryPath). Catatan: menu Buat Stiker bersuara resmi WA hanya muncul pada akun yang sudah mendapat rollout fitur dari Meta.',
              style: textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        _StepGuideTile(
          number: '1',
          text:
              'Buka chat WhatsApp → ketuk ikon Stiker → pilih Buat Stiker (Create Sticker).',
          tokens: tokens,
          textTheme: textTheme,
        ),
        const SizedBox(height: 8),
        _StepGuideTile(
          number: '2',
          text: 'Pilih klip paling atas dari folder StikerKu di Galeri.',
          tokens: tokens,
          textTheme: textTheme,
        ),
        const SizedBox(height: 8),
        _StepGuideTile(
          number: '3',
          text: 'Kirim ke chat — stiker bersuara akan muncul ber-ikon speaker.',
          tokens: tokens,
          textTheme: textTheme,
        ),
        const SizedBox(height: AppSpacing.lg),
        ElevatedButton.icon(
          key: const Key('sound_sticker_open_wa_btn'),
          onPressed: _isPreparingGallery ? null : _openWhatsApp,
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('Buka WhatsApp Sekarang'),
        ),
      ],
    );
  }
}

class _StepGuideTile extends StatelessWidget {
  final String number;
  final String text;
  final StikerKuTokens tokens;
  final TextTheme textTheme;

  const _StepGuideTile({
    required this.number,
    required this.text,
    required this.tokens,
    required this.textTheme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.audioAmber.withValues(alpha: 0.2),
            shape: BoxShape.circle,
          ),
          child: Text(
            number,
            style: textTheme.labelSmall?.copyWith(
              color: tokens.audioAmber,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: textTheme.bodySmall)),
      ],
    );
  }
}
