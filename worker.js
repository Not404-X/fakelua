// worker.js — menjalankan bundle.lua (deobfuscator) di dalam Lua 5.4 WASM.
// Semua berjalan di worker agar UI tidak macet selama pipeline besar berjalan.
"use strict";

importScripts("vendor/wasmoon.js");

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
    postMessage({ type: "status", msg: "Menjalankan pipeline deobfuscasi…" });
    engine.global.set("DEOBF_IN", String(code));
    engine.global.set("DEOBF_OPTS", String(opts || ""));
    const json = engine.doStringSync("return DEOBF.run(DEOBF_IN, DEOBF_OPTS)");
    clearTimeout(guard);
    postMessage({
      type: "result",
      id,
      json,
      ms: Date.now() - t0,
      engineMs: Math.round(Date.now() - t0),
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
