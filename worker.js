// worker.js — menjalankan bundle.lua (deobfuscator) di dalam Lua 5.4 WASM,
// lalu mendevirtualisasi hasilnya menjadi kode sumber terbaca (devirt.js).
// Semua berjalan di worker agar UI tidak macet selama pipeline besar berjalan.
"use strict";

importScripts("vendor/wasmoon.js");
importScripts("devirt.js");

let enginePromise = null;

async function getEngine() {
  if (!enginePromise) {
    enginePromise = (async () => {
      postMessage({ type: "status", msg: "Memuat mesin Lua 5.4 (WASM)…" });
      const factory = new self.wasmoon.LuaFactory("vendor/glue.wasm");
      const engine = await factory.createEngine();
      postMessage({ type: "status", msg: "Memuat pipeline deobfuscator…" });
      const resp = await fetch("lua/bundle.lua");
      if (!resp.ok) throw new Error("Gagal memuat lua/bundle.lua (HTTP " + resp.status + ")");
      const bundle = await resp.text();
      engine.doStringSync(bundle); // mendefinisikan global DEOBF
      // pastikan API tersedia
      engine.doStringSync("assert(type(DEOBF) == \"table\" and type(DEOBF.run) == \"function\", \"API DEOBF tidak ditemukan di bundle.lua\")");
      return engine;
    })();
  }
  return enginePromise;
}

// Jalankan pipeline Lua sekali, lalu devirtualisasi hasilnya.
function runOnce(engine, code) {
  engine.global.set("DEOBF_IN", String(code));
  engine.global.set("DEOBF_OPTS", String(""));
  const json = engine.doStringSync("return DEOBF.run(DEOBF_IN, DEOBF_OPTS)");
  let r;
  try { r = JSON.parse(json); } catch (e) { return { ok: false, err: "output pipeline tidak valid" }; }
  if (!r.ok) return r;

  // ---- devirtualisasi penuh (Prometheus VM -> kode terbaca) ----
  r.report_steps = r.report_steps || [];
  r.devirt = false;
  r.devirt_stats = null;
  const readable = String(r.readable || "");
  const looksVM = /UPVALS/.test(readable) &&
    /function\s*\(\s*\w+\s*,\s*\w+\s*,\s*\w+\s*,\s*\w+\s*\)/.test(readable) &&
    /return\s*\(\(?\w+\(/.test(readable);
  if (looksVM) {
    try {
      const d = self.DEVIRT.decompile(readable);
      if (d.ok && d.code && d.code.trim().length > 30) {
        const placeholders = (d.code.match(/__devirt_unknown__/g) || []).length;
        // hanya pakai hasil devirt jika tidak terlalu banyak placeholder
        if (placeholders <= 4) {
          r.readable = d.code;
          r.devirt = true;
          r.devirt_stats = d.stats;
          r.devirt_warnings = d.warnings || [];
          if (!r.report_steps.includes("Devirtualisasi-VM penuh")) {
            r.report_steps.push("Devirtualisasi-VM penuh");
          }
        } else {
          r.devirt_warnings = (d.warnings || []).concat(["hasil devirt dibatalkan: terlalu banyak bagian tak-pulih (" + placeholders + ")"]);
        }
      } else if (d.warnings && d.warnings.length) {
        r.devirt_warnings = d.warnings;
      }
    } catch (e) {
      r.devirt_warnings = ["devirt: " + String(e && e.message || e)];
    }
  }
  return r;
}

// Penilaian kualitas hasil: makin kecil makin baik.
function scoreResult(r) {
  if (!r.ok) return 1e9;
  const ph = (String(r.readable || "").match(/__devirt_unknown__/g) || []).length;
  const warns = (r.devirt_warnings || []).length;
  const devirtBonus = r.devirt ? -100 : 0;
  return ph * 10 + warns + devirtBonus;
}

// Timeout lini belakang di sisi worker: pemanggil bisa terminate().
const HARD_LIMIT_MS = 240000; // 4 menit

onmessage = async (ev) => {
  const data = ev.data || {};
  if (data.type !== "decrypt") return;
  const { code, opts, id } = data;
  const t0 = Date.now();

  // pengawas waktu: jika melewati batas, beri tahu utama (utama akan terminate)
  const guard = setTimeout(() => {
    postMessage({ type: "timeout", id, ms: Date.now() - t0 });
    self.close();
  }, HARD_LIMIT_MS);

  try {
    const engine = await getEngine();

    // --- percobaan 1 (dengan devirtualisasi) ---
    postMessage({ type: "status", msg: "Menjalankan pipeline deobfuscasi…" });
    let best = runOnce(engine, code);
    let bestScore = scoreResult(best);

    // --- percobaan 2-3: pipeline Prometheus bergantung pada random; jika
    //     hasil pertama masih menyisakan bagian tak-pulih, coba ulang dan
    //     ambil yang terbaik ---
    const attempts = bestScore > 0 ? 2 : 0;
    for (let i = 0; i < attempts; i++) {
      postMessage({ type: "status", msg: "Mencoba ulang pipeline (percobaan " + (i + 2) + "/3)…" });
      const cand = runOnce(engine, code);
      const sc = scoreResult(cand);
      if (sc < bestScore) { best = cand; bestScore = sc; }
      if (bestScore <= -100 && !(best.devirt_warnings || []).length) break;
    }

    clearTimeout(guard);
    postMessage({
      type: "result",
      id,
      json: JSON.stringify(best),
      ms: Date.now() - t0,
    });
  } catch (err) {
    clearTimeout(guard);
    postMessage({
      type: "error",
      id,
      message: String((err && err.message) || err),
      ms: Date.now() - t0,
    });
  }
};

postMessage({ type: "ready" });
