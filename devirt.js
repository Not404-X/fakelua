// ============================================================================
// devirt.js — Devirtualizer + decompiler penuh untuk output VM
// Prometheus/WeAreDevs. Berjalan di Web Worker (bukan module).
// ============================================================================
"use strict";

// ============================================================================
// devirt.js — Devirtualizer penuh untuk output pipeline Prometheus/WeAreDevs.
//
// Input : kode hasil pipeline (string sudah didekripsi, dispatch `if pos == K`
//         sudah diratakan oleh pass vm.lua).
// Output: kode Lua terbaca yang setara dengan script asli, atau null jika
//         pola VM tidak dikenali / analisis gagal (pemanggil fallback).
//
// Tahapan:
//   1. Tokenizer + parser Lua (subset luas, cukup untuk keluaran unparser).
//   2. Ekstraksi mesin VM: interpreter (function(pos,args,upvals,proxy)),
//      pabrik closure (f/h/i/j/k/l/o => jumlah parameter), daftar handler.
//   3. Klasifikasi handler => ops tiga-alamat + transfer kontrol.
//   4. Penemuan closure (root + nested via pabrik) + pemetaan upvalue box.
//   5. Pelepasan machinery (Anti-Tamper, decryptor string VM, refcount).
//   6. Dekompilasi: CFG -> strukturisasi (while/if/for-in) -> emit Lua.
// ============================================================================
"use strict";

// ---------------------------------------------------------------------------
// 1. TOKENIZER
// ---------------------------------------------------------------------------
function luaLex(src) {
  const toks = [];
  let i = 0, line = 1;
  const n = src.length;
  const isNameStart = (c) => /[A-Za-z_]/.test(c);
  const isName = (c) => /[A-Za-z0-9_]/.test(c);
  const isDigit = (c) => /[0-9]/.test(c);
  while (i < n) {
    const c = src[i];
    if (c === "\n") { line++; i++; continue; }
    if (c === " " || c === "\t" || c === "\r") { i++; continue; }
    if (c === "-" && src[i + 1] === "-") {
      // komentar: --[[ ]] atau -- sampai akhir baris
      if (src[i + 2] === "[" && src[i + 3] === "[") {
        const end = src.indexOf("]]", i + 4);
        const seg = src.slice(i, end < 0 ? n : end + 2);
        line += (seg.match(/\n/g) || []).length;
        i = end < 0 ? n : end + 2;
      } else {
        const end = src.indexOf("\n", i);
        i = end < 0 ? n : end;
      }
      continue;
    }
    if (c === "[" && (src[i + 1] === "[" || (src[i + 1] === "=" && /\[=*\[/.test(src.slice(i))))) {
      const m = /^\[(=*)\[/.exec(src.slice(i));
      if (m) {
        const close = "]" + m[1] + "]";
        const end = src.indexOf(close, i + m[0].length);
        const seg = src.slice(i, end < 0 ? n : end + close.length);
        toks.push({ t: "str", v: seg.slice(m[0].length, end < 0 ? undefined : end - i - m[0].length), line });
        line += (seg.match(/\n/g) || []).length;
        i = end < 0 ? n : end + close.length;
        continue;
      }
    }
    if (c === '"' || c === "'") {
      let j = i + 1, out = "";
      while (j < n) {
        const d = src[j];
        if (d === "\\") {
          const e = src[j + 1];
          if (e === "n") out += "\n";
          else if (e === "t") out += "\t";
          else if (e === "r") out += "\r";
          else if (e === "\\") out += "\\";
          else if (e === '"') out += '"';
          else if (e === "'") out += "'";
          else if (e === "\n") { out += "\n"; line++; }
          else if (/[0-9]/.test(e)) {
            // \ddd (hingga 3 digit) atau \xHH
            let k = j + 1, num = "";
            while (k < n && /[0-9]/.test(src[k]) && num.length < 3) { num += src[k]; k++; }
            out += String.fromCharCode(parseInt(num, 10));
            j = k - 2;
          } else if (e === "x" || e === "X") {
            let k = j + 2, hex = "";
            while (k < n && /[0-9a-fA-F]/.test(src[k]) && hex.length < 2) { hex += src[k]; k++; }
            out += String.fromCharCode(parseInt(hex, 16));
            j = k - 2;
          } else if (e === "z") {
            let k = j + 2;
            while (k < n && /\s/.test(src[k])) k++;
            j = k - 2;
          } else out += e;
          j += 2;
          continue;
        }
        if (d === c) { j++; break; }
        if (d === "\n") line++;
        out += d;
        j++;
      }
      toks.push({ t: "str", v: out, line });
      i = j;
      continue;
    }
    if (isDigit(c) || (c === "." && isDigit(src[i + 1]))) {
      let j = i;
      if (c === "0" && (src[i + 1] === "x" || src[i + 1] === "X")) {
        j = i + 2;
        while (j < n && /[0-9a-fA-F]/.test(src[j])) j++;
        toks.push({ t: "num", v: parseInt(src.slice(i + 2, j), 16), line });
        i = j;
        continue;
      }
      while (j < n && /[0-9]/.test(src[j])) j++;
      if (src[j] === ".") { j++; while (j < n && /[0-9]/.test(src[j])) j++; }
      if (src[j] === "e" || src[j] === "E") {
        let k = j + 1;
        if (src[k] === "+" || src[k] === "-") k++;
        if (isDigit(src[k])) { j = k; while (j < n && /[0-9]/.test(src[j])) j++; }
      }
      toks.push({ t: "num", v: parseFloat(src.slice(i, j)), line });
      i = j;
      continue;
    }
    if (isNameStart(c)) {
      let j = i;
      while (j < n && isName(src[j])) j++;
      const w = src.slice(i, j);
      if (["and", "or", "not", "nil", "true", "false", "local", "function", "end",
           "if", "then", "else", "elseif", "while", "do", "for", "in", "return",
           "repeat", "until", "break", "goto"].includes(w)) {
        toks.push({ t: "kw", v: w, line });
      } else {
        toks.push({ t: "name", v: w, line });
      }
      i = j;
      continue;
    }
    // operator
    const three = src.substr(i, 3);
    const two = src.substr(i, 2);
    if (three === "...") { toks.push({ t: "kw", v: "...", line }); i += 3; continue; }
    if (["//", "==", "~=", "<=", ">=", "..", "<<", ">>", "::"].includes(two)) {
      toks.push({ t: "op", v: two, line });
      i += 2;
      continue;
    }
    if ("+-*/%^#<>=(){}[];:,.".includes(c)) {
      toks.push({ t: "op", v: c, line });
      i++;
      continue;
    }
    throw new Error("devirt: karakter tak dikenal '" + c + "' baris " + line);
  }
  toks.push({ t: "eof", v: "", line });
  return toks;
}

// ---------------------------------------------------------------------------
// 2. PARSER LUa (menghasilkan AST sederhana)
//    Blok: array statement. AST node:
//      {k:'local', names, exprs}  {k:'assign', targets, exprs}
//      {k:'if', clauses:[{cond, body}], elseBody}
//      {k:'while', cond, body}    {k:'repeat', body, cond}
//      {k:'fornum', var, a, b, step, body} {k:'forin', names, exprs, body}
//      {k:'return', exprs}        {k:'break'} {k:'do', body}
//      {k:'callstat', expr}       {k:'localfunc', name, params, isVararg, body}
//      {k:'funcstat', target, params, isVararg, body}
//    Ekspresi:
//      {k:'nil'|'true'|'false'|'num', v} {k:'str', v} {k:'vararg'}
//      {k:'name', v} {k:'idx', o, key} {k:'call', fn, args} {k:'meth', o, name, args}
//      {k:'func', params, isVararg, body} {k:'tbl', fields:[{key,value}]}
//      {k:'bin', op, a, b} {k:'un', op, e}
// ---------------------------------------------------------------------------
function luaParse(src) {
  const toks = luaLex(src);
  let p = 0;
  const peek = (o) => toks[p + (o || 0)];
  const next = () => toks[p++];
  const expect = (t, v) => {
    const tk = next();
    if (tk.t !== t || (v !== undefined && tk.v !== v)) {
      throw new Error("devirt: harap " + (v || t) + " dapat " + tk.v + " (" + tk.t + ") baris " + tk.line);
    }
    return tk;
  };
  const isOp = (v) => peek().t === "op" && peek().v === v;
  const isKw = (v) => peek().t === "kw" && peek().v === v;
  const acceptOp = (v) => { if (isOp(v)) { next(); return true; } return false; };
  const acceptKw = (v) => { if (isKw(v)) { next(); return true; } return false; };

  const UNARY_PREC = 12;
  const BIN_PREC = {
    "or": 1, "and": 2,
    "<": 3, ">": 3, "<=": 3, ">=": 3, "~=": 3, "==": 3,
    "..": 5, "+": 6, "-": 6, "*": 7, "/": 7, "%": 7, "//": 7,
    "^": 10,
  };
  const RIGHT_ASSOC = { "^": true };

  function parseBlock(endKws) {
    const stmts = [];
    for (;;) {
      while (acceptOp(";")) {}
      const tk = peek();
      if (tk.t === "eof" || (tk.t === "kw" && endKws.includes(tk.v))) break;
      const s = parseStatement();
      if (s) stmts.push(s);
      if (s && (s.k === "return")) { while (acceptOp(";")) {} break; }
    }
    return stmts;
  }

  function parseStatement() {
    if (acceptKw("local")) {
      if (acceptKw("function")) {
        const name = expect("name").v;
        const { params, isVararg, body } = parseFuncBody();
        return { k: "localfunc", name, params, isVararg, body };
      }
      const names = [expect("name").v];
      while (acceptOp(",")) names.push(expect("name").v);
      const exprs = [];
      if (acceptOp("=")) {
        exprs.push(parseExpr());
        while (acceptOp(",")) exprs.push(parseExpr());
      }
      return { k: "local", names, exprs };
    }
    if (acceptKw("if")) {
      const clauses = [{ cond: parseExpr(), body: (expectKwThen(), parseBlock(["elseif", "else", "end"])) }];
      while (acceptKw("elseif")) {
        clauses.push({ cond: parseExpr(), body: (expectKwThen(), parseBlock(["elseif", "else", "end"])) });
      }
      let elseBody = null;
      if (acceptKw("else")) elseBody = parseBlock(["end"]);
      expectKwEnd();
      return { k: "if", clauses, elseBody };
    }
    if (acceptKw("while")) {
      const cond = parseExpr();
      expectKwDo();
      const body = parseBlock(["end"]);
      expectKwEnd();
      return { k: "while", cond, body };
    }
    if (acceptKw("repeat")) {
      const body = parseBlock(["until"]);
      expectKwUntil();
      const cond = parseExpr();
      return { k: "repeat", body, cond };
    }
    if (acceptKw("for")) {
      const name1 = expect("name").v;
      if (acceptOp("=")) {
        const a = parseExpr(); expectOpComma();
        const b = parseExpr();
        let step = null;
        if (acceptOp(",")) step = parseExpr();
        expectKwDo();
        const body = parseBlock(["end"]);
        expectKwEnd();
        return { k: "fornum", var: name1, a, b, step, body };
      }
      const names = [name1];
      while (acceptOp(",")) names.push(expect("name").v);
      expectKwIn();
      const exprs = [parseExpr()];
      while (acceptOp(",")) exprs.push(parseExpr());
      expectKwDo();
      const body = parseBlock(["end"]);
      expectKwEnd();
      return { k: "forin", names, exprs, body };
    }
    if (acceptKw("function")) {
      // function a.b.c:d() ... end
      let target = { k: "name", v: expect("name").v };
      let isMethod = false;
      for (;;) {
        if (acceptOp(".")) target = { k: "idx", o: target, key: { k: "str", v: expect("name").v } };
        else if (acceptOp(":")) { target = { k: "idx", o: target, key: { k: "str", v: expect("name").v } }; isMethod = true; break; }
        else break;
      }
      const { params, isVararg, body } = parseFuncBody(isMethod);
      return { k: "funcstat", target, params, isVararg, body };
    }
    if (acceptKw("return")) {
      const exprs = [];
      const tk = peek();
      const isEnd = tk.t === "eof" || (tk.t === "kw" && ["end", "else", "elseif", "until"].includes(tk.v)) || (tk.t === "op" && tk.v === ";");
      if (!isEnd) {
        exprs.push(parseExpr());
        while (acceptOp(",")) exprs.push(parseExpr());
      }
      return { k: "return", exprs };
    }
    if (acceptKw("do")) {
      const body = parseBlock(["end"]);
      expectKwEnd();
      return { k: "do", body };
    }
    if (acceptKw("break")) return { k: "break" };
    if (isKw("goto")) { next(); return { k: "goto", label: expect("name").v }; }
    if (isOp("::")) { next(); const label = expect("name").v; expectOp("::"); return { k: "label", label }; }
    // assignment / call statement
    const e = parseSuffixed();
    const first = simplifyLvalue(e);
    if (acceptOp("=")) {
      const tg = [first];
      while (acceptOp(",")) tg.push(simplifyLvalue(parseSuffixed()));
      const exprs = [parseExpr()];
      while (acceptOp(",")) exprs.push(parseExpr());
      return { k: "assign", targets: tg, exprs };
    }
    if (isOp(",")) {
      // multi-target: a, b = x, y
      const tg = [first];
      while (acceptOp(",")) tg.push(simplifyLvalue(parseSuffixed()));
      expect("op", "=");
      const exprs = [parseExpr()];
      while (acceptOp(",")) exprs.push(parseExpr());
      return { k: "assign", targets: tg, exprs };
    }
    if (e.node && (e.node.k === "call" || e.node.k === "meth")) return { k: "callstat", expr: e.node };
    throw new Error("devirt: statement tidak valid (ekspresi '" + (e.node ? e.node.k : "?") + "') baris " + peek().line);
  }
  function expectKwThen() { expect("kw", "then"); }
  function expectKwEnd() { expect("kw", "end"); }
  function expectKwDo() { expect("kw", "do"); }
  function expectKwIn() { expect("kw", "in"); }
  function expectKwUntil() { expect("kw", "until"); }
  function expectOpComma() { expect("op", ","); }
  function simplifyLvalue(e) { return e.node || e; }

  function parseFuncBody(isMethod) {
    expect("op", "(");
    const params = [];
    if (isMethod) params.push("self");
    let isVararg = false;
    if (!isOp(")")) {
      for (;;) {
        if (acceptKw("...")) { isVararg = true; break; }
        params.push(expect("name").v);
        if (!acceptOp(",")) break;
      }
    }
    expect("op", ")");
    const body = parseBlock(["end"]);
    expectKwEnd();
    return { params, isVararg, body };
  }

  function parseExpr(limit) {
    limit = limit === undefined ? 0 : limit;
    let left;
    const tk = peek();
    if (tk.t === "kw" && tk.v === "not") { next(); left = { k: "un", op: "not", e: parseExpr(UNARY_PREC) }; }
    else if (tk.t === "op" && tk.v === "-") { next(); left = { k: "un", op: "-", e: parseExpr(UNARY_PREC) }; }
    else if (tk.t === "op" && tk.v === "#") { next(); left = { k: "un", op: "#", e: parseExpr(UNARY_PREC) }; }
    else left = parseSimple();
    for (;;) {
      const op = peek();
      let prec = -1;
      if (op.t === "kw" && (op.v === "and" || op.v === "or")) prec = BIN_PREC[op.v];
      else if (op.t === "op" && BIN_PREC[op.v] !== undefined) prec = BIN_PREC[op.v];
      if (prec <= limit || prec < 0) break;
      next();
      const rhs = parseExpr(RIGHT_ASSOC[op.v] ? prec - 1 : prec);
      left = { k: "bin", op: op.v, a: left, b: rhs };
    }
    return left;
  }

  function parseSimple() {
    const tk = next();
    if (tk.t === "num") return { k: "num", v: tk.v };
    if (tk.t === "str") return { k: "str", v: tk.v };
    if (tk.t === "kw" && tk.v === "nil") return { k: "nil" };
    if (tk.t === "kw" && tk.v === "true") return { k: "true" };
    if (tk.t === "kw" && tk.v === "false") return { k: "false" };
    if (tk.t === "kw" && tk.v === "...") return { k: "vararg" };
    if (tk.t === "kw" && tk.v === "function") {
      const { params, isVararg, body } = parseFuncBody();
      return { k: "func", params, isVararg, body };
    }
    if (tk.t === "op" && tk.v === "-") { /* handled elsewhere */ }
    if (tk.t === "op" && tk.v === "(") {
      const e = parseExpr();
      expect("op", ")");
      return parseSuffixedTail({ node: e }).node;
    }
    if (tk.t === "op" && tk.v === "{") return parseTable();
    if (tk.t === "name") return parseSuffixedTail({ node: { k: "name", v: tk.v } }).node;
    throw new Error("devirt: ekspresi tak terduga '" + tk.v + "' baris " + tk.line);
  }

  function parseTable() {
    const fields = [];
    while (!isOp("}")) {
      if (acceptOp("[")) {
        const key = parseExpr();
        expect("op", "]");
        expect("op", "=");
        fields.push({ key, value: parseExpr() });
      } else if (peek().t === "name" && peek(1).t === "op" && peek(1).v === "=") {
        const key = { k: "str", v: next().v };
        next();
        fields.push({ key, value: parseExpr() });
      } else {
        fields.push({ key: null, value: parseExpr() });
      }
      if (!acceptOp(",") && !acceptOp(";")) break;
    }
    expect("op", "}");
    return { k: "tbl", fields };
  }

  function parseSuffixed() {
    const tk = next();
    if (tk.t !== "name") throw new Error("devirt: harap nama, dapat '" + tk.v + "' baris " + tk.line);
    return parseSuffixedTail({ node: { k: "name", v: tk.v } }).node;
  }

  function parseSuffixedTail(base) {
    let node = base.node;
    for (;;) {
      if (acceptOp(".")) {
        node = { k: "idx", o: node, key: { k: "str", v: expect("name").v } };
      } else if (acceptOp("[")) {
        const key = parseExpr();
        expect("op", "]");
        node = { k: "idx", o: node, key };
      } else if (acceptOp(":")) {
        const name = expect("name").v;
        node = { k: "meth", o: node, name, args: parseCallArgs() };
      } else if (isOp("(") || isOp('"') || isOp("'") || isOp("{")) {
        node = { k: "call", fn: node, args: parseCallArgs() };
      } else break;
    }
    return { node };
  }

  function parseCallArgs() {
    if (acceptOp("(")) {
      const args = [];
      if (!isOp(")")) {
        args.push(parseExpr());
        while (acceptOp(",")) args.push(parseExpr());
      }
      expect("op", ")");
      return args;
    }
    if (isOp('"') || isOp("'")) return [{ k: "str", v: next().v }];
    if (isOp("{")) return [parseTable()];
    throw new Error("devirt: argumen panggilan tidak valid baris " + peek().line);
  }

  const block = parseBlock(["eof"]);
  if (peek().t !== "eof") throw new Error("devirt: sisa token setelah blok utama: '" + peek().v + "' baris " + peek().line);
  return block;
}

// ---------------------------------------------------------------------------
// 3. UTIL EKSPRESI
// ---------------------------------------------------------------------------
const STD_GLOBALS = new Set([
  "string", "table", "math", "io", "os", "coroutine", "debug", "bit", "bit32",
  "print", "pairs", "ipairs", "next", "unpack", "pcall", "xpcall", "select",
  "tostring", "tonumber", "type", "error", "assert", "rawget", "rawset",
  "rawequal", "rawlen", "setmetatable", "getmetatable", "require", "dofile",
  "load", "loadstring", "collectgarbage", "_G", "_VERSION", "newproxy",
  "getfenv", "setfenv", "module",
]);

function isJunkEnvName(name) {
  // nama acak ala Prometheus: campuran huruf besar/kecil & angka, >= 10 karakter
  if (name.length < 10) return false;
  return /^[A-Za-z0-9]+$/.test(name) && /[a-z]/.test(name) && /[A-Z0-9]/.test(name);
}

function exprEq(a, b) {
  if (a === b) return true;
  if (!a || !b) return false;
  if (a.k !== b.k) return false;
  switch (a.k) {
    case "num": case "str": return a.v === b.v;
    case "nil": case "true": case "false": case "vararg": return true;
    case "name": return a.v === b.v;
    case "bin": return a.op === b.op && exprEq(a.a, b.a) && exprEq(a.b, b.b);
    case "un": return a.op === b.op && exprEq(a.e, b.e);
    case "idx": return exprEq(a.o, b.o) && exprEq(a.key, b.key);
    case "call": return exprEq(a.fn, b.fn) && a.args.length === b.args.length && a.args.every((x, ix) => exprEq(x, b.args[ix]));
    default: return false;
  }
}

function exprIsPure(e) {
  if (!e) return true;
  switch (e.k) {
    case "num": case "str": case "nil": case "true": case "false": case "vararg": case "name": return true;
    case "bin": return exprIsPure(a1(e)) && exprIsPure(a2(e));
    case "un": return exprIsPure(e.e);
    case "idx": return exprIsPure(e.o) && exprIsPure(e.key);
    case "tbl": return e.fields.every((f) => (!f.key || exprIsPure(f.key)) && exprIsPure(f.value));
    case "func": return false; // pembuatan closure: jangan diduplikasi
    case "call": case "meth": return false;
    default: return false;
  }
  function a1(x) { return x.a; } function a2(x) { return x.b; }
}

function exprHasCall(e) {
  if (!e) return false;
  switch (e.k) {
    case "call": case "meth": case "func": return true;
    case "bin": return exprHasCall(e.a) || exprHasCall(e.b);
    case "un": return exprHasCall(e.e);
    case "idx": return exprHasCall(e.o) || exprHasCall(e.key);
    case "tbl": return e.fields.some((f) => exprHasCall(f.key) || exprHasCall(f.value));
    default: return false;
  }
}

function exprUsesVar(e, name) {
  if (!e) return false;
  switch (e.k) {
    case "name": return e.v === name;
    case "bin": return exprUsesVar(e.a, name) || exprUsesVar(e.b, name);
    case "un": return exprUsesVar(e.e, name);
    case "idx": return exprUsesVar(e.o, name) || exprUsesVar(e.key, name);
    case "call": return exprUsesVar(e.fn, name) || e.args.some((x) => exprUsesVar(x, name));
    case "meth": return exprUsesVar(e.o, name);
    case "tbl": return e.fields.some((f) => exprUsesVar(f.key, name) || exprUsesVar(f.value, name));
    default: return false;
  }
}

// ---------------------------------------------------------------------------
// 4. EKSTRAKSI MESIN VM DARI AST
// ---------------------------------------------------------------------------
function extractVM(block) {
  // cari assignment `X = function(pos, args, upvals, proxy) ... end`
  let interp = null, interpName = null;
  const factories = {}; // nama -> {nparams, isVararg}
  const knownFuncNames = new Set();

  for (const st of block) {
    if (st.k !== "assign" || st.targets.length !== 1) continue;
    const tgt = st.targets[0];
    const val = st.exprs[0];
    if (!val || val.k !== "func") continue;
    const name = tgt.k === "name" ? tgt.v : null;
    if (!name) continue;
    knownFuncNames.add(name);
    if (val.params.length === 4 && !val.isVararg) {
      // calon interpreter: local R..; while P1 do ... end ; P1 = #P4 ; return unpack(...)
      const b = val.body;
      const whileSt = b.find((s) => s.k === "while");
      const retSt = b[b.length - 1];
      if (whileSt && retSt && retSt.k === "return" && retSt.exprs.length === 1 &&
          retSt.exprs[0].k === "call") {
        interp = val; interpName = name;
      }
    } else {
      // calon pabrik closure: body memuat `return function(...) ... n(P1, {...}, ...) end`
      const found = findFactory(val);
      if (found) factories[name] = found;
    }
  }
  if (!interp) return null;

  function findFactory(fn) {
    // cari inner function yang memanggil <interpName>(<param1>, {...}, <param2>, ...)
    // kita belum tahu nama interp pada saat ini — cek pola generik:
    let inner = null;
    for (const st of fn.body) {
      if (st.k === "local" && st.exprs.length === 1 && st.exprs[0].k === "call" &&
          st.exprs[0].fn.k === "name") {
        // local u2 = e(z) — abaikan
      }
      if (st.k === "local" && st.exprs.length === 1 && st.exprs[0].k === "func") inner = st.exprs[0];
      if (st.k === "return" && st.exprs.length === 1 && st.exprs[0].k === "name") {
        // return s2 — ok
      }
    }
    if (!inner) return null;
    // inner harus memanggil sesuatu dengan pola (P1, {...}, P2, P3) — ditandai nanti
    return { inner, marked: false, nparams: inner.params.length, isVararg: inner.isVararg };
  }

  // tandai pabrik valid: inner-nya memanggil interpreter dgn 4 argumen,
  // arg-1 = nama param pertama pabrik, arg-2 = tabel berisi param closure / ...
  const posName = interp.params[0];
  const validFactories = {};
  for (const [fname, f] of Object.entries(factories)) {
    const inner = f.inner;
    let ok = false;
    walk(inner.body, (e) => {
      if (e.k === "call" && e.fn.k === "name" && e.args.length === 4 &&
          e.args[0].k === "name" && e.args[1].k === "tbl") {
        const tbl = e.args[1];
        const fills = tbl.fields.filter((fl) => !fl.key);
        if (f.isVararg && fills.length === 1 && fills[0].value.k === "vararg") ok = true;
        else if (!f.isVararg && fills.length === inner.params.length) {
          // semua elemen adalah nama param inner
          if (fills.every((fl, ix) => fl.value.k === "name" && inner.params.includes(fl.value.v) &&
              inner.params.indexOf(fl.value.v) === ix)) ok = true;
        }
      }
    });
    if (ok) validFactories[fname] = { nparams: f.nparams, isVararg: f.isVararg };
  }
  if (Object.keys(validFactories).length === 0) return null;

  // daftar register: `local R1, R2, ...` di awal body interpreter
  let registers = [];
  const firstLocal = interp.body.find((st) => st.k === "local");
  if (firstLocal) registers = firstLocal.names.slice();
  const RET = firstLocal ? firstLocal.names.find((nm) => /^RET/.test(nm)) || "RET" : "RET";

  // ekstrak handler: rantai if/elseif `pos == NUM`
  const handlers = {}; // key(num) -> {stmts}
  const whileSt = interp.body.find((s) => s.k === "while");
  const whileBody = whileSt.body; // while pos do <block> end
  const dispatch = whileBody[0];
  if (!dispatch || dispatch.k !== "if") return null;
  for (const cl of dispatch.clauses) {
    const c = cl.cond;
    if (c.k !== "bin" || c.op !== "==" || c.a.k !== "name" || c.a.v !== posName || c.b.k !== "num") return null;
    handlers[c.b.v] = { key: c.b.v, stmts: cl.body };
  }
  if (dispatch.elseBody) return null; // dispatch flat murni

  // nama tabel upvalues: ext yang diindeks di dalam handler interpreter
  let upvalsTableName = "UPVALS";
  {
    const cand = {};
    walk(interp.body, (e) => {
      if (e.k === "idx" && e.o && e.o.k === "name") cand[e.o.v] = (cand[e.o.v] || 0) + 1;
    });
    const names = Object.keys(cand);
    if (names.length === 1) upvalsTableName = names[0];
    else if (names.length > 1) {
      names.sort((a, b) => cand[b] - cand[a]);
      upvalsTableName = names[0];
    }
  }
  return {
    interpName, posName, argsName: interp.params[1], upvalsName: interp.params[2],
    proxyName: interp.params[3], RET, registers, handlers, factories: validFactories,
    upvalsTableName,
    tail: interp.body.slice(1), // sesudah while: pos = #proxy ; return unpack(RET)
    entry: findRootEntry(block, validFactories),
  };
}

function findRootEntry(block, factories) {
  // cari `return ((J(ENTRY, {})))(...)` — pabrik yang DIPANGGIL langsung:
  // call yang fn-nya adalah call pabrik (bukan sekadar pembuatan closure)
  let entry = null;
  walk(block, (e) => {
    if (entry) return;
    if (e.k === "call" && e.fn.k === "call") {
      const f = e.fn;
      if (f.fn.k === "name" && factories[f.fn.v] && f.args.length >= 1 && f.args[0].k === "num") {
        entry = f.args[0].v;
      }
    }
  });
  return entry;
}

function walk(node, cb) {
  if (!node || typeof node !== "object") return;
  if (Array.isArray(node)) { node.forEach((x) => walk(x, cb)); return; }
  if (node.k) cb(node);
  for (const key of Object.keys(node)) {
    if (key === "k") continue;
    const v = node[key];
    if (v && typeof v === "object") walk(v, cb);
  }
}




// ============================================================================
// devirt_decompile.js — Dekompilasi penuh output VM Prometheus/WeAreDevs.
//
// decompile(src) -> { ok, code, warnings, stats } | { ok:false, error }
// ============================================================================
"use strict";



const LUA_KEYWORDS = new Set([
  "and", "break", "do", "else", "elseif", "end", "false", "for", "function",
  "goto", "if", "in", "local", "nil", "not", "or", "repeat", "return", "then",
  "true", "until", "while",
]);

function isIdentSafe(s) {
  return typeof s === "string" && /^[A-Za-z_][A-Za-z0-9_]*$/.test(s) && !LUA_KEYWORDS.has(s);
}

// ---------------------------------------------------------------------------
// Nilai simbolik
// ---------------------------------------------------------------------------
function constV(v) { return { t: "const", v }; }
function isConst(x) { return x && x.t === "const"; }
function isConstNum(x) { return x && x.t === "const" && typeof x.v === "number" ? x.v : null; }
function bin(op, a, b) { return { t: "bin", op, a, b }; }
function un(op, e) { return { t: "un", op, e }; }

function valIsPure(v) {
  if (!v) return true;
  switch (v.t) {
    case "const": case "reg": case "arg": case "upvslot": case "boxref":
    case "gread": case "junk": case "vararg": case "machb": case "machc": case "box":
      return true;
    case "idx": return valIsPure(v.o) && valIsPure(v.k);
    case "bin": return valIsPure(v.a) && valIsPure(v.b);
    case "un": case "len": return valIsPure(v.e);
    case "tbl": return v.fields.every((f) => (!f.key || valIsPure(f.key)) && valIsPure(f.value));
    case "closure": return true;
    case "call": return false;
    default: return false;
  }
}

function valHasCall(v) {
  if (!v) return false;
  switch (v.t) {
    case "call": return true;
    case "idx": return valHasCall(v.o) || valHasCall(v.k);
    case "bin": return valHasCall(v.a) || valHasCall(v.b);
    case "un": case "len": return valHasCall(v.e);
    case "tbl": return v.fields.some((f) => valHasCall(f.key) || valHasCall(f.value));
    default: return false;
  }
}

function valUsesReg(v, name) {
  if (!v) return false;
  switch (v.t) {
    case "reg": return v.name === name;
    case "idx": return valUsesReg(v.o, name) || valUsesReg(v.k, name);
    case "bin": return valUsesReg(v.a, name) || valUsesReg(v.b, name);
    case "un": case "len": return valUsesReg(v.e, name);
    case "call": return valUsesReg(v.fn, name) || v.args.some((x) => valUsesReg(x, name));
    case "tbl": return v.fields.some((f) => valUsesReg(f.key, name) || valUsesReg(f.value, name));
    default: return false;
  }
}

// ---------------------------------------------------------------------------
// 2) NORMALISASI HANDLER -> ops + transfer kontrol
// ---------------------------------------------------------------------------
function normalizeHandler(stmts, vm, key, boxAlloc) {
  const env = new Map();
  const ops = [];

  function evalNode(e) {
    if (!e) return null;
    switch (e.k) {
      case "num": case "str": return constV(e.v);
      case "nil": return constV(null);
      case "true": return constV(true);
      case "false": return constV(false);
      case "vararg": return { t: "vararg" };
      case "name": {
        const n = e.v;
        if (n === vm.posName) {
          // pos dapat dipakai sebagai nilai (register sementara VM)
          return env.has("__pos__") ? env.get("__pos__") : constV(key);
        }
        if (n === vm.argsName) return { t: "arg", idx: null };
        if (n === vm.upvalsName) return { t: "upvals" };
        if (vm.registers.includes(n)) {
          return env.has(n) ? env.get(n) : { t: "reg", name: n };
        }
        return { t: "ext", name: n };
      }
      case "idx": {
        const o = evalNode(e.o), kk = evalNode(e.key);
        if (o && o.t === "ext" && o.name === vm.upvalsTableName &&
            kk && kk.t === "box") {
          return { t: "box", id: kk.id }; // pembacaan sel upvalue langsung
        }
        if (o && o.t === "ext" && o.name === "env") {
          if (kk && isConst(kk) && typeof kk.v === "string") {
            // catatan: klasifikasi junk TIDAK di sini — nama global sah seperti
            // isSampAvailable mirip pola acak. Junk hanya relevan pada
            // pos-final (mekanisme return) dan global-write.
            return { t: "gread", key: kk.v };
          }
          return { t: "greadDyn", key: kk };
        }
        if (o && o.t === "upvals" && kk && isConst(kk) && typeof kk.v === "number") {
          return { t: "upvslot", k: kk.v };
        }
        if (o && o.t === "arg" && kk && isConst(kk) && typeof kk.v === "number") {
          return { t: "arg", idx: kk.v };
        }
        return { t: "idx", o, k: kk };
      }
      case "bin": {
        const a = evalNode(e.a), b = evalNode(e.b);
        if (a && isConst(a) && b && isConst(b)) {
          const x = a.v, y = b.v;
          try {
            switch (e.op) {
              case "+": if (typeof x === "number" && typeof y === "number") return constV(x + y); break;
              case "-": if (typeof x === "number" && typeof y === "number") return constV(x - y); break;
              case "*": if (typeof x === "number" && typeof y === "number") return constV(x * y); break;
              case "/": if (typeof x === "number" && typeof y === "number") return constV(x / y); break;
              case "%": if (typeof x === "number" && typeof y === "number") return constV(x % y); break;
              case "^": if (typeof x === "number" && typeof y === "number") return constV(Math.pow(x, y)); break;
              case "..": if (typeof x === "string" && typeof y === "string") return constV(x + y); break;
              case "==": return constV(x === y);
              case "~=": return constV(x !== y);
              case "<": return constV(x < y);
              case ">": return constV(x > y);
              case "<=": return constV(x <= y);
              case ">=": return constV(x >= y);
              case "and": return x ? b : a;
              case "or": return x ? a : b;
            }
          } catch (err) { /* simbolik */ }
        }
        return bin(e.op, a, b);
      }
      case "un": {
        const a = evalNode(e.e);
        if (a && isConst(a)) {
          if (e.op === "not") return constV(!a.v);
          if (e.op === "-" && typeof a.v === "number") return constV(-a.v);
          if (e.op === "#" && typeof a.v === "string") return constV(a.v.length);
        }
        if (e.op === "#") return { t: "len", e: a };
        return un(e.op, a);
      }
      case "call": return makeCall(evalNode(e.fn), e.args.map((x) => evalNode(x)));
      case "meth": return makeCall({ t: "idx", o: evalNode(e.o), k: constV(e.name) }, e.args.map((x) => evalNode(x)));
      case "tbl":
        return {
          t: "tbl",
          fields: e.fields.map((f) => ({ key: f.key ? evalNode(f.key) : null, value: evalNode(f.value) })),
        };
      default: return null;
    }
  }

  function makeCall(fn, args) {
    if (fn && fn.t === "ext" && vm.factories[fn.name]) {
      const entry = args[0] && isConst(args[0]) ? args[0].v : null;
      const upvals = args[1] && args[1].t === "tbl"
        ? args[1].fields.filter((f) => !f.key).map((f) => f.value) : null;
      if (entry !== null && upvals) return { t: "closure", entry, upvals, factory: fn.name };
    }
    if (fn && fn.t === "ext" && ["b", "c", "d", "e"].includes(fn.name)) {
      return fn.name === "b" ? { t: "machb" } : { t: "machc" };
    }
    return { t: "call", fn, args };
  }

  function upvTarget(ix) {
    if (!ix) return null;
    if (ix.t === "upvslot") return { slot: ix.k };
    if (ix.t === "machb") return { machb: true };
    if (ix.t === "box") return { boxref: ix.id };
    if (ix.t === "reg") {
      const v = env.get(ix.name);
      if (v && v.t === "machb") return { machb: true };
      if (v && v.t === "upvslot") return { slot: v.k };
      if (v && v.t === "box") return { boxref: v.id };
      return null; // lintas-handler: diselesaikan lewat reaching-def
    }
    return null;
  }

  function lvalFrom(node) {
    if (node.k === "name") {
      const n = node.v;
      if (n === vm.posName) return { lv: "pos" };
      if (vm.registers.includes(n)) return { lv: "reg", name: n };
      return { lv: "ext", name: n };
    }
    if (node.k === "idx") {
      const base = node.o.k === "name" ? node.o.v : null;
      if (base === "UPVALS") {
        const ix = evalNode(node.key);
        const r = upvTarget(ix);
        if (r && r.machb) return { lv: "upvnew" };
        if (r && r.slot !== undefined) return { lv: "slot", k: r.slot };
        if (r && r.boxref !== undefined) return { lv: "box", boxId: r.boxref };
        return { lv: "upvDyn" };
      }
      if (base === "env") {
        const kk = evalNode(node.key);
        if (kk && isConst(kk) && typeof kk.v === "string" && !isJunkEnvName(kk.v)) {
          return { lv: "g", key: kk.v };
        }
        return { lv: "drop" };
      }
      return { lv: "idx", o: evalNode(node.o), k: evalNode(node.key) };
    }
    return null;
  }

  function processStmt(st) {
    switch (st.k) {
      case "local": st.exprs.forEach((x) => evalNode(x)); return;
      case "assign": {
        const lvals = st.targets.map((t) => lvalFrom(t));
        const values = st.exprs.map((x) => evalNode(x));
        for (let i = 0; i < lvals.length; i++) {
          const lv = lvals[i], val = values[i];
          if (!lv) continue;
          if (lv.lv === "reg") {
            if (val && val.t === "machb") {
              const bid = boxAlloc.next();
              ops.push({ t: "boxnew", reg: lv.name, key, boxId: bid });
              env.set(lv.name, { t: "box", id: bid });
            } else if (val && val.t === "machc") {
              ops.push({ t: "drop" });
              env.set(lv.name, { t: "junk" });
            } else {
              ops.push({ t: "setreg", reg: lv.name, val, key });
              env.set(lv.name, val);
            }
          } else if (lv.lv === "pos") {
            ops.push({ t: "setreg", reg: "__pos__", val, key });
            env.set("__pos__", val);
          } else if (lv.lv === "box") {
            ops.push({ t: "boxstore", boxId: lv.boxId, val, key });
          } else if (lv.lv === "slot") {
            ops.push({ t: "slotstore", k: lv.k, val, key });
          } else if (lv.lv === "g") {
            ops.push({ t: "gstore", gname: lv.key, val, key });
          } else if (lv.lv === "idx") {
            ops.push({ t: "idxstore", o: lv.o, k: lv.k, val, key });
          } else {
            ops.push({ t: "drop" });
          }
        }
        return;
      }
      case "callstat": {
        const val = evalNode(st.expr);
        if (val && (val.t === "machc" || val.t === "machb")) { ops.push({ t: "drop" }); return; }
        ops.push({ t: "callstat", val, key });
        return;
      }
      case "do": st.body.forEach((s2) => processStmt(s2)); return;
      case "return": ops.push({ t: "drop" }); return;
      case "if": case "while": case "fornum": case "forin": case "repeat":
      case "break": case "goto": case "label":
        ops.push({ t: "UNSUPPORTED", kind: st.k });
        return;
      default: ops.push({ t: "drop" });
    }
  }

  stmts.forEach((s) => processStmt(s));

  let ctrl = { ctrl: "ret", val: env.get(vm.RET) || constV(null) };
  const posVal = env.get("__pos__");
  if (posVal) {
    const br = matchBranch(posVal);
    if (br) ctrl = br;
    else if (isConst(posVal) && typeof posVal.v === "number") ctrl = { ctrl: "goto", to: posVal.v };
  }
  return { ops, ctrl };

  function matchBranch(v) {
    if (!v || v.t !== "bin") return null;
    if (v.op === "or") {
      const inner = matchAnd(v.a);
      const f = isConstNum(v.b);
      if (inner && f !== null) return { ctrl: "branch", cond: inner.cond, t: inner.t, f };
      return null;
    }
    const inner = matchAnd(v);
    if (inner) return { ctrl: "branch", cond: inner.cond, t: inner.t, f: null };
    return null;
  }
  function matchAnd(v) {
    if (v && v.t === "bin" && v.op === "and") {
      const t = isConstNum(v.b);
      if (t !== null) return { cond: v.a, t };
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// 3) INVENTARIS FUNGSI + CFG
// ---------------------------------------------------------------------------
let BOX_SEQ = 0;
function buildFunctions(vm) {
  const functions = new Map();
  const pending = [];
  const boxAlloc = { next: () => ++BOX_SEQ };

  function getFn(entry) {
    if (!functions.has(entry)) {
      functions.set(entry, { entry, handlerKeys: new Set(), closures: [], unsupported: false, missing: null });
    }
    return functions.get(entry);
  }

  function analyze(entry) {
    const fn = getFn(entry);
    if (fn.analyzed) return fn;
    fn.analyzed = true;
    const stack = [entry];
    const seen = new Set();
    while (stack.length) {
      const key = stack.pop();
      if (seen.has(key)) continue;
      seen.add(key);
      const h = vm.handlers[key];
      if (!h) { fn.missing = key; continue; }
      if (!h.__norm) h.__norm = normalizeHandler(h.stmts, vm, key, boxAlloc);
      const norm = h.__norm;
      fn.handlerKeys.add(key);
      if (norm.ops.some((o) => o.t === "UNSUPPORTED")) fn.unsupported = true;
      for (const op of norm.ops) {
        const cl = (op.t === "setreg" && op.val && op.val.t === "closure") ? op.val
          : (op.t === "callstat" && op.val && op.val.t === "closure") ? op.val : null;
        if (cl) {
          fn.closures.push({ cl, op, key });
          if (!cl.__noted) { cl.__noted = true; pending.push(cl); }
        }
      }
      if (norm.ctrl.ctrl === "goto") { if (!seen.has(norm.ctrl.to)) stack.push(norm.ctrl.to); }
      else if (norm.ctrl.ctrl === "branch") {
        if (typeof norm.ctrl.t === "number" && !seen.has(norm.ctrl.t)) stack.push(norm.ctrl.t);
        if (typeof norm.ctrl.f === "number" && !seen.has(norm.ctrl.f)) stack.push(norm.ctrl.f);
      }
    }
    fn.edges = new Map();
    for (const key of fn.handlerKeys) {
      const c = vm.handlers[key].__norm.ctrl;
      if (c.ctrl === "goto") fn.edges.set(key, [{ to: c.to, cond: null }]);
      else if (c.ctrl === "branch") {
        const list = [];
        if (typeof c.t === "number") list.push({ to: c.t, cond: c.cond, when: true });
        if (typeof c.f === "number") list.push({ to: c.f, cond: c.cond, when: false });
        else list.push({ to: "RET", cond: c.cond, when: false });
        fn.edges.set(key, list);
      } else fn.edges.set(key, []);
    }
    return fn;
  }

  if (vm.entry === null || vm.handlers[vm.entry] === undefined) return null;
  analyze(vm.entry);
  while (pending.length) {
    const cl = pending.shift();
    if (vm.handlers[cl.entry] !== undefined) analyze(cl.entry);
    else cl.missing = true;
  }
  return { functions, rootEntry: vm.entry };
}

// ---------------------------------------------------------------------------
// 4) BOX: penomoran + reaching-def + kanonikalisasi upvalue
// ---------------------------------------------------------------------------
function resolveBoxes(vm, fns, rootEntry) {
  let boxCounter = 0;
  for (const fn of fns.values()) {
    for (const key of fn.handlerKeys) {
      for (const op of vm.handlers[key].__norm.ops) {
        if (op.t === "boxnew") op.boxId = ++boxCounter;
      }
    }
  }

  // reaching-def utk register penampung box-id (semua def-nya boxnew)
  const boxDefAt = new Map(); // fnEntry -> Map(handlerKey -> Map(reg -> boxId|"AMB"|null))
  for (const fn of fns.values()) {
    const defInfo = new Map(); // reg -> {boxes:Set, other:bool}
    for (const key of fn.handlerKeys) {
      for (const op of vm.handlers[key].__norm.ops) {
        if (op.t === "boxnew") {
          if (!defInfo.has(op.reg)) defInfo.set(op.reg, { boxes: new Set(), other: false });
          defInfo.get(op.reg).boxes.add(op.boxId);
        } else if (op.t === "setreg" && op.reg) {
          if (!defInfo.has(op.reg)) defInfo.set(op.reg, { boxes: new Set(), other: false });
          defInfo.get(op.reg).other = true;
        }
      }
    }
    const boxRegs = new Map();
    for (const [reg, info] of defInfo) {
      if (!info.other && info.boxes.size > 0) boxRegs.set(reg, info.boxes);
    }
    const preds = new Map();
    for (const [key, edges] of fn.edges) {
      for (const e of edges) {
        if (typeof e.to === "number" && fn.handlerKeys.has(e.to)) {
          if (!preds.has(e.to)) preds.set(e.to, []);
          preds.get(e.to).push(key);
        }
      }
    }
    const IN = new Map();
    for (const key of fn.handlerKeys) {
      const m = new Map();
      for (const op of vm.handlers[key].__norm.ops) {
        if (op.t === "boxnew") m.set(op.reg, new Set([op.boxId]));
        else if (op.t === "setreg" && boxRegs.has(op.reg)) m.set(op.reg, null);
      }
      IN.set(key, m);
    }
    let changed = true, guard = 0;
    while (changed && guard++ < 10000) {
      changed = false;
      for (const key of fn.handlerKeys) {
        const m = IN.get(key);
        for (const p of preds.get(key) || []) {
          const out = new Map();
          for (const [reg, set] of IN.get(p)) out.set(reg, set);
          for (const op of vm.handlers[p].__norm.ops) {
            if (op.t === "boxnew") out.set(op.reg, new Set([op.boxId]));
            else if (op.t === "setreg" && boxRegs.has(op.reg)) out.set(op.reg, null);
          }
          for (const [reg, set] of out) {
            const cur = m.get(reg);
            if (cur === undefined) { m.set(reg, set); changed = true; continue; }
            if (cur === null || set === null) {
              if (cur !== null) { m.set(reg, null); changed = true; }
              continue;
            }
            for (const b of set) if (!cur.has(b)) { cur.add(b); changed = true; }
          }
        }
      }
    }
    const perHandler = new Map();
    for (const key of fn.handlerKeys) {
      const m = new Map();
      for (const [reg, set] of IN.get(key)) {
        if (set === null || set === undefined) m.set(reg, null);
        else if (set.size === 1) m.set(reg, [...set][0]);
        else m.set(reg, "AMB");
      }
      perHandler.set(key, m);
    }
    boxDefAt.set(fn.entry, perHandler);
  }

  function lookupBox(fn, key, reg) {
    const perHandler = boxDefAt.get(fn.entry);
    const m = perHandler && perHandler.get(key);
    if (!m) return null;
    const v = m.get(reg);
    return typeof v === "number" ? v : null;
  }

  // kanonikalisasi upvals closure: [{box:id}|{unknown}] (disubstitusi penuh)
  function canonUpvalList(cl, parentFn, queryKey) {
    return cl.upvals.map((uv) => {
      if (!uv) return { unknown: true };
      if (uv.t === "upvslot") {
        const parentCl = parentFn.vmClosure;
        if (parentCl && parentCl.canon) {
          const e = parentCl.canon[uv.k - 1];
          return e || { unknown: true };
        }
        return { unknown: true };
      }
      if (uv.t === "box") return { box: uv.id };
      if (uv.t === "boxref") {
        const bid = lookupBox(parentFn, uv.defKey, uv.reg);
        return typeof bid === "number" ? { box: bid } : { unknown: true };
      }
      if (uv.t === "reg") {
        const bid = lookupBox(parentFn, queryKey, uv.name);
        return typeof bid === "number" ? { box: bid } : { unknown: true };
      }
      return { unknown: true };
    });
  }

  // BFS root -> anak
  const rootFn = fns.get(rootEntry);
  const queue = [rootFn];
  const seenFn = new Set();
  while (queue.length) {
    const fn = queue.shift();
    if (seenFn.has(fn.entry)) continue;
    seenFn.add(fn.entry);
    for (const { cl, key } of fn.closures) {
      cl.canon = canonUpvalList(cl, fn, key);
      const child = fns.get(cl.entry);
      if (child && !seenFn.has(cl.entry)) { child.vmClosure = cl; queue.push(child); }
    }
  }

  function canonSlot(fn, k) {
    const cl = fn.vmClosure;
    if (cl && cl.canon) {
      const e = cl.canon[k - 1];
      if (e && typeof e.box === "number") return e.box;
    }
    return null;
  }

  function fixVal(v, fn, key) {
    if (!v || typeof v !== "object") return;
    switch (v.t) {
      case "boxref": {
        const bid = lookupBox(fn, v.defKey, v.reg);
        if (bid !== null) { v.t = "box"; v.id = bid; }
        return;
      }
      case "reg": {
        const bid = lookupBox(fn, key, v.name);
        if (bid !== null) { v.t = "box"; v.id = bid; }
        return;
      }
      case "upvslot": {
        const bid = canonSlot(fn, v.k);
        if (bid !== null) { v.t = "box"; v.id = bid; }
        return;
      }
      case "idx": {
        fixVal(v.o, fn, key); fixVal(v.k, fn, key);
        if (v.o && v.o.t === "ext" && v.o.name === vm.upvalsTableName &&
            v.k && v.k.t === "box") {
          v.t = "box"; v.id = v.k.id;
          delete v.o; delete v.k;
          return;
        }
        return;
      }
      case "bin": fixVal(v.a, fn, key); fixVal(v.b, fn, key); return;
      case "un": case "len": fixVal(v.e, fn, key); return;
      case "call": fixVal(v.fn, fn, key); v.args.forEach((x) => fixVal(x, fn, key)); return;
      case "tbl": v.fields.forEach((f) => { if (f.key) fixVal(f.key, fn, key); fixVal(f.value, fn, key); }); return;
      default: return;
    }
  }

  for (const fn of fns.values()) {
    for (const key of fn.handlerKeys) {
      const norm = vm.handlers[key].__norm;
      for (const op of norm.ops) {
        // boxstore: boxId sudah di-set saat normalisasi (per-statement, presisi)
        if (op.t === "slotstore") op.boxId = canonSlot(fn, op.k);
        if (op.t === "setreg") fixVal(op.val, fn, key);
        if (op.t === "callstat") fixVal(op.val, fn, key);
        if (op.t === "gstore") fixVal(op.val, fn, key);
        if (op.t === "idxstore") { fixVal(op.o, fn, key); fixVal(op.k, fn, key); fixVal(op.val, fn, key); }
      }
      if (norm.ctrl.ctrl === "branch") fixVal(norm.ctrl.cond, fn, key);
      if (norm.ctrl.ctrl === "ret") fixVal(norm.ctrl.val, fn, key);
    }
  }
  return { lookupBox };
}

// ---------------------------------------------------------------------------
// 5) DEKRIPTOR STATIS EncryptStrings (port dari algoritma Prometheus)
// ---------------------------------------------------------------------------
function makeDecryptorJS(M, A, K, S8) {
  let state45 = 0, state8 = 2, buf = [];
  function nextByte() {
    if (buf.length === 0) {
      state45 = (state45 * M + A) % 35184372088832;
      do { state8 = (state8 * K) % 257; } while (state8 === 1);
      const r = state8 % 32;
      const shift = 13 - (state8 - r) / 32;
      const n = Math.floor(state45 / Math.pow(2, shift)) % 4294967296 / Math.pow(2, r);
      const rnd = Math.floor((n % 1) * 4294967296) + Math.floor(n);
      const low16 = rnd % 65536, high16 = (rnd - low16) / 65536;
      buf = [low16 % 256, (low16 - low16 % 256) / 256, high16 % 256, (high16 - high16 % 256) / 256];
    }
    return buf.pop();
  }
  return function decrypt(str, seed) {
    state45 = seed % 35184372088832;
    state8 = (seed % 255) + 2;
    buf = [];
    let prevVal = S8, out = "";
    for (let i = 0; i < str.length; i++) {
      prevVal = (str.charCodeAt(i) + nextByte() + prevVal) % 256;
      out += String.fromCharCode(prevVal);
    }
    return out;
  };
}

function looksSaneJS(s) {
  if (!s || s.length === 0) return false;
  let printable = 0;
  for (let i = 0; i < s.length; i++) {
    const b = s.charCodeAt(i);
    if ((b >= 32 && b <= 126) || b === 10 || b === 9 || b === 13) printable++;
  }
  return printable / s.length >= 0.8;
}

function blobUsableJS(blob) {
  if (typeof blob !== "string" || blob.length < 2) return false;
  for (let i = 0; i < blob.length; i++) {
    const b = blob.charCodeAt(i);
    if (b < 32 || b > 126) return true;
  }
  return false;
}

// kumpulkan pasangan DECRYPT (blob, seed) + ground truth (dari literal injeksi)
function collectDecryptSites(vm, fns) {
  const calls = []; // {key, op, blob, seed}
  for (const fn of fns.values()) {
    for (const key of fn.handlerKeys) {
      for (const op of vm.handlers[key].__norm.ops) {
        const vals = [];
        if (op.t === "setreg") vals.push(op.val);
        if (op.t === "callstat") vals.push(op.val);
        if (op.t === "idxstore") vals.push(op.val);
        for (const v of vals) {
          if (v && v.t === "call" && v.args.length === 2) {
            const blob = isConst(v.args[0]) && typeof v.args[0].v === "string" ? v.args[0].v : null;
            const seed = isConstNum(v.args[1]);
            if (blob !== null && seed !== null && seed >= 100000 && blobUsableJS(blob)) {
              calls.push({ fnEntry: fn.entry, key, op, blob, seed });
            }
          }
        }
      }
    }
  }
  return calls;
}

function buildStaticDecryptor(vm, fns, calls, warnings) {
  // kandidat M/A: pola (x*M + A) % 2^45 ; K: (x*K) % 257 ; S8: konstanta 0..255
  const Ms = new Set(), As = new Set(), Ks = new Set(), S8s = new Set();
  for (const fn of fns.values()) {
    for (const key of fn.handlerKeys) {
      for (const op of vm.handlers[key].__norm.ops) {
        const vals = [];
        if (op.t === "setreg") vals.push(op.val);
        if (op.t === "callstat") vals.push(op.val);
        for (const v of vals) {
          if (!v || v.t !== "bin") { if (v && v.t === "const" && typeof v.v === "number" && v.v >= 0 && v.v <= 255) S8s.add(v.v); continue; }
          collectSymConsts(v);
        }
        if (op.t === "setreg" && op.val && op.val.t === "const" && typeof op.val.v === "number" &&
            op.val.v >= 0 && op.val.v <= 255) S8s.add(op.val.v);
        // semua konstanta 0..255 di seluruh handler (kandidat S8)
        for (const o2 of vm.handlers[key].__norm.ops) scanConsts(o2);
      }
    }
  }
  function collectSymConsts(v) {
    if (!v || v.t !== "bin") return;
    if (v.op === "%") {
      const m = isConstNum(v.b);
      if (m === 35184372088832 && v.a.t === "bin" && v.a.op === "+") {
        for (const side of [v.a.a, v.a.b]) {
          const other = side === v.a.a ? v.a.b : v.a.a;
          if (side.t === "bin" && side.op === "*") {
            const mm = isConstNum(side.a) !== null ? isConstNum(side.a) : isConstNum(side.b);
            const aa = isConstNum(other);
            if (mm !== null && aa !== null) { Ms.add(mm); As.add(aa); }
          }
        }
      }
      if (m === 257 && v.a.t === "bin" && v.a.op === "*") {
        const kk = isConstNum(v.a.a) !== null ? isConstNum(v.a.a) : isConstNum(v.a.b);
        if (kk !== null) Ks.add(kk);
      }
    }
    collectSymConsts(v.a); collectSymConsts(v.b);
  }
  function scanConsts(op) {
    const visit = (v) => {
      if (!v || typeof v !== "object") return;
      if (v.t === "const" && typeof v.v === "number" && v.v >= 0 && v.v <= 255) S8s.add(v.v);
      for (const k of Object.keys(v)) {
        if (k === "t") continue;
        const x = v[k];
        if (x && typeof x === "object") visit(x);
      }
    };
    if (op.t === "setreg") visit(op.val);
    if (op.t === "idxstore") { visit(op.val); visit(op.k); visit(op.o); }
  }

  if (Ms.size === 0 || As.size === 0) { warnings.push("PRNG (M,A) tidak ditemukan — situs string tak-diselesaikan"); return null; }
  if (Ks.size === 0) { for (let k = 2; k <= 256; k++) Ks.add(k); }
  if (S8s.size === 0) { for (let s = 0; s <= 255; s++) S8s.add(s); }

  // ground truth: call yang diikuti (<=6 op) setreg konstanta string dgn panjang sama
  const truth = [];
  for (const c of calls) {
    const ops = vm.handlers[c.key].__norm.ops;
    const idx = ops.indexOf(c.op);
    for (let j = idx + 1; j < Math.min(ops.length, idx + 7); j++) {
      const o2 = ops[j];
      if (o2.t === "setreg" && o2.val && o2.val.t === "const" && typeof o2.val.v === "string") {
        if (o2.val.v.length === c.blob.length) {
          truth.push({ blob: c.blob, seed: c.seed, plain: o2.val.v });
          break;
        }
      }
    }
  }

  let best = null, bestOk = -1;
  const probe = truth.length ? truth : calls.slice(0, 8).map((c) => ({ blob: c.blob, seed: c.seed, plain: null }));
  for (const M of Ms) {
    for (const A of As) {
      for (const K of Ks) {
        for (const S8 of S8s) {
          const dec = makeDecryptorJS(M, A, K, S8);
          let ok = 0, miss = 0;
          for (const t of probe) {
            let plain;
            try { plain = dec(t.blob, t.seed); } catch (e) { miss++; continue; }
            if (t.plain !== null) { if (plain === t.plain) ok++; else miss++; }
            else if (looksSaneJS(plain)) ok++; else miss++;
          }
          const score = ok - miss;
          if (score > bestOk) { bestOk = score; best = { M, A, K, S8, dec, ok, miss }; }
          if (truth.length && miss === 0 && ok === truth.length) break;
        }
        if (best && truth.length && best.miss === 0 && best.ok === truth.length) break;
      }
      if (best && truth.length && best.miss === 0 && best.ok === truth.length) break;
    }
    if (best && truth.length && best.miss === 0 && best.ok === truth.length) break;
  }
  if (!best || bestOk <= 0) { warnings.push("Dekriptor statis gagal — situs string tak-diselesaikan"); return null; }
  if (truth.length && best.ok < Math.max(1, Math.floor(truth.length * 0.8))) {
    warnings.push("Dekriptor lemah: cocok " + best.ok + "/" + truth.length);
  }
  return best;
}

// ---------------------------------------------------------------------------
// 6) KLASIFIKASI MACHINERY + PELEPASAN
// ---------------------------------------------------------------------------
const MACH_LIBKEYS = new Set(["byte", "char", "floor", "random", "remove", "concat", "insert", "gmatch", "gsub", "sub", "len"]);

function collectFnStrings(fn, vm) {
  // konstanta string, kunci global dasar, nama member, konstanta angka
  const strs = new Set(), gkeys = new Set(), memberKeys = new Set(), consts = new Set();
  const visit = (v) => {
    if (!v || typeof v !== "object") return;
    if (v.t === "const") {
      if (typeof v.v === "string") strs.add(v.v);
      if (typeof v.v === "number") consts.add(v.v);
    }
    if (v.t === "gread") {
      // nama junk ala Watermark tidak dihitung sebagai akses global "asli"
      if (typeof v.key === "string" && !isJunkEnvName(v.key)) gkeys.add(v.key);
    }
    if (v.t === "idx" && v.o && v.o.t === "gread" && isConst(v.k) && typeof v.k.v === "string") {
      memberKeys.add(v.k.v); // member dari global (string.byte dsb.)
    }
    if (v.t === "call" && v.fn && v.fn.t === "idx" && v.fn.o && v.fn.o.t === "gread" &&
        isConst(v.fn.k) && typeof v.fn.k.v === "string") {
      memberKeys.add(v.fn.k.v);
    }
    for (const k of Object.keys(v)) {
      if (k === "t" || k === "canon" || k === "ast") continue;
      const x = v[k];
      if (x && typeof x === "object") {
        if (Array.isArray(x)) x.forEach(visit);
        else visit(x);
      }
    }
  };
  for (const key of fn.handlerKeys) {
    const norm = vm.handlers[key].__norm;
    for (const op of norm.ops) {
      visit(op.val !== undefined ? op.val : null);
      if (op.t === "idxstore") { visit(op.o); visit(op.k); visit(op.val); }
      if (op.t === "gstore") visit(op.val);
    }
    if (norm.ctrl.ctrl === "branch") visit(norm.ctrl.cond);
    if (norm.ctrl.ctrl === "ret") visit(norm.ctrl.val);
  }
  return { strs, gkeys, memberKeys, consts };
}

function classifyClosures(vm, fns) {
  const machClosures = new Set(); // entry
  for (const fn of fns.values()) {
    const { strs, gkeys, memberKeys, consts } = collectFnStrings(fn, vm);
    let tamper = false, prng = false, crypt = false, junk = false, nonStd = false;
    for (const s of strs) {
      if (s === "Tamper Detected!" || s === ":(%d*):" || s === "l1" || s === "l2") tamper = true;
    }
    for (const m of memberKeys) {
      if (["byte", "char", "floor", "random", "remove"].includes(m)) crypt = true;
    }
    for (const c of consts) {
      if (c === 4294967296 || c === 65536 || c === 257 || c === 35184372088832) prng = true;
    }
    for (const k of gkeys) {
      if (!STD_GLOBALS.has(k) && k !== "l1" && k !== "l2") nonStd = true;
    }
    // junkcalc: operasi aritmetika pada konstanta string
    for (const key of fn.handlerKeys) {
      for (const op of vm.handlers[key].__norm.ops) {
        const vals = [op.val, op.o, op.k];
        for (const v of vals) {
          if (v && v.t === "bin" && ["^", "*", "/", "+", "-"].includes(v.op)) {
            if ((v.a && v.a.t === "const" && typeof v.a.v === "string") ||
                (v.b && v.b.t === "const" && typeof v.b.v === "string")) junk = true;
          }
        }
      }
    }
    fn.machFlags = { tamper, prng, crypt, junk, nonStd };
    fn.isMachinery = (tamper || prng || crypt || junk) && !nonStd;
    if (fn.isMachinery) machClosures.add(fn.entry);
  }
  return machClosures;
}

// cari entri "asli" root: node pertama (DFS) dengan akses global non-stdlib
function findRealEntry(vm, fns, rootEntry, machClosures) {
  const rootFn = fns.get(rootEntry);
  const visited = new Set();
  const order = [];
  const stack = [rootEntry];
  let realEntry = null;
  while (stack.length) {
    const key = stack.pop();
    if (visited.has(key) || !rootFn.handlerKeys.has(key)) continue;
    visited.add(key);
    order.push(key);
    const norm = vm.handlers[key].__norm;
    let real = false;
    for (const op of norm.ops) {
      if (op.t === "gstore") { real = true; break; } // tulis global = kode asli
      if (op.t === "callstat" && op.val && op.val.t === "call") {
        const fn2 = op.val.fn;
        const key2 = fn2 && (fn2.t === "gread" ? fn2.key
          : (fn2.t === "idx" && fn2.o.t === "gread") ? fn2.o.key : null);
        if (typeof key2 === "string" && !STD_GLOBALS.has(key2)) { real = true; break; }
      }
      if (op.t === "setreg" && op.val && op.val.t === "call") {
        const fn2 = op.val.fn;
        const key2 = fn2 && (fn2.t === "gread" ? fn2.key
          : (fn2.t === "idx" && fn2.o.t === "gread") ? fn2.o.key : null);
        if (typeof key2 === "string" && !STD_GLOBALS.has(key2)) { real = true; break; }
      }
    }
    if (real) { realEntry = key; break; }
    const edges = rootFn.edges.get(key) || [];
    for (const e of edges) if (typeof e.to === "number") stack.push(e.to);
  }
  if (realEntry === null) return { realEntry: null, machineryNodes: new Set() };
  // machinery = terjangkau dari rootEntry tanpa melewati realEntry
  const machineryNodes = new Set();
  const seen = new Set();
  const s2 = [rootEntry];
  while (s2.length) {
    const key = s2.pop();
    if (seen.has(key)) continue;
    seen.add(key);
    if (key === realEntry) continue;
    machineryNodes.add(key);
    for (const e of rootFn.edges.get(key) || []) {
      if (typeof e.to === "number" && !seen.has(e.to)) s2.push(e.to);
    }
  }
  return { realEntry, machineryNodes };
}

// mark-and-sweep statement di node yang dipertahankan
function stripAndDCE(vm, fns, rootEntry, realEntry, machineryNodes, machClosures, decryptor, warnings, stats) {
  // tandai node yang dibuang (root machinery) & closure machinery
  const droppedNodes = new Set();
  for (const key of machineryNodes) droppedNodes.add(key);

  // closure yang dibuat di node dibuang => fungsi dibuang
  const deadFnEntries = new Set();
  for (const fn of fns.values()) {
    for (const { cl, key } of fn.closures) {
      if (machineryNodes.has(key) || (fn.isMachinery && fn.entry !== rootEntry && fn.entry !== realEntry)) {
        deadFnEntries.add(cl.entry);
      }
      if (machClosures.has(cl.entry)) deadFnEntries.add(cl.entry);
    }
  }
  // jangan buang root & realEntry
  deadFnEntries.delete(rootEntry);
  if (realEntry !== null) deadFnEntries.delete(realEntry);

  // box -> closure entry (untuk deteksi panggilan machinery)
  const boxClosure = new Map();
  for (const fn of fns.values()) {
    for (const key of fn.handlerKeys) {
      if (droppedNodes.has(key)) continue;
      for (const op of vm.handlers[key].__norm.ops) {
        if (op.t === "boxstore" && typeof op.boxId === "number" &&
            op.val && op.val.t === "closure") {
          boxClosure.set(op.boxId, op.val.entry);
        }
        if (op.t === "slotstore" && typeof op.boxId === "number" &&
            op.val && op.val.t === "closure") {
          boxClosure.set(op.boxId, op.val.entry);
        }
      }
    }
  }

  const isDecryptCall = (v) => v && v.t === "call" && v.args.length === 2 &&
    isConst(v.args[0]) && typeof v.args[0].v === "string" &&
    isConstNum(v.args[1]) !== null && isConstNum(v.args[1]) >= 100000;
  // panggilan DECRYPT dgn argumen register (akibat statement hilang di pipeline)
  // global murni (tanpa efek samping): panggilannya boleh dibuang bila hasil mati
  const PURE_GLOBALS = new Set(["setmetatable", "getmetatable", "rawget", "rawset",
    "rawequal", "rawlen", "tonumber", "tostring", "type", "unpack", "select", "math", "string", "table"]);
  const isPureCall = (v) => {
    if (!v || v.t !== "call") return false;
    if (v.fn && v.fn.t === "gread" && PURE_GLOBALS.has(v.fn.key)) return true;
    if (v.fn && v.fn.t === "idx" && v.fn.o && v.fn.o.t === "gread" &&
        PURE_GLOBALS.has(v.fn.o.key) && isConst(v.fn.k) &&
        typeof v.fn.k.v === "string") return true;
    return false;
  };
  const isUnknownDecryptCall = (v) => v && v.t === "call" && v.args.length === 2 &&
    v.args.some((a) => a && a.t === "reg") &&
    !(v.fn && (v.fn.t === "gread" || (v.fn.t === "idx" && v.fn.o && v.fn.o.t === "gread")));
  const containsUnknownDecrypt = (v) => {
    if (!v || typeof v !== "object") return false;
    if (isUnknownDecryptCall(v)) return true;
    if (v.t === "idx" && v.k && containsUnknownDecrypt(v.k)) return true;
    for (const k of Object.keys(v)) {
      if (k === "t" || k === "canon" || k === "ast") continue;
      const x = v[k];
      if (x && typeof x === "object") {
        if (Array.isArray(x)) { if (x.some(containsUnknownDecrypt)) return true; }
        else if (containsUnknownDecrypt(x)) return true;
      }
    }
    return false;
  };

  // ---- resolusi Pattern-Y: X[DECRYPT(blob,seed)] -> literal (rekursif) ----
  if (decryptor) {
    let resolved = 0;
    const resolveVal = (v) => {
      if (!v || typeof v !== "object") return false;
      let hit = false;
      if (v.t === "idx" && v.k && v.k.t === "call" && isDecryptCall(v.k)) {
        let plain = null;
        try { plain = decryptor.dec(v.k.args[0].v, v.k.args[1].v); } catch (e) { plain = null; }
        if (plain !== null && looksSaneJS(plain)) {
          v.t = "const"; v.v = plain;
          delete v.o; delete v.k;
          resolved++;
          return true;
        }
      }
      for (const k of Object.keys(v)) {
        if (k === "t" || k === "canon" || k === "ast") continue;
        const x = v[k];
        if (x && typeof x === "object") {
          if (Array.isArray(x)) x.forEach((xx) => { if (resolveVal(xx)) hit = true; });
          else if (resolveVal(x)) hit = true;
        }
      }
      return hit;
    };
    for (const fn of fns.values()) {
      if (fn.isMachinery || deadFnEntries.has(fn.entry)) continue;
      for (const key of fn.handlerKeys) {
        if (droppedNodes.has(key)) continue;
        const norm = vm.handlers[key].__norm;
        for (const op of norm.ops) {
          if (op.t === "setreg") resolveVal(op.val);
          if (op.t === "callstat") resolveVal(op.val);
          if (op.t === "gstore") resolveVal(op.val);
          if (op.t === "idxstore") { resolveVal(op.o); resolveVal(op.k); resolveVal(op.val); }
          if (op.t === "boxstore") resolveVal(op.val);
          if (op.t === "slotstore") resolveVal(op.val);
        }
        if (norm.ctrl.ctrl === "branch") resolveVal(norm.ctrl.cond);
      }
    }
    stats.stringsResolved = resolved;

    // ---- situs rusak: DECRYPT dgn argumen register (statement hilang di
    //      pipeline) -> tandai; jika dipakai sebagai kunci member W[X], infer
    //      dari situs lain dgn base sama yang sudah resolved ----
    const isUnknownDecryptCall = (v) => v && v.t === "call" && v.args.length === 2 &&
      v.args.some((a) => a && a.t === "reg") &&
      !(v.fn && (v.fn.t === "gread" || (v.fn.t === "idx" && v.fn.o && v.fn.o.t === "gread")));
    const containsUnknownDecrypt = (v) => {
      if (!v || typeof v !== "object") return false;
      if (v.t === "idx" && v.k && isUnknownDecryptCall(v.k)) return true;
      for (const k of Object.keys(v)) {
        if (k === "t" || k === "canon" || k === "ast") continue;
        const x = v[k];
        if (x && typeof x === "object") {
          if (Array.isArray(x)) { if (x.some(containsUnknownDecrypt)) return true; }
          else if (containsUnknownDecrypt(x)) return true;
        }
      }
      return false;
    };
    // kandidat member-key per base (JSON base) per closure
    const memberCands = new Map(); // fnEntry -> Map(baseKey -> Set(string))
    for (const fn of fns.values()) {
      if (fn.isMachinery || deadFnEntries.has(fn.entry)) continue;
      const perBase = new Map();
      for (const key of fn.handlerKeys) {
        const norm = vm.handlers[key].__norm;
        for (const op of norm.ops) {
          if (op.t !== "setreg" || !op.val || op.val.t !== "idx") continue;
          if (isConst(op.val.k) && typeof op.val.k.v === "string") {
            const bk = JSON.stringify(op.val.o);
            if (!perBase.has(bk)) perBase.set(bk, new Map());
            perBase.get(bk).set(op.val.k.v, (op.val.o.t === "box") ? op.val.o.id : "x");
          }
        }
      }
      memberCands.set(fn.entry, perBase);
    }
    let inferred = 0, droppedBroken = 0;
    for (const fn of fns.values()) {
      if (fn.isMachinery || deadFnEntries.has(fn.entry)) continue;
      const perBase = memberCands.get(fn.entry);
      for (const key of fn.handlerKeys) {
        if (droppedNodes.has(key)) continue;
        const norm = vm.handlers[key].__norm;
        for (const op of norm.ops) {
          const tryInfer = (v) => {
            if (!v || typeof v !== "object") return false;
            if (v.t === "idx" && containsUnknownDecrypt(v.k)) {
              const bk = JSON.stringify(v.o);
              const cands = perBase && perBase.get(bk);
              if (cands && cands.size === 1) {
                const [str] = cands.keys();
                v.t = "const"; v.v = str;
                delete v.o; delete v.k;
                inferred++;
                return true;
              }
              // tidak bisa di-infer: ganti dgn placeholder string agar tetap valid
              v.t = "const"; v.v = "__devirt_unknown__";
              delete v.o; delete v.k;
              droppedBroken++;
              return true;
            }
            for (const k of Object.keys(v)) {
              if (k === "t" || k === "canon" || k === "ast") continue;
              const x = v[k];
              if (x && typeof x === "object") {
                if (Array.isArray(x)) x.forEach(tryInfer);
                else tryInfer(x);
              }
            }
            return false;
          };
          if (op.t === "setreg") tryInfer(op.val);
          if (op.t === "callstat") tryInfer(op.val);
          if (op.t === "gstore") tryInfer(op.val);
          if (op.t === "idxstore") { tryInfer(op.o); tryInfer(op.k); tryInfer(op.val); }
          if (op.t === "boxstore") tryInfer(op.val);
          if (op.t === "slotstore") tryInfer(op.val);
        }
      }
    }
    if (inferred) stats.stringsInferred = inferred;
    if (droppedBroken) warnings.push(droppedBroken + " situs string tak dapat dipulihkan (statement hilang di pipeline) — diganti placeholder");
  }

  // ---- DCE: kumpulkan penggunaan register & box, buang op mati (iteratif) ----
  function computeLiveness() {
    const regReads = new Map(); // fnEntry -> Set(reg)
    const boxReads = new Map(); // boxId -> count
    for (const fn of fns.values()) {
      if (deadFnEntries.has(fn.entry) || fn.isMachinery) continue;
      const regs = regReads.get(fn.entry) || new Set();
      regReads.set(fn.entry, regs);
      for (const key of fn.handlerKeys) {
        if (droppedNodes.has(key)) continue;
        const norm = vm.handlers[key].__norm;
        const keptOps = (norm.__kept || norm.ops).filter(Boolean);
        for (const op of keptOps) {
          if (op.t === "setreg") collectReads(op.val, regs);
          if (op.t === "callstat") collectReads(op.val, regs);
          if (op.t === "gstore") collectReads(op.val, regs);
          if (op.t === "idxstore") { collectReads(op.o, regs); collectReads(op.k, regs); collectReads(op.val, regs); }
          if (op.t === "boxstore") collectReads(op.val, regs);
          if (op.t === "slotstore") collectReads(op.val, regs);
        }
        if (norm.ctrl.ctrl === "branch") collectReads(norm.ctrl.cond, regs);
        if (norm.ctrl.ctrl === "ret") collectReads(norm.ctrl.val, regs);
      }
      // box dibaca: nilai {t:'box'} di semua val (termasuk dari fungsi anak:
      // upvalue slot sudah disubstitusi menjadi {t:'box'} oleh fixVal)
      for (const key of fn.handlerKeys) {
        if (droppedNodes.has(key)) continue;
        const norm = vm.handlers[key].__norm;
        const keptOps = (norm.__kept || norm.ops).filter(Boolean);
        for (const op of keptOps) {
          const vals = [op.val, op.o, op.k];
          for (const v of vals) collectBoxReads(v);
        }
        if (norm.ctrl.ctrl === "branch") collectBoxReads(norm.ctrl.cond);
        if (norm.ctrl.ctrl === "ret") collectBoxReads(norm.ctrl.val);
      }
    }
    function collectReads(v, regs) {
      if (!v || typeof v !== "object") return;
      if (v.t === "reg") regs.add(v.name);
      if (v.t === "idx") { collectReads(v.o, regs); collectReads(v.k, regs); }
      else if (v.t === "bin") { collectReads(v.a, regs); collectReads(v.b, regs); }
      else if (v.t === "un" || v.t === "len") collectReads(v.e, regs);
      else if (v.t === "call") { collectReads(v.fn, regs); v.args.forEach((x) => collectReads(x, regs)); }
      else if (v.t === "tbl") v.fields.forEach((f) => { if (f.key) collectReads(f.key, regs); collectReads(f.value, regs); });
    }
    function collectBoxReads(v) {
      if (!v || typeof v !== "object") return;
      if (v.t === "box" && typeof v.id === "number") boxReads.set(v.id, (boxReads.get(v.id) || 0) + 1);
      if (v.t === "closure") return; // canon = metadata analisis, bukan bacaan runtime
      if (v.t === "idx") { collectBoxReads(v.o); collectBoxReads(v.k); }
      else if (v.t === "bin") { collectBoxReads(v.a); collectBoxReads(v.b); }
      else if (v.t === "un" || v.t === "len") collectBoxReads(v.e);
      else if (v.t === "call") { collectBoxReads(v.fn); v.args.forEach(collectBoxReads); }
      else if (v.t === "tbl") v.fields.forEach((f) => { if (f.key) collectBoxReads(f.key); collectBoxReads(f.value); });
    }
    return { regReads, boxReads };
  }

  let removed = 0;
  for (let iter = 0; iter < 30; iter++) {
    const live = computeLiveness();
    let removedNow = 0;
    for (const fn of fns.values()) {
      if (deadFnEntries.has(fn.entry) || fn.isMachinery) continue;
      const regs = live.regReads.get(fn.entry) || new Set();
      for (const key of fn.handlerKeys) {
        if (droppedNodes.has(key)) continue;
        const norm = vm.handlers[key].__norm;
        // PRE-PASS 1: boxstore dgn val = reg (def call) -> inline call + tandai def mati
        const inlineDeadDefs = new Set();
        for (const op of norm.ops) {
          if ((op.t === "boxstore" || op.t === "slotstore") && op.val && op.val.t === "reg") {
            const def = norm.ops.find((o2) => o2.t === "setreg" && o2.reg === op.val.name &&
              o2.val && o2.val.t === "call" && !isDecryptCall(o2.val) && !isPureCall(o2.val));
            if (def) { op.val = def.val; inlineDeadDefs.add(def); }
          }
        }
        // PRE-PASS 2: substitusi reg single-use (fungsi-lebar) -> nilai def,
        // def dibuang. Mencegah dobel-emisi (def + pemakaian yang di-inline).
        {
          const useCnt = new Map();
          const countIn = (v) => {
            if (!v || typeof v !== "object") return;
            if (v.t === "reg") useCnt.set(v.name, (useCnt.get(v.name) || 0) + 1);
            for (const k of Object.keys(v)) {
              if (k === "t" || k === "canon" || k === "ast") continue;
              const x = v[k];
              if (x && typeof x === "object") {
                if (Array.isArray(x)) x.forEach(countIn); else countIn(x);
              }
            }
          };
          for (const op of norm.ops) {
            if (inlineDeadDefs.has(op)) continue;
            countIn(op.val);
            if (op.o) countIn(op.o);
            if (op.k) countIn(op.k);
          }
          for (const op of norm.ops) {
            if (op.t === "setreg" && !inlineDeadDefs.has(op) && useCnt.get(op.reg) === 1) {
              // cari pemakai tunggal (bukan dirinya sendiri), substitusi
              let used = null;
              for (const op2 of norm.ops) {
                if (op2 === op || inlineDeadDefs.has(op2)) continue;
                const hits = [];
                const scan = (v, parent, kkey) => {
                  if (!v || typeof v !== "object") return;
                  if (v.t === "reg" && v.name === op.reg) hits.push({ parent, kkey });
                  for (const k of Object.keys(v)) {
                    if (k === "t" || k === "canon" || k === "ast") continue;
                    const x = v[k];
                    if (x && typeof x === "object") {
                      if (Array.isArray(x)) x.forEach((xx, ii) => scan(xx, x, ii));
                      else scan(x, x, k);
                    }
                  }
                };
                scan(op2.val, op2, "val");
                if (op2.o) scan(op2.o, op2, "o");
                if (op2.k) scan(op2.k, op2, "k");
                if (hits.length) { used = { op2, hits }; break; }
              }
              if (used && used.hits.length === 1 && op.val && !valUsesReg(op.val, op.reg)) {
                const { parent, kkey } = used.hits[0];
                parent[kkey] = op.val;
                inlineDeadDefs.add(op);
              }
            }
          }
        }
        const keepFlags = norm.ops.map((op) => {
          if (inlineDeadDefs.has(op)) return false;
          switch (op.t) {
            case "drop": return false;
            case "boxnew": return true;
            case "boxstore": return op.boxId !== null && !!live.boxReads.get(op.boxId);
            case "slotstore": return op.boxId !== null && !!live.boxReads.get(op.boxId);
            case "gstore": return true;
            case "idxstore": return true;
            case "callstat": {
              if (isDecryptCall(op.val)) return false;
              if (containsUnknownDecrypt(op.val)) return false;
              if (op.val && op.val.t === "call" && op.val.fn && op.val.fn.t === "box") {
                const cen = boxClosure.get(op.val.fn.id);
                if (cen !== undefined && (machClosures.has(cen) || deadFnEntries.has(cen))) return false;
              }
              return true;
            }
            case "setreg": {
              if (isDecryptCall(op.val)) return false;
              if (containsUnknownDecrypt(op.val)) return false;
              if (op.val && op.val.t === "closure" && (machClosures.has(op.val.entry) || deadFnEntries.has(op.val.entry))) return false;
              if (op.val && op.val.t === "call" && op.val.fn && op.val.fn.t === "box") {
                const cen = boxClosure.get(op.val.fn.id);
                if (cen !== undefined && (machClosures.has(cen) || deadFnEntries.has(cen))) return false;
              }
              if (!regs.has(op.reg)) {
                if (isPureCall(op.val)) return false; // panggilan murni: hasil mati = buang
                if (valHasCall(op.val) && !isDecryptCall(op.val)) return true; // jadikan callstat
                return false;
              }
              return true;
            }
            default: return true;
          }
        });
        const newKept = norm.ops.map((op, i) => {
          if (!keepFlags[i]) return null;
          if (op.t === "setreg" && !regs.has(op.reg) && valHasCall(op.val) &&
              !isDecryptCall(op.val) && !isPureCall(op.val)) {
            return { ...op, t: "callstat" };
          }
          return op;
        });
        const droppedCount = newKept.filter((x) => x === null).length;
        // bandingkan dengan __kept lama (jumlah null) utk deteksi konvergensi
        const oldKept = norm.__kept || norm.ops;
        const oldDropped = oldKept.filter((x) => x === null).length;
        if (droppedCount !== oldDropped) removedNow += Math.max(0, droppedCount - oldDropped);
        norm.__kept = newKept;
      }
    }
    removed += removedNow;
    if (removedNow === 0) break;
  }
  stats.opsRemoved = removed;
  return { droppedNodes, deadFnEntries };
}

// ---------------------------------------------------------------------------
// 7) DEKOMPILASI: pelipatan ekspresi + strukturisasi + emit
// ---------------------------------------------------------------------------
function foldNodeOps(fn, vm, key, varRegs, fnUseCount) {
  // substitusi reg -> nilai utk def tunggal murni di node yang sama
  const norm = vm.handlers[key].__norm;
  const kept = (norm.__kept || norm.ops).filter(Boolean);
  const defs = new Map(); // reg -> {val, opIdx, pure, impureCount}
  kept.forEach((op, i) => {
    if (op.t === "setreg") {
      const d = defs.get(op.reg) || { count: 0, last: null, lastIdx: -1 };
      d.count++;
      d.last = op.val;
      d.lastIdx = i;
      defs.set(op.reg, d);
    }
  });
  const singleDef = new Map();
  for (const [reg, d] of defs) if (d.count === 1) singleDef.set(reg, { val: d.last, idx: d.lastIdx });

  function substitute(v, usedOnce, visiting, depth) {
    depth = depth || 0;
    if (depth > 40) return v; // batasi ekspansi berantai (hindari ledakan ukuran)
    visiting = visiting || new Set();
    if (!v || typeof v !== "object") return v;
    if (v.t === "reg") {
      if (visiting.has(v.name)) return v; // cycle: biarkan sebagai variabel
      const sd = singleDef.get(v.name);
      if (sd && varRegs && !varRegs.has(fn.entry + "|" + v.name)) {
        const candidate = sd.val;
        // HANYA inline bila: dipakai tepat sekali (tidak ada duplikasi), atau
        // kandidatnya konstanta murni. Inline multi-use = ledakan eksponensial.
        // HANYA konstanta: inline reg multi/single-use = risiko dobel-emisi
        // (single-use ditangani pre-pass DCE dgn penghapusan def).
        if (candidate && candidate.t === "const") {
          const nv = new Set(visiting);
          nv.add(v.name);
          return substitute(candidate, false, nv, depth + 1);
        }
        return v;
      }
      return v;
    }
    const d = depth + 1;
    if (v.t === "idx") return { t: "idx", o: substitute(v.o, usedOnce, visiting, d), k: substitute(v.k, usedOnce, visiting, d) };
    if (v.t === "bin") return { t: "bin", op: v.op, a: substitute(v.a, usedOnce, visiting, d), b: substitute(v.b, usedOnce, visiting, d) };
    if (v.t === "un" || v.t === "len") return { t: v.t, op: v.op, e: substitute(v.e, usedOnce, visiting, d) };
    if (v.t === "call") return { t: "call", fn: substitute(v.fn, usedOnce, visiting, d), args: v.args.map((x) => substitute(x, usedOnce, visiting, d)) };
    if (v.t === "tbl") return { t: "tbl", fields: v.fields.map((f) => ({ key: f.key ? substitute(f.key, usedOnce, visiting, d) : null, value: substitute(f.value, usedOnce, visiting, d) })) };
    return v;
  }

  // hitung pemakaian reg per node (utk keputusan inline impure)
  const useCount = new Map();
  for (const op of kept) {
    countUse(op.val, 1);
    if (op.t === "idxstore") { countUse(op.o, 1); countUse(op.k, 1); countUse(op.val, 1); }
    if (op.t === "gstore") countUse(op.val, 1);
    if (op.t === "boxstore") countUse(op.val, 1);
    if (op.t === "slotstore") countUse(op.val, 1);
  }
  if (norm.ctrl && norm.ctrl.ctrl === "branch") countUse(norm.ctrl.cond, 1);
  if (norm.ctrl && norm.ctrl.ctrl === "ret") countUse(norm.ctrl.val, 1);
  function countUse(v, n) {
    if (!v || typeof v !== "object") return;
    if (v.t === "reg") useCount.set(v.name, (useCount.get(v.name) || 0) + n);
    if (v.t === "idx") { countUse(v.o, n); countUse(v.k, n); }
    else if (v.t === "bin") { countUse(v.a, n); countUse(v.b, n); }
    else if (v.t === "un" || v.t === "len") countUse(v.e, n);
    else if (v.t === "call") { countUse(v.fn, n); v.args.forEach((x) => countUse(x, n)); }
    else if (v.t === "tbl") v.fields.forEach((f) => { if (f.key) countUse(f.key, n); countUse(f.value, n); });
  }

  const folded = kept.map((op) => {
    const o = { ...op };
    if (o.t === "setreg") {
      const uses = fnUseCount ? (fnUseCount.get(o.reg) || 0) : (useCount.get(o.reg) || 0);
      o.val = substitute(o.val, uses <= 1);
    } else if (o.t === "callstat") o.val = substitute(o.val, false);
    else if (o.t === "gstore") o.val = substitute(o.val, false);
    else if (o.t === "idxstore") { o.o = substitute(o.o, false); o.k = substitute(o.k, false); o.val = substitute(o.val, false); }
    else if (o.t === "boxstore") o.val = substitute(o.val, false);
    else if (o.t === "slotstore") o.val = substitute(o.val, false);
    return o;
  });
  const ctrl = norm.ctrl;
  const ctrl2 = { ...ctrl };
  if (ctrl2.cond) ctrl2.cond = substitute(ctrl2.cond, false);
  if (ctrl2.val) ctrl2.val = substitute(ctrl2.val, false);
  return { ops: folded, ctrl: ctrl2 };
}

function decompileFunctionBody(fn, vm, ctx) {
  ctx.__active = ctx.__active || new Set();
  if (ctx.__active.has(fn.entry)) {
    throw new Error("rekursi closure terdeteksi: " + fn.entry);
  }
  ctx.__active.add(fn.entry);
  try {
    return decompileFunctionBodyInner(fn, vm, ctx);
  } finally {
    ctx.__active.delete(fn.entry);
  }
}

function decompileFunctionBodyInner(fn, vm, ctx) {
  // node hidup
  const nodes = [...fn.handlerKeys].filter((k) => !ctx.droppedNodes.has(k));
  const nodeSet = new Set(nodes);
  if (fn.unsupported) throw new Error("handler dengan kontrol internal");
  if (fn.missing !== null && fn.missing !== undefined) {
    // node hilang hanya boleh jika berada di jalur mati
  }

  // hitung pemakaian register per-fungsi (untuk keputusan inline aman)
  const fnUseCount = new Map();
  for (const k of nodes) {
    const norm = vm.handlers[k].__norm;
    const kept = (norm.__kept || norm.ops).filter(Boolean);
    for (const op of kept) {
      countUseVal(op.val, 1);
      if (op.t === "idxstore") { countUseVal(op.o, 1); countUseVal(op.k, 1); countUseVal(op.val, 1); }
      if (op.t === "gstore") countUseVal(op.val, 1);
      if (op.t === "boxstore") countUseVal(op.val, 1);
      if (op.t === "slotstore") countUseVal(op.val, 1);
    }
    if (norm.ctrl.ctrl === "branch") countUseVal(norm.ctrl.cond, 1);
    if (norm.ctrl.ctrl === "ret") countUseVal(norm.ctrl.val, 1);
  }
  function countUseVal(v, n) {
    if (!v || typeof v !== "object") return;
    if (v.t === "reg") fnUseCount.set(v.name, (fnUseCount.get(v.name) || 0) + n);
    if (v.t === "idx") { countUseVal(v.o, n); countUseVal(v.k, n); }
    else if (v.t === "bin") { countUseVal(v.a, n); countUseVal(v.b, n); }
    else if (v.t === "un" || v.t === "len") countUseVal(v.e, n);
    else if (v.t === "call") { countUseVal(v.fn, n); v.args.forEach((x) => countUseVal(x, n)); }
    else if (v.t === "tbl") v.fields.forEach((f) => { if (f.key) countUseVal(f.key, n); countUseVal(f.value, n); });
  }

  const cfg = new Map();
  for (const k of nodes) {
    const { ops, ctrl } = foldNodeOps(fn, vm, k, ctx.varRegs, fnUseCount);
    let edges;
    if (ctrl.ctrl === "goto") edges = nodeSet.has(ctrl.to) ? [{ to: ctrl.to, cond: null }] : [];
    else if (ctrl.ctrl === "branch") {
      edges = [];
      if (typeof ctrl.t === "number" && nodeSet.has(ctrl.t)) edges.push({ to: ctrl.t, cond: ctrl.cond, when: true });
      if (typeof ctrl.f === "number" && nodeSet.has(ctrl.f)) edges.push({ to: ctrl.f, cond: ctrl.cond, when: false });
      else if (ctrl.f === null && ctrl.t !== null && typeof ctrl.t === "number") {
        // branch satu sisi: sisi lain = keluar fungsi
      }
    } else edges = [];
    cfg.set(k, { ops, ctrl, edges });
  }

  const entry = fn.entry === ctx.rootEntry ? ctx.realEntry : fn.entry;
  if (!nodeSet.has(entry)) throw new Error("node entri tidak hidup");

  // nama variabel: reg yang tidak bisa dilipat lintas-node
  assignVarNames(fn, cfg, ctx);

  const lines = [];
  emitFrom(entry, new Set(), lines, 0);
  return lines;

  // ---------------- strukturisasi ----------------
  function succs(k) { return cfg.get(k).edges.map((e) => e.to); }

  function emitFrom(start, stop, out, depth) {
    let cur = start;
    const guard = new Set();
    while (cur !== null && typeof cur === "number" && nodeSet.has(cur) && !stop.has(cur)) {
      if (guard.has(cur)) break; // loop tak terstruktur — berhenti
      guard.add(cur);
      const nd = cfg.get(cur);
      // loop?
      const loopInfo = detectLoop(cur, stop);
      if (loopInfo) {
        emitLoop(loopInfo, out, depth);
        cur = loopInfo.exitTo;
        continue;
      }
      emitNodeOps(nd, out, depth);
      const edges = nd.edges;
      if (nd.ctrl.ctrl === "ret") {
        emitReturn(nd, out, depth, stop.size === 0);
        return;
      }
      if (edges.length === 0) return;
      if (edges.length === 1) { cur = edges[0].to; continue; }
      // branch
      const eT = edges.find((e) => e.when === true);
      const eF = edges.find((e) => e.when === false);
      const merge = findMerge(cur);
      const pad = "  ".repeat(depth);
      if (merge === null) throw new Error("tidak ada merge point di node " + cur + " edges=" + JSON.stringify(edges.map((e) => ({ to: e.to, w: e.when }))));
      const condStr = emitExpr(ctx, fn, eT && eT.when ? (eT.cond || constV(true)) : (eF ? negate(eF.cond) : constV(true)));
      if (eT && eT.to !== merge) {
        out.push(pad + "if " + condStr + " then");
        emitFrom(eT.to, new Set([merge]), out, depth + 1);
      }
      if (eF && eF.to !== merge) {
        const tmp = [];
        emitFrom(eF.to, new Set([merge]), tmp, depth + 1);
        if (tmp.length) {
          if (eT && eT.to !== merge) out.push(pad + "else");
          else out.push(pad + "if " + condStr + " then");
          for (const l of tmp) out.push(l);
        }
      }
      out.push(pad + "end");
      cur = merge;
    }
  }

  function negate(v) {
    if (v && v.t === "un" && v.op === "not") return v.e;
    return { t: "un", op: "not", e: v };
  }

  function detectLoop(head, stop) {
    // SCC dari head: node yang terjangkau DARI head DAN dapat mencapai head.
    // stop = himpunan header loop terlampir: tidak boleh dilewati.
    stop = stop || new Set();
    // 1) maju: semua node terjangkau dari head (tanpa melewati stop)
    const fwd = new Set();
    {
      const st = [...succs(head)];
      while (st.length) {
        const k = st.pop();
        if (k === head || fwd.has(k) || !nodeSet.has(k) || stop.has(k)) continue;
        fwd.add(k);
        for (const s of succs(k)) st.push(s);
      }
    }
    if (fwd.size === 0) return null;
    // 2) mundur: node yang mencapai head (via preds, di dalam fwd)
    const preds = new Map();
    for (const k of fwd) {
      for (const e of cfg.get(k).edges) {
        const to = e.to;
        if (typeof to === "number" && (fwd.has(to) || to === head)) {
          if (!preds.has(to)) preds.set(to, []);
          preds.get(to).push(k);
        }
      }
    }
    const body = new Set();
    {
      const st = [...(preds.get(head) || [])];
      while (st.length) {
        const k = st.pop();
        if (body.has(k)) continue;
        body.add(k);
        for (const p of preds.get(k) || []) st.push(p);
      }
    }
    if (body.size === 0) return null;
    const scc = new Set([head]);
    for (const k of body) scc.add(k);
    // exit edges: dari node SCC ke luar SCC
    const exits = [];
    for (const k of scc) {
      for (const e of cfg.get(k).edges) {
        if (!scc.has(e.to)) exits.push({ from: k, e });
      }
    }
    const headNd = cfg.get(head);
    const headerBranch = headNd.ctrl.ctrl === "branch" ? headNd.ctrl : null;
    // while-style: header branch dgn satu target dalam-SCC, satu luar
    if (headerBranch) {
      const tIn = typeof headerBranch.t === "number" && scc.has(headerBranch.t);
      const fIn = typeof headerBranch.f === "number" && scc.has(headerBranch.f);
      if (tIn !== fIn) {
        const inTo = tIn ? headerBranch.t : headerBranch.f;
        const outTo = tIn ? headerBranch.f : headerBranch.t;
        const positive = tIn; // cond true -> masuk body
        return { head, scc, bodyStart: inTo, exitTo: outTo, cond: headerBranch.cond, positive, kind: "while" };
      }
      if (!tIn && !fIn) return null; // kedua keluar — bukan loop
      // kedua dalam: infinite loop dgn header branch
      return { head, scc, bodyStart: headerBranch.t, exitTo: null, cond: null, positive: true, kind: "infinite" };
    }
    // header tanpa branch: infinite loop
    const firstSucc = succs(head)[0];
    if (firstSucc === undefined) return null;
    return { head, scc, bodyStart: firstSucc, exitTo: null, cond: null, positive: true, kind: "infinite" };
  }

  function emitLoop(info, out, depth) {
    const pad = "  ".repeat(depth);
    // for-in?
    const forin = matchForIn(info);
    if (forin) {
      out.push(pad + "for " + forin.vars + " in " + emitExpr(ctx, fn, forin.iter) + " do");
      emitFrom(forin.bodyStart, new Set([info.head]), out, depth + 1);
      out.push(pad + "end");
      return;
    }
    if (info.kind === "while") {
      const condStr = emitExpr(ctx, fn, info.positive ? info.cond : negate(info.cond));
      out.push(pad + "while " + condStr + " do");
      emitFrom(info.bodyStart, new Set([info.head]), out, depth + 1);
      out.push(pad + "end");
      return;
    }
    // infinite
    out.push(pad + "while true do");
    emitFrom(info.bodyStart, new Set([info.head]), out, depth + 1);
    out.push(pad + "end");
  }

  function matchForIn(info) {
    // header: Rk, Rv = iter(Rs, Rc) lalu branch pada Rk
    const headOps = cfg.get(info.head).ops;
    let call = null, kReg = null, vReg = null;
    for (const op of headOps) {
      if (op.t === "setreg" && op.val && op.val.t === "call" && op.val.args.length === 2) {
        call = op.val;
        const lhs = op.reg;
        // dua target? normalisasi menghasilkan setreg terpisah; cari pasangan
        kReg = lhs;
        const nextOps = headOps.slice(headOps.indexOf(op) + 1);
        const partner = nextOps.find((o2) => o2.t === "setreg" && o2.val && o2.val.t === "call" &&
          o2.val.fn === call.fn && JSON.stringify(o2.val.args) === JSON.stringify(call.args));
        if (partner) { vReg = partner.reg; kReg = lhs; }
      }
    }
    // normalisasi multi-target: R9, R15 = f(a,b) menghasilkan DUA setreg dgn call sama
    const calls = headOps.filter((o) => o.t === "setreg" && o.val && o.val.t === "call" && o.val.args.length === 2);
    if (calls.length !== 2) return null;
    const [c1, c2] = calls;
    const iter = c1.val.fn;
    // iter harus berupa reg/gread terdefinisi di node init
    const state = c1.val.args[0], ctrl = c1.val.args[1];
    // cari init: iter didefinisikan dari {call}[1], state [2], ctrl [3]
    // deteksi sederhana: iter t="idx" dgn o=tbl-call dan k=const 1
    let iterCall = null;
    if (iter.t === "idx" && iter.o && iter.o.t === "tbl" && iter.o.fields.length === 1 &&
        iter.o.fields[0].value && iter.o.fields[0].value.t === "call" && isConstNum(iter.k) === 1) {
      iterCall = iter.o.fields[0].value;
    } else if (iter.t === "call") {
      iterCall = iter;
    }
    if (!iterCall) return null;
    const cond = cfg.get(info.head).ctrl.cond;
    const condIsK = cond && cond.t === "reg" && (cond.name === c1.reg || cond.name === c2.reg);
    if (!condIsK) return null;
    const keyReg = c1.reg, valReg = c2.reg;
    const bodyStart = info.positive !== undefined && info.kind === "while" ? info.bodyStart : info.bodyStart;
    const keyUsed = regUsedInBody(keyReg, info.bodyStart, info.head);
    const vars = (keyUsed ? ctx.varName(fn, keyReg) : "_") + ", " + ctx.varName(fn, valReg);
    return { vars, iter: iterCall, bodyStart };
  }

  function regUsedInBody(reg, start, head) {
    let found = false;
    const seen = new Set();
    function walkNode(k) {
      if (seen.has(k) || !nodeSet.has(k)) return;
      seen.add(k);
      const nd = cfg.get(k);
      for (const op of nd.ops) {
        if (valUsesReg(op.val, reg) || (op.o && valUsesReg(op.o, reg)) || (op.k && valUsesReg(op.k, reg))) found = true;
        if (op.t === "setreg" && op.reg === reg) { /* def ulang */ }
      }
      if (nd.ctrl.ctrl === "branch" && valUsesReg(nd.ctrl.cond, reg)) found = true;
      if (found) return;
      for (const e of nd.edges) if (typeof e.to === "number" && e.to !== head) walkNode(e.to);
    }
    walkNode(start);
    return found;
  }

  function findMerge(head) {
    // post-dominator sederhana pada subgraph terjangkau (tanpa melewati loop-head lain)
    const succ = (k) => cfg.get(k).edges.map((e) => e.to);
    // kumpulkan node terjangkau dari head
    const reach = new Set();
    const st = [head];
    while (st.length) {
      const k = st.pop();
      if (reach.has(k)) continue;
      reach.add(k);
      for (const s of succ(k)) if (nodeSet.has(s)) st.push(s);
    }
    // kandidat merge: node yang didominasi-post oleh kedua cabang
    const eT = cfg.get(head).edges.find((e) => e.when === true);
    const eF = cfg.get(head).edges.find((e) => e.when === false);
    if (!eT || !eF) return null;
    const rT = reachable(eT.to, null, reach);
    const rF = reachable(eF.to, null, reach);
    let best = null;
    for (const k of rT) {
      if (rF.has(k)) {
        // pilih yang "terdekat": jumlah terjangkau terkecil
        if (best === null || reachable(k, null, reach).size < reachable(best, null, reach).size) best = k;
      }
    }
    return best;
    function reachable(from, stop, lim) {
      const set = new Set();
      const s2 = [from];
      while (s2.length) {
        const k = s2.pop();
        if (set.has(k)) continue;
        set.add(k);
        for (const s of succ(k)) if (lim.has(s) && s !== head) s2.push(s);
      }
      return set;
    }
  }

  function emitNodeOps(nd, out, depth) {
    const pad = "  ".repeat(depth);
    for (const op of nd.ops) {
      const tmp = [];
      try {
        emitOneOp(op, tmp, depth);
        for (const l of tmp) out.push(l);
      } catch (e) {
        out.push(pad + "-- [devirt] statement tidak ter-emit: " + String(e && e.message || e).slice(0, 100));
      }
    }
  }

  function emitOneOp(op, out, depth) {
    {
      const pad = "  ".repeat(depth);
      switch (op.t) {
        case "setreg": {
          if (op.reg === "__pos__") break;
          const name = ctx.varName(fn, op.reg);
          out.push(pad + emitAssign(name, op.val, ctx, fn));
          break;
        }
        case "callstat": {
          const s = emitCallExpr(ctx, fn, op.val);
          if (s) out.push(pad + s);
          break;
        }
        case "boxstore": {
          const nm = ctx.boxName(op.boxId);
          const v = op.val;
          // alias for-in: nilai dari register for-in var
          if (v && v.t === "reg" && ctx.varIsLocal(fn, v.name)) {
            // tetap deklarasikan lokal box (copy) — aman
          }
          out.push(pad + "local " + nm + " = " + emitExpr(ctx, fn, v));
          break;
        }
        case "slotstore": {
          const nm = ctx.boxName(op.boxId);
          out.push(pad + nm + " = " + emitExpr(ctx, fn, op.val));
          break;
        }
        case "gstore": {
          const k = op.gname;
          if (op.val && op.val.t === "closure") {
            const bodyLines = emitClosureBody(op.val, ctx, depth);
            out.push(pad + "function " + k + "(" + closureParams(op.val, ctx) + ")");
            for (const l of bodyLines) out.push(l ? "  " + l : l);
            out.push(pad + "end");
          } else {
            out.push(pad + (isIdentSafe(k) ? k : "_G[" + emitStr(k) + "]") + " = " + emitExpr(ctx, fn, op.val));
          }
          break;
        }
        case "idxstore": {
          out.push(pad + emitExpr(ctx, fn, op.o) + "[" + emitExpr(ctx, fn, op.k) + "] = " + emitExpr(ctx, fn, op.val));
          break;
        }
        case "boxnew": break; // tidak diemit (box dinyatakan di store)
        case "drop": break;
        default: break;
      }
    }
  }

  function emitClosureBody(cl, ctx2, depth) {
    const child = ctx2.fns.get(cl.entry);
    if (!child) throw new Error("closure hilang");
    try {
      return decompileFunctionBody(child, vm, ctx2);
    } catch (e) {
      return ["-- [devirt] fungsi (entry " + cl.entry + ") gagal didekompilasi: " + String(e && e.message || e).slice(0, 80)];
    }
  }

  function emitClosureBodyOld(cl, ctx2, depth) {
    const child = ctx2.fns.get(cl.entry);
    if (!child) throw new Error("closure hilang");
    const sub = decompileFunctionBody(child, vm, ctx2);
    return sub.map((l) => l); // indentasi sudah dari depth masing-masing
  }

  function emitReturn(nd, out, depth, isTail) {
    const pad = "  ".repeat(depth);
    const v = nd.ctrl.val;
    if (!v) { if (!isTail) out.push(pad + "return"); return; }
    if (v.t === "tbl") {
      if (v.fields.length === 0) return; // return kosong di akhir — abaikan
      out.push(pad + "return " + v.fields.map((f) => emitExpr(ctx, fn, f.value)).join(", "));
      return;
    }
    const s = emitExpr(ctx, fn, v);
    if (s !== "nil") out.push(pad + "return " + s);
  }

  function closureParams(cl, ctx2) {
    const child = ctx2.fns.get(cl.entry);
    if (!child) return "";
    let maxArg = 0;
    for (const key of child.handlerKeys) {
      const norm = vm.handlers[key].__norm;
      for (const op of norm.ops) {
        const vals = [op.val, op.o, op.k];
        const visit = (v) => {
          if (!v || typeof v !== "object") return;
          if (v.t === "arg" && typeof v.idx === "number") maxArg = Math.max(maxArg, v.idx);
          if (v.t === "idx") { visit(v.o); visit(v.k); }
          else if (v.t === "bin") { visit(v.a); visit(v.b); }
          else if (v.t === "un" || v.t === "len") visit(v.e);
          else if (v.t === "call") { visit(v.fn); v.args.forEach(visit); }
          else if (v.t === "tbl") v.fields.forEach((f) => { if (f.key) visit(f.key); visit(f.value); });
        };
        for (const v of vals) visit(v);
        if (norm.ctrl.ctrl === "branch") visit(norm.ctrl.cond);
      }
    }
    const names = [];
    for (let i = 1; i <= maxArg; i++) names.push("p" + i);
    return names.join(", ");
  }
}

// ---------------------------------------------------------------------------
// 8) PENAMAAN VARIABEL & EMIT EKSPRESI
// ---------------------------------------------------------------------------
function assignVarNames(fn, cfg, ctx) {
  // reg jadi variabel bila: multi-def antar node, atau dibaca lintas node,
  // atau def-nya call dan nilainya dipakai >1 kali / lintas node
  const defCount = new Map(); // reg -> jumlah node dgn def
  const readNodes = new Map(); // reg -> Set(node)
  for (const [key, nd] of cfg) {
    const defsHere = new Set();
    for (const op of nd.ops) {
      if (op.t === "setreg" && op.reg !== "__pos__") {
        defsHere.add(op.reg);
      }
      scanReads(op.val, key);
      if (op.t === "idxstore") { scanReads(op.o, key); scanReads(op.k, key); scanReads(op.val, key); }
      if (op.t === "gstore") scanReads(op.val, key);
      if (op.t === "boxstore") scanReads(op.val, key);
      if (op.t === "slotstore") scanReads(op.val, key);
    }
    if (nd.ctrl.ctrl === "branch") scanReads(nd.ctrl.cond, key);
    if (nd.ctrl.ctrl === "ret") scanReads(nd.ctrl.val, key);
    for (const r of defsHere) {
      defCount.set(r, (defCount.get(r) || 0) + 1);
    }
  }
  function scanReads(v, key) {
    if (!v || typeof v !== "object") return;
    if (v.t === "reg") {
      if (!readNodes.has(v.name)) readNodes.set(v.name, new Set());
      readNodes.get(v.name).add(key);
    }
    if (v.t === "idx") { scanReads(v.o, key); scanReads(v.k, key); }
    else if (v.t === "bin") { scanReads(v.a, key); scanReads(v.b, key); }
    else if (v.t === "un" || v.t === "len") scanReads(v.e, key);
    else if (v.t === "call") { scanReads(v.fn, key); v.args.forEach((x) => scanReads(x, key)); }
    else if (v.t === "tbl") v.fields.forEach((f) => { if (f.key) scanReads(f.key, key); scanReads(f.value, key); });
  }
  const isVar = new Set();
  for (const [reg, cnt] of defCount) {
    if (cnt > 1) isVar.add(reg);
  }
  for (const [reg, nodesSet] of readNodes) {
    if (nodesSet.size > 1) isVar.add(reg);
  }
  for (const reg of isVar) ctx.varRegs.add(fn.entry + "|" + reg);
  // urutkan penamaan berdasar kemunculan def pertama (DFS dari entry)
  const order = [];
  const seen = new Set();
  const start = cfg.has(fn.entry) ? fn.entry : [...cfg.keys()][0];
  const stack = [start];
  while (stack.length) {
    const k = stack.pop();
    if (seen.has(k) || !cfg.has(k)) continue;
    seen.add(k);
    for (const op of cfg.get(k).ops) {
      if (op.t === "setreg" && op.reg !== "__pos__" && isVar.has(op.reg) && !order.includes(op.reg)) order.push(op.reg);
    }
    for (const e of cfg.get(k).edges) if (typeof e.to === "number") stack.push(e.to);
  }
  const naming = ctx.varNames.get(fn.entry) || new Map();
  ctx.varNames.set(fn.entry, naming);
  order.forEach((reg, i) => {
    if (!naming.has(reg)) naming.set(reg, "v" + (i + 1));
  });
}

// konteks emit global
function makeCtx(fns, rootEntry, realEntry, droppedNodes, boxNames, vm) {
  const varRegs = new Set();
  const varNames = new Map(); // fnEntry -> Map(reg -> name)
  const boxNameMap = boxNames;
  const ctx = {
    vm, fns, rootEntry, realEntry, droppedNodes, varRegs, varNames,
    varName(fn, reg) {
      const m = varNames.get(fn.entry);
      if (m && m.has(reg)) return m.get(reg);
      return "r_" + reg;
    },
    varIsLocal(fn, reg) {
      return varRegs.has(fn.entry + "|" + reg);
    },
    boxName(id) {
      return boxNameMap.get(id) || "U" + id;
    },
  };
  return ctx;
}

const PREC = { or: 1, and: 2, "==": 3, "~=": 3, "<": 3, ">": 3, "<=": 3, ">=": 3, "..": 5, "+": 6, "-": 6, "*": 7, "/": 7, "%": 7, un: 8, "^": 9 };

function emitStr(s) {
  let out = '"';
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    const ch = s[i];
    if (ch === '"') out += '\\"';
    else if (ch === "\\") out += "\\\\";
    else if (ch === "\n") out += "\\n";
    else if (ch === "\t") out += "\\t";
    else if (ch === "\r") out += "\\r";
    else if (c < 32 || c > 126) out += "\\" + String(c).padStart(3, "0");
    else out += ch;
  }
  return out + '"';
}

function emitNum(n) {
  if (Number.isInteger(n) && Math.abs(n) < 1e15) return String(n);
  return String(n);
}

let EMIT_DEPTH = 0;
function emitExpr(ctx, fn, v, prec) {
  if (++EMIT_DEPTH > 60) {
    EMIT_DEPTH--;
    throw new Error("emitExpr terlalu dalam: v=" + JSON.stringify(v).slice(0, 120) + " fn=" + fn.entry);
  }
  try {
    return emitExprInner(ctx, fn, v, prec);
  } catch (e) {
    if (e instanceof RangeError) {
      throw new Error("overflow di depth " + EMIT_DEPTH + " v=" + JSON.stringify(v).slice(0, 200));
    }
    throw e;
  } finally { EMIT_DEPTH--; }
}

function emitExprInner(ctx, fn, v, prec) {
  prec = prec === undefined ? 0 : prec;
  if (!v) return "nil";
  switch (v.t) {
    case "const":
      if (v.v === null) return "nil";
      if (typeof v.v === "string") return emitStr(v.v);
      if (typeof v.v === "number") return emitNum(v.v);
      return v.v ? "true" : "false";
    case "reg": case "box": {
      const name = v.t === "box" ? ctx.boxName(v.id) : ctx.varName(fn, v.name);
      return name;
    }
    case "gread": {
      const k = v.key;
      return isIdentSafe(k) ? k : '_G[' + emitStr(k) + ']';
    }
    case "arg": return v.idx === null || v.idx === undefined ? "..." : "p" + v.idx;
    case "vararg": return "...";
    case "junk": return "nil";
    case "upvslot": return "UPVALS[" + v.k + "]";
    case "len": return maybeParen("#" + emitExpr(ctx, fn, v.e, PREC.un), prec, PREC.un);
    case "un": {
      const inner = emitExpr(ctx, fn, v.e, v.op === "not" ? PREC.un : PREC.un);
      const s = v.op === "not" ? "not " + inner : v.op + inner;
      return maybeParen(s, prec, PREC.un);
    }
    case "bin": {
      const p = PREC[v.op] || 4;
      let a = emitExpr(ctx, fn, v.a, p);
      let b = emitExpr(ctx, fn, v.b, p + (v.op === "^" ? 0 : 1));
      // .. asosiatif kanan; - / tidak asosiatif
      if (v.op === "..") b = emitExpr(ctx, fn, v.b, p);
      const s = a + " " + (["and", "or", "not"].includes(v.op) ? v.op : v.op) + " " + b;
      return maybeParen(s, prec, p);
    }
    case "idx": {
      const o = emitExpr(ctx, fn, v.o, PREC.un);
      if (isConst(v.k) && typeof v.k.v === "string" && isIdentSafe(v.k.v)) {
        return maybeParen(o + "." + v.k.v, prec, PREC.un);
      }
      return maybeParen(o + "[" + emitExpr(ctx, fn, v.k, 0) + "]", prec, PREC.un);
    }
    case "call": return maybeParen(emitCallExpr(ctx, fn, v) || "nil", prec, PREC.un);
    case "closure": {
      const child = ctx.fns.get(v.entry);
      if (!child) return "nil";
      let body;
      try { body = decompileFunctionBody(child, ctx.vm, ctx); }
      catch (e) {
        return "function()\n  -- [devirt] fungsi (entry " + v.entry + ") gagal didekompilasi\nend";
      }
      const params = closureParamsOf(child);
      return "function(" + params + ")\n" + body.map((l) => "  " + l).join("\n") + "\nend";
    }
    case "tbl": {
      const parts = [];
      for (const f of v.fields) {
        if (f.key && isConst(f.key) && typeof f.key.v === "string" && isIdentSafe(f.key.v)) {
          parts.push(f.key.v + " = " + emitExpr(ctx, fn, f.value, 1));
        } else if (f.key) {
          parts.push("[" + emitExpr(ctx, fn, f.key, 0) + "] = " + emitExpr(ctx, fn, f.value, 1));
        } else {
          parts.push(emitExpr(ctx, fn, f.value, 1));
        }
      }
      return "{" + (parts.length ? " " + parts.join(", ") + " " : "") + "}";
    }
    case "ext": return v.name;
    default: return "nil";
  }
  function maybeParen(s, outer, inner) {
    return inner < outer ? "(" + s + ")" : s;
  }
}

function closureParamsOf(childFn) {
  // dihitung dari penggunaan args[i] — disimpan saat decompileFunctionBody?
  return childFn.__params || "";
}

function emitCallExpr(ctx, fn, v) {
  if (!v || v.t !== "call") return null;
  // peephole: f(unpack({g(x)})) -> f(g(x))
  if (v.args.length === 1 && v.args[0] && v.args[0].t === "call" &&
      v.args[0].fn && v.args[0].fn.t === "gread" && v.args[0].fn.key === "unpack" &&
      v.args[0].args.length === 1 && v.args[0].args[0].t === "tbl" &&
      v.args[0].args[0].fields.length === 1 && !v.args[0].args[0].fields[0].key &&
      v.args[0].args[0].fields[0].value && v.args[0].args[0].fields[0].value.t === "call") {
    return emitCallExpr(ctx, fn, { ...v, args: [v.args[0].args[0].fields[0].value] });
  }
  let fnStr;
  if (v.fn.t === "idx") {
    const o = emitExpr(ctx, fn, v.fn.o, PREC.un);
    if (isConst(v.fn.k) && typeof v.fn.k.v === "string" && isIdentSafe(v.fn.k.v)) {
      fnStr = o + "." + v.fn.k.v;
    } else {
      fnStr = o + "[" + emitExpr(ctx, fn, v.fn.k, 0) + "]";
    }
  } else {
    fnStr = emitExpr(ctx, fn, v.fn, PREC.un);
  }
  const args = v.args.map((a) => emitExpr(ctx, fn, a, 1));
  return fnStr + "(" + args.join(", ") + ")";
}

function emitAssign(name, val, ctx, fn) {
  // peephole: {f(x)} + unpack -> langsung
  if (val && val.t === "tbl" && val.fields.length === 1 && !val.fields[0].key &&
      val.fields[0].value && val.fields[0].value.t === "call") {
    // penanda: dipakai via unpack nanti — biarkan sederhana
  }
  if (val && val.t === "closure") {
    const child = ctx.fns.get(val.entry);
    if (child) {
      let body;
      try { body = decompileFunctionBody(child, ctx.vm, ctx); }
      catch (e) { body = ["-- [devirt] fungsi gagal didekompilasi"]; }
      return "function " + name + "(" + closureParamsOf(child) + ")\n" +
        body.map((l) => "  " + l).join("\n") + "\n" + "end";
    }
  }
  return "local " + name + " = " + emitExpr(ctx, fn, val, 1);
}

// ---------------------------------------------------------------------------
// 9) ENTRY UTAMA
// ---------------------------------------------------------------------------
function decompile(src) {
  const warnings = [];
  const stats = { stringsResolved: 0, opsRemoved: 0, functions: 0 };
  try {
    const block = luaParse(src);
    const vm = extractVM(block);
    if (!vm) return { ok: false, error: "pola VM tidak dikenali" };
    if (vm.entry === null) return { ok: false, error: "entri root tidak ditemukan" };

    const built = buildFunctions(vm);
    if (!built) return { ok: false, error: "inventaris fungsi gagal" };
    const fns = built.functions;
    stats.functions = fns.size;

    resolveBoxes(vm, fns, built.rootEntry);
    const machClosures = classifyClosures(vm, fns);
    const calls = collectDecryptSites(vm, fns);
    const decryptor = buildStaticDecryptor(vm, fns, calls, warnings);
    const fe = findRealEntry(vm, fns, built.rootEntry, machClosures);
    if (fe.realEntry === null) return { ok: false, error: "entri asli root tidak ditemukan" };
    const ctx0 = { droppedNodes: new Set(), deadFnEntries: new Set() };
    const strip = stripAndDCE(vm, fns, built.rootEntry, fe.realEntry, fe.machineryNodes, machClosures, decryptor, warnings, stats);

    // penamaan box: urut kemunculan store di root/real flow
    const boxNames = new Map();
    let boxSeq = 0;
    const rootFn = fns.get(built.rootEntry);
    for (const key of rootFn.handlerKeys) {
      for (const op of vm.handlers[key].__norm.ops) {
        if ((op.t === "boxstore" || op.t === "slotstore") && typeof op.boxId === "number" && !boxNames.has(op.boxId)) {
          boxNames.set(op.boxId, "U" + (++boxSeq));
        }
      }
    }

    const ctx = makeCtx(fns, built.rootEntry, fe.realEntry, strip.droppedNodes, boxNames, vm);
    // tetapkan realEntry pada root
    const rootFn2 = fns.get(built.rootEntry);
    rootFn2.entry = fe.realEntry; // emit mulai dari real entry
    const body = decompileFunctionBody(rootFn2, vm, ctx);
    const code = body.join("\n");
    return { ok: true, code, warnings, stats };
  } catch (e) {
    return { ok: false, error: String(e && e.message || e) + " @ " + String(e && e.stack || "").split("\n")[1], warnings, stats };
  }
}

self.DEVIRT = { decompile };
