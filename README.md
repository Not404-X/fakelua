# Prometheus Web Deobfuscator

Website statis untuk **mendekripsi (deobfuscate) kode Lua** yang di-obfuscate dengan
[Prometheus Lua Obfuscator](https://github.com/prometheus-lua/Prometheus) — termasuk
hasil dari situs [wearedevs.net/obfuscator](https://wearedevs.net/obfuscator) (v1.0.0).

Caranya sama seperti saat kamu meng-obfuscate di web, tapi dibalik:
**tempel kode → tekan tombol *Decrypt* → dapat kode asli.**

Semuanya berjalan **100% di browser** (Lua 5.4 via WebAssembly), tanpa server, tanpa
backend — kode kamu tidak pernah dikirim ke mana pun.

## Fitur

### Devirtualisasi Penuh (baru)
Untuk file hasil preset Strong/WeAreDevs (VM), alat ini **mengembalikan kode sumber asli** — bukan lagi dispatch `pos == 123`:

- dispatch tree VM dibedah menjadi CFG per fungsi
- Anti-Tamper, decryptor string internal VM, dan bookkeeping upvalue dibuang
- string terenkripsi di dalam VM dipulihkan lewat dekriptor statis (PRNG M/A/K/S8 diekstrak dari handler, divalidasi dengan pasangan yang sudah diketahui)
- strukturisasi control flow: `while`, `if/else`, `for-in` + closure anonim
- percobaan ulang otomatis (3x) dan pemilihan hasil terbaik

## Fitur

- **Satu tombol Decrypt** — tempel kode di textarea, tekan tombol, selesai.
- **Devirtualisasi Vmify** — membalik bytecode VM Prometheus (termasuk lapisan dari preset Strong) kembali ke kode Lua biasa.
- **Dekripsi string** — EncryptStrings (PRNG), ConstantArray (base64/base85 + rotasi), SplitStrings.
- **Netralisasi Anti-Tamper / WatermarkCheck** — pemeriksaan baris & jebakan infinite-loop dimatikan.
- **Perbaikan otomatis** — kode tempelan yang terpotong (`end` hilang) dicoba diperbaiki dulu.
- **Dua bentuk hasil**:
  - *Hasil terbaca* — rapi + indentasi, variabel di-rename, siap dibaca.
  - *Satu-baris (anti-tamper safe)* — jika versi rapi masih menyentuh pemeriksaan nomor baris Anti-Tamper, pakai versi ini; dijamin berjalan karena seluruh kode ada di baris 1.
- **Laporan** — daftar pass yang berjalan, jumlah string/konstanta/fungsi VM yang dipulihkan.
- **Contoh siap uji** — menu *Muat contoh* berisi file obfuscated sungguhan.
- Privasi total: tidak ada request jaringan kecuali memuat file situsnya sendiri.

## Cara pasang di GitHub Pages (3 langkah)

1. **Upload isi ZIP ini ke repositorimu**
   - Buat repo baru di GitHub (mis. `lua-deobfuscator`), atau fork.
   - Upload **semua file** di dalam folder ZIP ini ke root repo
     (`index.html`, `app.js`, `worker.js`, `style.css`, folder `lua/`, `vendor/`, `examples/`, file ini).
   - Lewati file `.nojekyll` juga — jangan dihapus, itu yang mencegah GitHub
     memproses folder `vendor/` secara salah.
2. **Aktifkan Pages**
   - Buka repo → **Settings → Pages**.
   - Pada *Build and deployment → Source*, pilih **Deploy from a branch**.
   - Branch: `main`, folder: `/ (root)` → **Save**.
3. **Tunggu ± 1 menit**, lalu buka `https://<username>.github.io/<nama-repo>/`
   (alamatnya muncul di halaman Settings → Pages).

> Semua path di situs ini **relatif**, jadi aman untuk GitHub *project pages*
> (URL bertingkat `/nama-repo/`).

### Jalankan di komputer sendiri (opsional)

```bash
python3 -m http.server 8080     # lalu buka http://localhost:8080
```

Jangan dibuka langsung via `file://index.html` — browser memblokir Web Worker
dan fetch `.wasm` di protokol `file://`.

## Cara pakai

1. Salin seluruh kode hasil obfuscator (dari `--[[ v1.0.0 ...` sampai baris terakhir).
2. Tempel ke textarea atas. (Kode terpotong tidak masalah — dicoba diperbaiki otomatis.)
3. Tekan **Decrypt** (atau `Ctrl+Enter`).
4. Tab **Hasil terbaca** untuk kode asli yang rapi; tab **Satu-baris** jika hasilnya
   masih menyentuh pemeriksaan anti-tamper; tab **Laporan** untuk ringkasan.
5. **Salin** / **Unduh .lua** untuk menyimpan hasilnya.

## Cara kerja

```
browser
└── app.js (UI) ── worker.js (Web Worker, UI tidak macet)
                    └── vendor/wasmoon.js + vendor/glue.wasm   ← Lua 5.4 (WASM)
                        └── lua/bundle.lua                      ← deobfuscator + lib Prometheus
                                                                  (22 modul, string-in/string-out,
                                                                   return JSON)
```

- `lua/bundle.lua` berisi 10 pass balikan: `unwrap`, `vm` (devirtualisasi), `fold`,
  `proxify`, `constarray`, `splitstrings`, `encstrings`, `antitamper`, `inline`, `rename`.
- Decoder dari kode obfuscated dijalankan di **sandbox** (tanpa `io`/`os`/`load`) dengan
  batas instruksi, sehingga kode jahat tidak bisa menggantung browser.
- Versi CLI (tanpa browser) tersedia di paket `prometheus-deobfuscator` terpisah:
  `lua5.1 deobfuscator.lua input.lua -o output.lua`.

## Keterbatasan

- Membutuhkan browser modern dengan WebAssembly (Chrome/Firefox/Safari/Edge versi
  beberapa tahun terakhir semua aman).
- File sangat besar (± >1 MB) bisa memakan waktu puluhan detik — masih berjalan,
  tapi sabar; status waktu tampil di sebelah tombol.
- Optimasi *Minify-only* atau file yang **bukan** produk Prometheus tidak diubah
  (laporan akan menyatakan tidak ada pola terdeteksi).
- Hasil deobfuscasi terbaik untuk preset Weak/Medium/Strong milik Prometheus;
  konfigurasi kustom yang eksotis mungkin hanya sebagian terpulihkan.

## Kredit

- [Prometheus](https://github.com/prometheus-lua/Prometheus) oleh levno-710 —
  obfuscator yang dibalik oleh tool ini (parser/unparser-nya digunakan ulang).
- [wasmoon](https://github.com/ceifa/wasmoon) — Lua 5.4 di WebAssembly.

Lisensi: MIT.
