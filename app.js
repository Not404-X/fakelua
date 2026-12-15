// app.js — UI: tempel kode, tekan Decrypt, tampilkan hasil.
"use strict";

(function () {
  const $ = (id) => document.getElementById(id);
  const el = {
    input: $("input"),
    decrypt: $("btn-decrypt"),
    clear: $("btn-clear"),
    example: $("example"),
    status: $("status"),
    timer: $("timer"),
    error: $("error"),
    resultPane: $("result-pane"),
    autofix: $("autofix-note"),
    copy: $("btn-copy"),
    download: $("btn-download"),
    tabs: Array.prototype.slice.call(document.querySelectorAll(".tab")),
    outReadable: $("out-readable"),
    outRunnable: $("out-runnable"),
    outReport: $("out-report"),
  };

  let worker = null;
  let busy = false;
  let timerHandle = null;
  let t0 = 0;
  let currentTab = "readable";
  let lastResult = { readable: "", runnable: "" };

  function setStatus(msg) { el.status.textContent = msg || ""; }
  function showError(msg) {
    el.error.hidden = false;
    el.error.textContent = msg;
  }
  function clearError() { el.error.hidden = true; el.error.textContent = ""; }

  function startTimer() {
    t0 = Date.now();
    el.timer.textContent = "0.0s";
    timerHandle = setInterval(() => {
      el.timer.textContent = ((Date.now() - t0) / 1000).toFixed(1) + "s";
    }, 100);
  }
  function stopTimer(finalText) {
    if (timerHandle) { clearInterval(timerHandle); timerHandle = null; }
    el.timer.textContent = finalText || "";
  }

  function ensureWorker() {
    if (worker) return worker;
    worker = new Worker("worker.js");
    worker.onmessage = onWorkerMessage;
    worker.onerror = (e) => {
      busy = false;
      el.decrypt.disabled = false;
      setStatus("Siap.");
      stopTimer("gagal");
      showError("Worker error: " + (e.message || "tidak diketahui"));
    };
    return worker;
  }

  function fmtReport(r) {
    const lines = [];
    const steps = r.report_steps || [];
    lines.push("== Laporan Deobfuscasi ==");
    lines.push("");
    lines.push("Pass yang berjalan : " + (steps.length ? steps.join(", ") : "(tidak ada transformasi terdeteksi — file mungkin bukan hasil Prometheus)"));
    if (r.devirt) {
      lines.push("Devirtualisasi penuh : YA — kode sumber asli dipulihkan dari VM");
      if (r.devirt_stats) {
        lines.push("  fungsi dipulihkan  : " + (r.devirt_stats.functions || 0));
        lines.push("  string dari VM     : " + (r.devirt_stats.stringsResolved || 0) + " didekripsi + " + (r.devirt_stats.stringsInferred || 0) + " diinfer");
      }
      const dw = r.devirt_warnings || [];
      if (dw.length) {
        lines.push("  peringatan devirt  :");
        dw.forEach((w) => lines.push("    - " + w));
      }
    }
    lines.push("String didekripsi          : " + (r.report_strings || 0));
    lines.push("Konstanta dipulihkan       : " + (r.report_constants || 0));
    lines.push("Fungsi VM dipulihkan       : " + (r.report_vmf || 0) + " (blok: " + (r.report_vmb || 0) + ")");
    lines.push("Anti-Tamper dinetralkan    : " + (r.report_at ? "ya" : "tidak"));
    lines.push("Perbaikan otomatis (end hilang): " + (r.autofixed ? "ya" : "tidak"));
    lines.push("Waktu proses               : " + r.ms + " ms");
    if (r.report_warnings && r.report_warnings.length) {
      lines.push("");
      lines.push("Peringatan:");
      r.report_warnings.forEach((w) => lines.push("  - " + w));
    }
    if (r.logs) {
      lines.push("");
      lines.push("Log rinci:");
      r.logs.split("\n").forEach((l) => lines.push("  " + l));
    }
    return lines.join("\n");
  }

  function onWorkerMessage(ev) {
    const d = ev.data || {};
    if (d.type === "status") { setStatus(d.msg); return; }
    if (d.type === "result") {
      let r;
      try { r = JSON.parse(d.json); }
      catch (e) {
        busy = false; el.decrypt.disabled = false;
        stopTimer((d.ms / 1000).toFixed(1) + "s");
        showError("Output pipeline tidak valid: " + e.message);
        return;
      }
      busy = false; el.decrypt.disabled = false;
      stopTimer((d.ms / 1000).toFixed(1) + "s");
      clearError();

      if (!r.ok) {
        showError("Gagal: " + (r.err || "alasan tidak diketahui") + (r.logs ? "\n\nLog:\n" + r.logs : ""));
        setStatus("Gagal memproses.");
        return;
      }

      lastResult = { readable: r.readable || "", runnable: r.runnable || "" };
      el.outReadable.textContent = lastResult.readable || "(kosong)";
      el.outRunnable.textContent = lastResult.runnable || "(kosong)";
      el.outReport.textContent = fmtReport(r);

      if (r.autofixed) {
        el.autofix.hidden = false;
        el.autofix.textContent = "Catatan: kode tempelan tampak TERPOTONG saat menyalin — satu 'end' yang hilang disisipkan otomatis agar bisa diproses.";
      } else {
        el.autofix.hidden = true;
      }

      const steps = r.report_steps || [];
      setStatus(r.devirt
        ? "Selesai — kode asli dipulihkan penuh dari VM (" + steps.length + " pass, " + (r.report_strings || 0) + " string didekripsi)."
        : steps.length
          ? "Selesai — " + steps.length + " pass dijalankan, " + (r.report_strings || 0) + " string didekripsi."
          : "Selesai — tidak ada pola Prometheus yang terdeteksi (hasil = input).");
      el.resultPane.hidden = false;
      switchTab("readable");
      return;
    }
    if (d.type === "error") {
      busy = false; el.decrypt.disabled = false;
      stopTimer((d.ms / 1000).toFixed(1) + "s");
      showError("Error: " + d.message);
      setStatus("Gagal memproses.");
      return;
    }
    if (d.type === "timeout") {
      busy = false; el.decrypt.disabled = false;
      stopTimer((d.ms / 1000).toFixed(1) + "s");
      showError("Proses melebihi batas waktu (" + Math.round(d.ms / 1000) + " s) dan dihentikan. Coba dengan kode yang lebih kecil, atau gunakan versi CLI.");
      setStatus("Dihentikan (timeout).");
      worker = null; // worker sudah close
      return;
    }
  }

  function doDecrypt() {
    if (busy) return;
    const code = el.input.value;
    if (!code.trim()) { showError("Textarea masih kosong — tempel dulu kode obfuscated-nya."); return; }
    clearError();
    busy = true;
    el.decrypt.disabled = true;
    setStatus("Menyiapkan mesin…");
    startTimer();
    const w = ensureWorker();
    try { w.postMessage({ type: "decrypt", code, opts: "", id: Date.now() }); }
    catch (e) {
      // worker mungkin sudah mati (timeout sebelumnya) — buat baru
      worker = null; busy = false; el.decrypt.disabled = false; stopTimer();
      ensureWorker().postMessage({ type: "decrypt", code, opts: "", id: Date.now() });
      busy = true; el.decrypt.disabled = true; startTimer();
    }
  }

  function switchTab(name) {
    currentTab = name;
    el.tabs.forEach((b) => b.classList.toggle("active", b.dataset.tab === name));
    el.outReadable.classList.toggle("active", name === "readable");
    el.outRunnable.classList.toggle("active", name === "runnable");
    el.outReport.classList.toggle("active", name === "report");
  }

  function activeText() {
    if (currentTab === "readable") return lastResult.readable;
    if (currentTab === "runnable") return lastResult.runnable;
    return el.outReport.textContent;
  }

  el.decrypt.addEventListener("click", doDecrypt);
  el.input.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key === "Enter") doDecrypt();
  });
  el.clear.addEventListener("click", () => {
    el.input.value = "";
    clearError();
    el.resultPane.hidden = true;
    setStatus("Siap.");
    el.input.focus();
  });
  el.example.addEventListener("change", async () => {
    const p = el.example.value;
    if (!p) return;
    try {
      const r = await fetch(p);
      if (!r.ok) throw new Error("HTTP " + r.status);
      el.input.value = await r.text();
      clearError();
      setStatus("Contoh dimuat — tekan Decrypt.");
    } catch (e) {
      showError("Gagal memuat contoh: " + e.message);
    }
    el.example.selectedIndex = 0;
  });
  el.tabs.forEach((b) => b.addEventListener("click", () => switchTab(b.dataset.tab)));
  el.copy.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(activeText());
      setStatus("Tersalin ke clipboard.");
    } catch (e) {
      // fallback textarea sementara
      const ta = document.createElement("textarea");
      ta.value = activeText();
      document.body.appendChild(ta);
      ta.select();
      document.execCommand("copy");
      ta.remove();
      setStatus("Tersalin ke clipboard (fallback).");
    }
  });
  el.download.addEventListener("click", () => {
    const text = activeText() || "";
    const name = currentTab === "runnable" ? "hasil.run.lua"
      : currentTab === "report" ? "laporan.txt" : "hasil.deobf.lua";
    const blob = new Blob([text], { type: "text/plain;charset=utf-8" });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = name;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 5000);
  });
})();
