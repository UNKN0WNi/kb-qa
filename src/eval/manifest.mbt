///|
pub struct ManifestChunk {
  id : String
  relpath : String
  index : Int
  content_sha8 : String
  start_line : Int
  end_line : Int
  start_byte : Int
  end_byte : Int
  heading_path : String
}

///|
pub struct ManifestFile {
  relpath : String
  sha256 : String
  chunks : Array[ManifestChunk]
}

///|
pub struct Manifest {
  chunking_version : String
  source : String
  files : Array[ManifestFile]
  chunk_manifest_sha256 : String
}

///|
pub struct ManifestBuildFile {
  relpath : String
  sha256 : String
  chunks : Array[@chunk.Chunk]
}

///|
fn is_hex_string(s : String, len : Int) -> Bool {
  if s.length() != len {
    return false
  }
  for c in s.to_array() {
    let ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')
    if !ok {
      return false
    }
  }
  true
}

///|
fn canonical_escape_field(s : String) -> String {
  let sb = StringBuilder()
  for ch in s.to_array() {
    if ch == '\\' {
      sb.write_string("\\\\")
    } else if ch == '\t' {
      sb.write_string("\\t")
    } else if ch == '\n' {
      sb.write_string("\\n")
    } else if ch == '\r' {
      sb.write_string("\\r")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// Canonical chunk manifest text hashed into `chunk_manifest_sha256`:
/// header `kb-qa-chunk-manifest-v2\n`, then for each file sorted by explicit
/// code-point relpath: `file\t<relpath>\n`, then for each chunk:
/// `chunk\t<id>\t<relpath>\t<index>\t<content_sha8>\t<start_line>\t<end_line>\t<start_byte>\t<end_byte>\t<heading_path>\n`.
/// Free-text fields escape backslash, tab, CR and LF.
pub fn chunk_manifest_canonical_text(files : Array[ManifestFile]) -> String {
  let sorted = files.copy()
  sorted.sort_by(fn(a, b) { @textcmp.compare_codepoints(a.relpath, b.relpath) })
  let sb = StringBuilder()
  sb.write_string("kb-qa-chunk-manifest-v2\n")
  for f in sorted {
    sb.write_string("file\t")
    sb.write_string(canonical_escape_field(f.relpath))
    sb.write_char('\n')
    for c in f.chunks {
      sb.write_string("chunk\t")
      sb.write_string(canonical_escape_field(c.id))
      sb.write_char('\t')
      sb.write_string(canonical_escape_field(c.relpath))
      sb.write_char('\t')
      sb.write_string(c.index.to_string())
      sb.write_char('\t')
      sb.write_string(c.content_sha8)
      sb.write_char('\t')
      sb.write_string(c.start_line.to_string())
      sb.write_char('\t')
      sb.write_string(c.end_line.to_string())
      sb.write_char('\t')
      sb.write_string(c.start_byte.to_string())
      sb.write_char('\t')
      sb.write_string(c.end_byte.to_string())
      sb.write_char('\t')
      sb.write_string(canonical_escape_field(c.heading_path))
      sb.write_char('\n')
    }
  }
  sb.to_string()
}

///|
pub fn compute_chunk_manifest_sha256(files : Array[ManifestFile]) -> String {
  @sha256.sha256_hex_string(chunk_manifest_canonical_text(files))
}

///|
pub fn build_manifest(source : String, build_files : Array[ManifestBuildFile]) -> Manifest {
  let sorted = build_files.copy()
  sorted.sort_by(fn(a, b) { @textcmp.compare_codepoints(a.relpath, b.relpath) })
  let files : Array[ManifestFile] = []
  for bf in sorted {
    let mchunks : Array[ManifestChunk] = []
    for c in bf.chunks {
      mchunks.push(ManifestChunk::{
        id: @chunk.logical_id(c.meta),
        relpath: c.meta.relpath,
        index: c.meta.index,
        content_sha8: c.meta.content_sha8,
        start_line: c.meta.start_line,
        end_line: c.meta.end_line,
        start_byte: c.meta.start_byte,
        end_byte: c.meta.end_byte,
        heading_path: c.meta.heading_path,
      })
    }
    files.push(ManifestFile::{ relpath: bf.relpath, sha256: bf.sha256, chunks: mchunks })
  }
  let hash = compute_chunk_manifest_sha256(files)
  Manifest::{
    chunking_version: @chunk.CHUNKING_VERSION,
    source,
    files,
    chunk_manifest_sha256: hash,
  }
}

///|
pub fn manifest_all_chunk_ids(m : Manifest) -> Array[String] {
  let ids : Array[String] = []
  for f in m.files {
    for c in f.chunks {
      ids.push(c.id)
    }
  }
  ids
}

///|
/// Deterministic pretty JSON matching fixtures/schema/manifest.schema.json.
pub fn manifest_to_json(m : Manifest) -> String {
  let sb = StringBuilder()
  sb.write_string("{\n")
  sb.write_string("  \"chunking_version\": ")
  sb.write_string(@llm.json_escape(m.chunking_version))
  sb.write_string(",\n")
  sb.write_string("  \"source\": ")
  sb.write_string(@llm.json_escape(m.source))
  sb.write_string(",\n")
  sb.write_string("  \"files\": [\n")
  for fi in 0..<m.files.length() {
    let f = m.files[fi]
    sb.write_string("    {\n")
    sb.write_string("      \"relpath\": ")
    sb.write_string(@llm.json_escape(f.relpath))
    sb.write_string(",\n")
    sb.write_string("      \"sha256\": ")
    sb.write_string(@llm.json_escape(f.sha256))
    sb.write_string(",\n")
    sb.write_string("      \"chunks\": [\n")
    for ci in 0..<f.chunks.length() {
      let c = f.chunks[ci]
      sb.write_string("        {\n")
      sb.write_string("          \"id\": ")
      sb.write_string(@llm.json_escape(c.id))
      sb.write_string(",\n")
      sb.write_string("          \"relpath\": ")
      sb.write_string(@llm.json_escape(c.relpath))
      sb.write_string(",\n")
      sb.write_string("          \"index\": ")
      sb.write_string(c.index.to_string())
      sb.write_string(",\n")
      sb.write_string("          \"content_sha8\": ")
      sb.write_string(@llm.json_escape(c.content_sha8))
      sb.write_string(",\n")
      sb.write_string("          \"start_line\": ")
      sb.write_string(c.start_line.to_string())
      sb.write_string(",\n")
      sb.write_string("          \"end_line\": ")
      sb.write_string(c.end_line.to_string())
      sb.write_string(",\n")
      sb.write_string("          \"start_byte\": ")
      sb.write_string(c.start_byte.to_string())
      sb.write_string(",\n")
      sb.write_string("          \"end_byte\": ")
      sb.write_string(c.end_byte.to_string())
      sb.write_string(",\n")
      sb.write_string("          \"heading_path\": ")
      sb.write_string(@llm.json_escape(c.heading_path))
      sb.write_string("\n        }")
      if ci + 1 < f.chunks.length() {
        sb.write_char(',')
      }
      sb.write_char('\n')
    }
    sb.write_string("      ]\n    }")
    if fi + 1 < m.files.length() {
      sb.write_char(',')
    }
    sb.write_char('\n')
  }
  sb.write_string("  ],\n")
  sb.write_string("  \"chunk_manifest_sha256\": ")
  sb.write_string(@llm.json_escape(m.chunk_manifest_sha256))
  sb.write_string("\n}\n")
  sb.to_string()
}

///|
fn manifest_get_string(m : Map[String, Json], key : String, at : String) -> String raise EvalError {
  match m.get(key) {
    Some(String(s)) => s
    _ => raise EvalDataError(at + ": " + key + " must be a string")
  }
}

///|
/// Strict integer parsing: rejects fractional and out-of-range numbers instead
/// of silently truncating them.
fn manifest_get_int(m : Map[String, Json], key : String, at : String) -> Int raise EvalError {
  match m.get(key) {
    Some(Number(n, ..)) => {
      if n < 0.0 || n > 2147483647.0 {
        raise EvalDataError(at + ": " + key + " must be a non-negative 32-bit integer")
      }
      let i = n.to_int()
      if i.to_double() != n {
        raise EvalDataError(at + ": " + key + " must be an integer, got " + n.to_string())
      }
      i
    }
    _ => raise EvalDataError(at + ": " + key + " must be an integer")
  }
}

///|
fn manifest_expect_keys(m : Map[String, Json], keys : Array[String], at : String) -> Unit raise EvalError {
  if m.length() != keys.length() {
    raise EvalDataError(at + ": unexpected or missing object fields")
  }
  for k in keys {
    match m.get(k) {
      None => raise EvalDataError(at + ": missing field " + k)
      _ => ()
    }
  }
}

///|
pub fn parse_manifest_json(text : String) -> Manifest raise EvalError {
  let parsed = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => raise EvalDataError("manifest is not valid JSON")
  }
  let obj = match parsed {
    Object(m) => m
    _ => raise EvalDataError("manifest top-level must be an object")
  }
  manifest_expect_keys(
    obj,
    ["chunking_version", "source", "files", "chunk_manifest_sha256"],
    "manifest",
  )
  let chunking_version = manifest_get_string(obj, "chunking_version", "manifest")
  let source = manifest_get_string(obj, "source", "manifest")
  let arr = match obj.get("files") {
    Some(Array(a)) => a
    _ => raise EvalDataError("manifest.files must be an array")
  }
  let files : Array[ManifestFile] = []
  let seen_files : Map[String, Bool] = Map([])
  let seen_chunk_ids : Map[String, Bool] = Map([])
  let mut fi = 0
  for fitem in arr {
    let at = "manifest.files[" + fi.to_string() + "]"
    let fm = match fitem {
      Object(m) => m
      _ => raise EvalDataError(at + " must be an object")
    }
    manifest_expect_keys(fm, ["relpath", "sha256", "chunks"], at)
    let relpath = manifest_get_string(fm, "relpath", at)
    if relpath.is_empty() {
      raise EvalDataError(at + ".relpath must be a non-empty string")
    }
    match seen_files.get(relpath) {
      Some(_) => raise EvalDataError(at + ": duplicate file relpath " + relpath)
      None => ()
    }
    seen_files[relpath] = true
    let sha = manifest_get_string(fm, "sha256", at)
    if !is_hex_string(sha, 64) {
      raise EvalDataError(at + ".sha256 must be 64 lowercase hex chars")
    }
    let carr = match fm.get("chunks") {
      Some(Array(a)) => a
      _ => raise EvalDataError(at + ".chunks must be an array")
    }
    let chunks : Array[ManifestChunk] = []
    let mut ci = 0
    for citem in carr {
      let cat = at + ".chunks[" + ci.to_string() + "]"
      let cm = match citem {
        Object(m) => m
        _ => raise EvalDataError(cat + " must be an object")
      }
      manifest_expect_keys(
        cm,
        [
          "id", "relpath", "index", "content_sha8", "start_line", "end_line",
          "start_byte", "end_byte", "heading_path",
        ],
        cat,
      )
      let id = manifest_get_string(cm, "id", cat)
      let crel = manifest_get_string(cm, "relpath", cat)
      if crel != relpath {
        raise EvalDataError(cat + ".relpath must equal enclosing file relpath")
      }
      let cidx = manifest_get_int(cm, "index", cat)
      let sha8 = manifest_get_string(cm, "content_sha8", cat)
      if !is_hex_string(sha8, 8) {
        raise EvalDataError(cat + ".content_sha8 must be 8 lowercase hex chars")
      }
      let sl = manifest_get_int(cm, "start_line", cat)
      let el = manifest_get_int(cm, "end_line", cat)
      let sb = manifest_get_int(cm, "start_byte", cat)
      let eb = manifest_get_int(cm, "end_byte", cat)
      let heading = manifest_get_string(cm, "heading_path", cat)
      if cidx != ci {
        raise EvalDataError(cat + ": index must be contiguous from 0 (expected " + ci.to_string() + ")")
      }
      if sl < 1 || el < 1 {
        raise EvalDataError(cat + ": line numbers must be >= 1")
      }
      if el < sl {
        raise EvalDataError(cat + ": end_line must be >= start_line")
      }
      if sb < 0 || eb <= sb {
        raise EvalDataError(cat + ": byte range must be half-open [start_byte,end_byte) with end_byte > start_byte")
      }
      if id != crel + "#" + cidx.to_string() {
        raise EvalDataError(cat + ": id must equal relpath#index")
      }
      match seen_chunk_ids.get(id) {
        Some(_) => raise EvalDataError(cat + ": duplicate chunk id " + id)
        None => ()
      }
      seen_chunk_ids[id] = true
      chunks.push(ManifestChunk::{
        id,
        relpath: crel,
        index: cidx,
        content_sha8: sha8,
        start_line: sl,
        end_line: el,
        start_byte: sb,
        end_byte: eb,
        heading_path: heading,
      })
      ci += 1
    }
    files.push(ManifestFile::{ relpath, sha256: sha, chunks })
    fi += 1
  }
  let cms = manifest_get_string(obj, "chunk_manifest_sha256", "manifest")
  if !is_hex_string(cms, 64) {
    raise EvalDataError("manifest.chunk_manifest_sha256 must be 64 lowercase hex chars")
  }
  let recomputed = compute_chunk_manifest_sha256(files)
  if recomputed != cms {
    raise EvalDataError(
      "manifest.chunk_manifest_sha256 does not match hash of manifest files/chunks (stored=" +
      cms +
      " recomputed=" +
      recomputed +
      ")",
    )
  }
  Manifest::{
    chunking_version,
    source,
    files,
    chunk_manifest_sha256: cms,
  }
}

///|
pub async fn load_manifest(path : String) -> Manifest raise EvalError {
  let text = read_text(path)
  parse_manifest_json(text)
}

///|
pub async fn save_manifest(path : String, m : Manifest) -> Unit raise EvalError {
  write_text(path, manifest_to_json(m))
}

///|
pub struct DriftReport {
  ok : Bool
  differences : Array[String]
}

///|
/// Compare the committed manifest (expected) with a manifest recomputed from the
/// current corpus (actual). Every difference is listed explicitly.
pub fn check_manifest_drift(expected : Manifest, actual : Manifest) -> DriftReport {
  let diffs : Array[String] = []
  if expected.chunking_version != actual.chunking_version {
    diffs.push(
      "chunking_version changed: manifest=" +
      expected.chunking_version +
      " current=" +
      actual.chunking_version,
    )
  }
  let exp_map : Map[String, ManifestFile] = Map([])
  for f in expected.files {
    exp_map[f.relpath] = f
  }
  let act_map : Map[String, ManifestFile] = Map([])
  for f in actual.files {
    act_map[f.relpath] = f
  }
  let exp_keys : Array[String] = []
  for f in expected.files {
    exp_keys.push(f.relpath)
  }
  exp_keys.sort_by(fn(a, b) { @textcmp.compare_codepoints(a, b) })
  let act_keys : Array[String] = []
  for f in actual.files {
    act_keys.push(f.relpath)
  }
  act_keys.sort_by(fn(a, b) { @textcmp.compare_codepoints(a, b) })
  for rel in exp_keys {
    match act_map.get(rel) {
      None => diffs.push("file missing from corpus: " + rel)
      Some(af) => {
        let ef = exp_map[rel]
        if ef.sha256 != af.sha256 {
          diffs.push(
            "file sha256 changed: " +
            rel +
            " manifest=" +
            ef.sha256[:12].to_owned() +
            " current=" +
            af.sha256[:12].to_owned(),
          )
        }
        if ef.chunks.length() != af.chunks.length() {
          diffs.push(
            "chunk count changed: " +
            rel +
            " manifest=" +
            ef.chunks.length().to_string() +
            " current=" +
            af.chunks.length().to_string(),
          )
        }
        let max_n = if ef.chunks.length() > af.chunks.length() {
          ef.chunks.length()
        } else {
          af.chunks.length()
        }
        for i in 0..<max_n {
          if i >= ef.chunks.length() {
            diffs.push(
              "extra chunk in corpus: " + af.chunks[i].id + " (" + rel + " index " + i.to_string() + ")",
            )
          } else if i >= af.chunks.length() {
            diffs.push("missing chunk in corpus: " + ef.chunks[i].id)
          } else {
            let ec = ef.chunks[i]
            let ac = af.chunks[i]
            if ec.id != ac.id {
              diffs.push("chunk id changed: manifest=" + ec.id + " current=" + ac.id)
            }
            if ec.content_sha8 != ac.content_sha8 {
              diffs.push(
                "chunk content changed: " +
                ec.id +
                " manifest_sha8=" +
                ec.content_sha8 +
                " current_sha8=" +
                ac.content_sha8,
              )
            }
            if ec.start_line != ac.start_line || ec.end_line != ac.end_line {
              diffs.push(
                "chunk line range changed: " +
                ec.id +
                " manifest=" +
                ec.start_line.to_string() +
                "-" +
                ec.end_line.to_string() +
                " current=" +
                ac.start_line.to_string() +
                "-" +
                ac.end_line.to_string(),
              )
            }
            if ec.relpath != ac.relpath || ec.index != ac.index {
              diffs.push("chunk location metadata changed: " + ec.id)
            }
            if ec.start_byte != ac.start_byte || ec.end_byte != ac.end_byte {
              diffs.push(
                "chunk byte range changed: " +
                ec.id +
                " manifest=" +
                ec.start_byte.to_string() +
                ":" +
                ec.end_byte.to_string() +
                " current=" +
                ac.start_byte.to_string() +
                ":" +
                ac.end_byte.to_string(),
              )
            }
            if ec.heading_path != ac.heading_path {
              diffs.push("chunk heading_path changed: " + ec.id)
            }
          }
        }
      }
    }
  }
  // New files not in manifest
  for rel in act_keys {
    match exp_map.get(rel) {
      None => diffs.push("new file not in manifest: " + rel)
      Some(_) => ()
    }
  }
  if expected.chunk_manifest_sha256 != actual.chunk_manifest_sha256 {
    diffs.push(
      "chunk_manifest_sha256 mismatch: manifest=" +
      expected.chunk_manifest_sha256 +
      " current=" +
      actual.chunk_manifest_sha256,
    )
  }
  DriftReport::{ ok: diffs.length() == 0, differences: diffs }
}

///|
test "manifest canonical text and drift detection" {
  let chunk1 = @chunk.chunk_markdown("corpus/a.md", "# A\n\n内容一。\n")[0]
  let mf = ManifestBuildFile::{
    relpath: "corpus/a.md",
    sha256: "0000000000000000000000000000000000000000000000000000000000000000",
    chunks: [chunk1],
  }
  let m = build_manifest("test", [mf])
  assert_eq(m.files.length(), 1)
  assert_eq(m.files[0].chunks.length(), 1)
  assert_eq(m.chunk_manifest_sha256.length(), 64)
  let json = manifest_to_json(m)
  let parsed = parse_manifest_json(json) catch { _ => { assert_true(false); return } }
  assert_eq(parsed.chunk_manifest_sha256, m.chunk_manifest_sha256)
  let drift = check_manifest_drift(m, parsed)
  assert_true(drift.ok)
  let mutated = Manifest::{
    chunking_version: parsed.chunking_version,
    source: parsed.source,
    files: [
      ManifestFile::{
        relpath: "corpus/a.md",
        sha256: "1111111111111111111111111111111111111111111111111111111111111111",
        chunks: parsed.files[0].chunks,
      },
    ],
    chunk_manifest_sha256: parsed.chunk_manifest_sha256,
  }
  let d2 = check_manifest_drift(parsed, mutated)
  assert_eq(d2.ok, false)
  assert_true(d2.differences.length() >= 1)
  assert_true(d2.differences[0].contains("file sha256 changed"))
}

///|
test "manifest parser rejects fractional ints duplicate files and hash mismatch" {
  let c1 = @chunk.chunk_markdown("corpus/a.md", "# A\n\n内容一。\n")[0]
  let mf = ManifestBuildFile::{
    relpath: "corpus/a.md",
    sha256: "0000000000000000000000000000000000000000000000000000000000000000",
    chunks: [c1],
  }
  let m = build_manifest("test", [mf])
  let json = manifest_to_json(m)
  let frac = json.replace_all(old="\"index\": 0", new="\"index\": 0.5")
  let mut frac_bad = false
  try {
    let _ = parse_manifest_json(frac)
  } catch {
    EvalDataError(_) => frac_bad = true
    _ => ()
  }
  assert_true(frac_bad)
  let other_hash = if m.chunk_manifest_sha256 == "0000000000000000000000000000000000000000000000000000000000000000" {
    "1111111111111111111111111111111111111111111111111111111111111111"
  } else {
    "0000000000000000000000000000000000000000000000000000000000000000"
  }
  let tampered = json.replace_all(old=m.chunk_manifest_sha256, new=other_hash)
  let mut hash_bad = false
  try {
    let _ = parse_manifest_json(tampered)
  } catch {
    EvalDataError(_) => hash_bad = true
    _ => ()
  }
  assert_true(hash_bad)
  let dup_files = [
    ManifestFile::{ relpath: "corpus/a.md", sha256: mf.sha256, chunks: m.files[0].chunks },
    ManifestFile::{ relpath: "corpus/a.md", sha256: mf.sha256, chunks: m.files[0].chunks },
  ]
  let dup_manifest = Manifest::{
    chunking_version: m.chunking_version,
    source: "test",
    files: dup_files,
    chunk_manifest_sha256: compute_chunk_manifest_sha256(dup_files),
  }
  let mut dup_bad = false
  try {
    let _ = parse_manifest_json(manifest_to_json(dup_manifest))
  } catch {
    EvalDataError(_) => dup_bad = true
    _ => ()
  }
  assert_true(dup_bad)
}
