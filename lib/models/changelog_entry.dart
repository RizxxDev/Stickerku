const String appCurrentVersion = '1.2.0';

enum ChangelogCategory {
  feature,
  fix,
  improvement;

  String get label => switch (this) {
        ChangelogCategory.feature => 'Baru',
        ChangelogCategory.fix => 'Perbaikan',
        ChangelogCategory.improvement => 'Peningkatan',
      };
}

class ChangelogItem {
  final ChangelogCategory category;
  final String title;
  final String description;

  const ChangelogItem({
    required this.category,
    required this.title,
    required this.description,
  });
}

class ChangelogRelease {
  final String version;
  final String date;
  final String summary;
  final bool isLatest;
  final List<ChangelogItem> items;

  const ChangelogRelease({
    required this.version,
    required this.date,
    required this.summary,
    this.isLatest = false,
    required this.items,
  });
}

const List<ChangelogRelease> appChangelogReleases = [
  ChangelogRelease(
    version: 'v1.2.0',
    date: 'Desember 2026',
    summary:
        'Video stiker lebih mulus hingga 20 FPS, perbaikan total pemutaran audio di WhatsApp, dan halaman Riwayat Pembaruan.',
    isLatest: true,
    items: [
      ChangelogItem(
        category: ChangelogCategory.feature,
        title: 'Halaman Riwayat Pembaruan (Changelog)',
        description:
            'Pantau catatan rilis setiap versi langsung dari tombol riwayat di layar utama lengkap dengan filter Baru, Perbaikan, dan Peningkatan.',
      ),
      ChangelogItem(
        category: ChangelogCategory.feature,
        title: 'Pemilih FPS Video Tinggi (Auto / 10 / 12 / 15 / 20 FPS)',
        description:
            'Kini klip video 10 detik tidak lagi terkunci di 6 FPS (60 frame) — mendukung hingga 200 frame dengan mode Auto 10–15 FPS.',
      ),
      ChangelogItem(
        category: ChangelogCategory.improvement,
        title: 'Encoder WebP Streaming Anti-OOM & Fast-Path Render',
        description:
            'Memproses frame satu per satu agar hemat RAM, memprioritaskan FPS pilihan lewat soft-scale sebelum mengurangi frame, dan menyalin langsung frame tanpa edit.',
      ),
      ChangelogItem(
        category: ChangelogCategory.fix,
        title: 'Perbaikan Audio Stiker "Tidak Dapat Memutar Suara"',
        description:
            'Mengganti muxer Ogg/Opus bawaan Android dengan muxer RFC 7845 murni, validasi decode lokal, serta melengkapi MediaKeyTimestamp pada payload WhatsApp.',
      ),
    ],
  ),
  ChangelogRelease(
    version: 'v1.1.0',
    date: 'Desember 2026',
    summary:
        'Pengiriman Sound Sticker All-in-One dalam 1 APK tanpa PC dan editor timeline video ala CapCut.',
    items: [
      ChangelogItem(
        category: ChangelogCategory.feature,
        title: 'Kirim Sound Sticker Asli Langsung dari HP (1 APK)',
        description:
            'Integrasi wa_bridge.aar dengan pairing kode 8-digit tanpa QR serta opsi Mode HD Sound Sticker hingga 950 KB.',
      ),
      ChangelogItem(
        category: ChangelogCategory.feature,
        title: 'Timeline Potong Video ala CapCut (Maks 10 Detik)',
        description:
            'Dilengkapi filmstrip thumbnail, handle kiri/kanan, geser rentang penuh, toggle Penuh 1:1 / Fit Utuh, dan playhead loop otomatis.',
      ),
      ChangelogItem(
        category: ChangelogCategory.fix,
        title: 'Perbaikan Sinkronisasi Trim Video, Pairing, & Antrian Audio',
        description:
            'Ekstraksi frame berbasis PTS MediaCodec akurat, Foreground Service sementara saat pairing kode WA, serta perbaikan deadlock & timeout encoder Opus.',
      ),
    ],
  ),
  ChangelogRelease(
    version: 'v1.0.0',
    date: 'Desember 2026',
    summary:
        'Rilis perdana studio pembuat stiker WhatsApp statis, bergerak, bersuara, dan arsip .wastickers.',
    items: [
      ChangelogItem(
        category: ChangelogCategory.feature,
        title: 'Studio Editor Stiker 8 Tool & Auto Cutout AI',
        description:
            'Penghapusan latar otomatis ML Kit, Magic Wand, kuas gambar, teks, emoji, outline putih, dan 5 preset animasi gerak.',
      ),
      ChangelogItem(
        category: ChangelogCategory.feature,
        title: 'Audio Studio & Ekspor/Impor .wastickers Extended',
        description:
            'Rekam suara, potong audio lewat tampilan waveform, serta ekspor/impor paket .wastickers lengkap dengan audio.',
      ),
      ChangelogItem(
        category: ChangelogCategory.improvement,
        title: 'Tema Studio Gelap / Terang / Sistem',
        description:
            'Antarmuka kontras tinggi dengan tipografi offline Cabinet Grotesk dan Plus Jakarta Sans.',
      ),
    ],
  ),
];
