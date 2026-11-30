//! foreign: `[foreign]` libraries read into binding packages. C: the declarations in clang's AST of the header (`-ast-dump=json`) and its macros (`-dM -E`).

from std.fs use Disk

from std.process use Commands, RunOptions

from std.json use parse as parse_json, JsonValue, Object, Text, Array, Null, Boolean, Integer

from ast use Decl, FnDecl, TypeExpr, ExternDef, ExternFn, UseDef, Named, Refined, UnitType, Key

use binary

use codebase

from deps use ForeignEntry, foreign_entries, python_executable, sha256_hex

from parse use parse_module

from text use type_text


/// A C declaration read from the header, as the binding states it in Strata.
/// `symbol`: the C name. `text`: its `extern c` declaration. `doc`: the
/// header's comment, its first paragraph.
pub type CFunction = { symbol: String, text: String, doc: List[String] }

/// What the reader made of a header: the handle types (C name and Strata
/// name), the functions, the constants as Strata functions, and what it
/// left out, each with why.
pub type CReading = {
  handles: List[(String, String)],
  functions: List[CFunction],
  constants: List[String],
  skipped: List[(String, String)],
}

/// The type a C type crosses as: a parameter's Strata type and whether it
/// is `mut`, or why it can't cross.
type Crossing = | Crosses { ty: String, mutable: Bool } | Refused(String)

/// clang's AST dump: one JSON object per declaration, one after another.
pub fn declarations(dump: String) -> Result[List[JsonValue], String] {
  if trim(dump) == "" {
    return Ok([])
  }
  match parse_json("[" + replace(dump, "\n}\n{", "\n},\n{") + "]") {
    Ok(Array(xs)) => Ok(xs),
    Ok(_) => Err("clang's dump isn't a list of declarations"),
    Err(e) => Err("clang's dump: " + e),
  }
}

fn field(v: JsonValue, key: String) -> Option[JsonValue] {
  match v {
    Object(fs) => {
      for (k, x) in fs {
        if k == key {
          return Some(x)
        }
      }
      None
    },
    _ => None,
  }
}

fn text_field(v: JsonValue, key: String) -> String {
  match field(v, key) {
    Some(Text(s)) => s,
    _ => "",
  }
}

fn inner(v: JsonValue) -> List[JsonValue] {
  match field(v, "inner") {
    Some(Array(xs)) => xs,
    _ => [],
  }
}

fn qual_type(v: JsonValue) -> String {
  match field(v, "type") {
    Some(t) => if text_field(t, "desugaredQualType") != "" {
      text_field(t, "desugaredQualType")
    } else {
      text_field(t, "qualType")
    },
    None => "",
  }
}

/// `sqlite3_stmt` as `Sqlite3Stmt`.
pub fn type_name(c: String) -> String {
  join(
    split(c, "_").filter(p -> p != "").map(p -> to_upper(byte_slice(p, 0, 1)) + byte_slice(p, 1, byte_len(p))),
    "",
  )
}

/// `ppDb` as `pp_db`, `zSql` as `z_sql`; a Strata keyword gets `_c` after it.
pub fn local_name(c: String) -> String {
  mut out := ""
  mut previous_lower := false
  for ch in chars(c) {
    lower := to_lower(ch)
    if lower != ch && previous_lower {
      out = out + "_"
    }
    out = out + lower
    previous_lower = lower == ch && ch != "_"
  }
  if is_keyword(out) {
    out + "_c"
  } else {
    out
  }
}

fn is_keyword(s: String) -> Bool {
  contains(
    [
      "fn", "type", "in", "match", "if", "else", "for", "while", "return",
      "mut", "true", "false", "use", "from", "pub", "impl", "trait", "extern",
      "test", "law", "model", "where", "requires", "ensures", "it", "self",
      "break", "continue", "spawn", "scope", "cap", "capability", "as",
      "loop", "old", "mock", "derive", "invariant", "comptime", "lemma",
      "assert", "select", "race", "await", "distinct", "builtin", "noalloc",
      "terminates", "blocking", "assumed", "debug", "or", "except", "and",
      "not", "is", "let", "const", "static", "do",
    ],
    s,
  )
}

/// Each typedef's name and what it stands for, from the dump.
fn typedefs(ds: List[JsonValue]) -> Dict[String, String] {
  mut out := Dict[String, String] {}
  for d in ds {
    if text_field(d, "kind") == "TypedefDecl" {
      mut out.insert(text_field(d, "name"), qual_type(d))
    }
  }
  out
}

/// A C type with its typedefs followed, `const` and spaces before `*`
/// dropped: `sqlite3_int64` as `long long`, `const char *` as `char*`.
fn plain(c: String, aliases: Dict[String, String], depth: Int) -> String {
  t0 := trim(replace(replace(c, "const ", ""), " *", "*"))
  t := replace(t0, "struct ", "")
  stars := count_stars(t)
  base := byte_slice(t, 0, byte_len(t) - stars)
  if depth < 8 {
    match get(aliases, base) {
      Some(a) => {
        if starts_with(trim(a), "struct ") {
          t
        } else {
          plain(a, aliases, depth + 1) + repeat_star(stars)
        }
      },
      None => t,
    }
  } else {
    t
  }
}

fn count_stars(t: String) -> Int {
  mut n := 0
  mut at := byte_len(t)
  while at > 0 && byte_slice(t, at - 1, at) == "*" {
    n = n + 1
    at = at - 1
  }
  n
}

fn repeat_star(n: Int) -> String {
  mut s := ""
  for _ in 0..n {
    s = s + "*"
  }
  s
}

/// A C number type's Strata type, `""` for none.
fn number(base: String) -> String {
  match base {
    "int" => "I32",
    "signed int" => "I32",
    "unsigned int" => "U32",
    "unsigned" => "U32",
    "short" => "I16",
    "unsigned short" => "U16",
    "long" => "I64",
    "unsigned long" => "U64",
    "long long" => "I64",
    "unsigned long long" => "U64",
    "char" => "I8",
    "signed char" => "I8",
    "unsigned char" => "U8",
    "double" => "Float",
    "_Bool" => "Bool",
    "bool" => "Bool",
    "int8_t" => "I8",
    "int16_t" => "I16",
    "int32_t" => "I32",
    "int64_t" => "I64",
    "uint8_t" => "U8",
    "uint16_t" => "U16",
    "uint32_t" => "U32",
    "uint64_t" => "U64",
    "size_t" => "U64",
    _ => "",
  }
}

/// How a parameter of C type `c` crosses.
fn parameter(c: String, aliases: Dict[String, String], handles: Dict[String, String]) -> Crossing {
  if contains(c, "(*)") || contains(c, "(^)") {
    return Refused(f"a function pointer `{c}`: callbacks don't cross")
  }
  t := plain(c, aliases, 0)
  stars := count_stars(t)
  base := byte_slice(t, 0, byte_len(t) - stars)
  if stars == 0 {
    n := number(base)
    if n == "" {
      Refused(f"`{c}` passed by value")
    } else {
      Crosses { ty: n, mutable: false }
    }
  } else if (base == "char" || base == "unsigned char") && stars == 1 {
    Crosses { ty: "String", mutable: false }
  } else {
    match get(handles, base) {
      Some(h) => if stars == 1 {
        Crosses { ty: h, mutable: false }
      } else if stars == 2 {
        Crosses { ty: f"Option[{h}]", mutable: true }
      } else {
        Refused(f"`{c}`: a pointer to a pointer to a pointer")
      },
      None => if stars == 1 && number(base) != "" && !contains(c, "const") {
        Crosses { ty: number(base), mutable: true }
      } else {
        Refused(f"`{c}`: a buffer or an untyped pointer")
      },
    }
  }
}

/// A result's Strata type, `""` for `void`.
fn result(c: String, aliases: Dict[String, String], handles: Dict[String, String]) -> Crossing {
  t := plain(c, aliases, 0)
  if t == "void" {
    return Crosses { ty: "", mutable: false }
  }
  stars := count_stars(t)
  base := byte_slice(t, 0, byte_len(t) - stars)
  if stars == 1 {
    match get(handles, base) {
      Some(h) => return Crosses { ty: f"Option[{h}]", mutable: false },
      None => (),
    }
  }
  match parameter(c, aliases, handles) {
    Crosses { ty, mutable } => if mutable {
      Refused(f"a result `{c}`: a pointer to a number")
    } else {
      Crosses { ty, mutable: false }
    },
    Refused(why) => Refused(why),
  }
}

/// The comment's first paragraph and the one after its `CAPI3REF:` title.
fn doc_of(d: JsonValue) -> List[String] {
  mut lines := []
  for part in inner(d) {
    if text_field(part, "kind") == "FullComment" {
      for paragraph in inner(part) {
        for t in inner(paragraph) {
          if text_field(t, "kind") == "TextComment" {
            mut lines.push(trim(text_field(t, "text")))
          }
        }
      }
    }
  }
  mut out := []
  mut paragraphs := 0
  for l0 in lines {
    l := trim(if starts_with(l0, "*") {
      byte_slice(l0, 1, byte_len(l0))
    } else {
      l0
    })
    if l == "" {
      if len(out) > 0 {
        paragraphs = paragraphs + 1
      }
    } else if paragraphs < 2 && !is_tag_line(l) {
      mut out.push(replace(replace(l, "CAPI3REF: ", ""), "^", ""))
    }
    if paragraphs >= 2 {
      break
    }
  }
  out
}

fn is_tag_line(l: String) -> Bool {
  starts_with(l, "METHOD:") || starts_with(l, "CONSTRUCTOR:") || starts_with(l, "DESTRUCTOR:")
    || starts_with(l, "KEYWORDS:") || starts_with(l, "EXPERIMENTAL")
}

/// The handles: each typedef of a struct, and each struct, by its C name.
fn handles_of(ds: List[JsonValue]) -> Dict[String, String] {
  mut out := Dict[String, String] {}
  for d in ds {
    kind := text_field(d, "kind")
    name := text_field(d, "name")
    if kind == "RecordDecl" && name != "" {
      mut out.insert(name, type_name(name))
    } else if kind == "TypedefDecl" && starts_with(trim(qual_type(d)), "struct ") {
      mut out.insert(name, type_name(name))
    }
  }
  out
}

/// The binding's declarations for `header`'s functions named with `prefix`.
pub fn read_header(ds: List[JsonValue], macros: String, prefix: String, constant_prefix: String) -> CReading {
  aliases := typedefs(ds)
  handles := handles_of(ds)
  mut functions := []
  mut skipped := []
  mut seen := Set[String] {}
  for d in ds {
    name := text_field(d, "name")
    if text_field(d, "kind") == "FunctionDecl" && starts_with(name, prefix) && !contains(seen, name) {
      mut seen.insert(name)
      full := qual_type(d)
      if contains(full, "...") {
        mut skipped.push((name, "variadic"))
        continue
      }
      returned := trim(byte_slice(full, 0, index_of(full, "(") ?? 0))
      mut params := []
      mut why := ""
      mut i := 0
      for p in inner(d) {
        if text_field(p, "kind") == "ParmVarDecl" {
          i = i + 1
          pname := if text_field(p, "name") == "" {
            f"arg{i}"
          } else {
            local_name(text_field(p, "name"))
          }
          match parameter(qual_type(p), aliases, handles) {
            Crosses { ty, mutable } => mut params.push(if mutable {
              f"mut {pname}: {ty}"
            } else {
              f"{pname}: {ty}"
            }),
            Refused(r) => if why == "" {
              why = f"parameter `{pname}`: {r}"
            },
          }
        }
      }
      if why != "" {
        mut skipped.push((name, why))
        continue
      }
      match result(returned, aliases, handles) {
        Refused(r) => mut skipped.push((name, r)),
        Crosses { ty, .. } => {
          arrow := if ty == "" {
            ""
          } else {
            " -> " + ty
          }
          mut functions.push(CFunction {
            symbol: name,
            text: f"extern c fn {name}({join(params, ", ")}){arrow}",
            doc: doc_of(d),
          })
        },
      }
    }
  }
  used := functions.fold(Set[String] {}, (acc, f) -> handles_in(acc, f.text, handles))
  mut handle_list := []
  for (c, s) in handles {
    if contains(used, s) {
      mut handle_list.push((c, s))
    }
  }
  CReading {
    handles: sorted(handle_list),
    functions,
    constants: constants_of(macros, constant_prefix),
    skipped,
  }
}

fn handles_in(acc: Set[String], text: String, handles: Dict[String, String]) -> Set[String] {
  mut out := acc
  for (_, s) in handles {
    if contains(text, s + ")") || contains(text, s + ",") || contains(text, s + "]") {
      mut out.insert(s)
    }
  }
  out
}

// ---- constants: `#define NAME value` with a number, a string or `|` and `<<` of those ----

/// Each simple `#define` named with `prefix` as a Strata function giving
/// its value.
pub fn constants_of(macros: String, prefix: String) -> List[String] {
  mut values := Dict[String, Int] {}
  mut out := []
  for line in lines(macros) {
    if !starts_with(line, "#define " + prefix) {
      continue
    }
    rest := byte_slice(line, 8, byte_len(line))
    at := index_of(rest, " ") ?? -1
    if at < 0 {
      continue
    }
    name := byte_slice(rest, 0, at)
    if contains(name, "(") {
      continue
    }
    value := trim(byte_slice(rest, at + 1, byte_len(rest)))
    short := constant_name(byte_slice(name, byte_len(prefix), byte_len(name)))
    if short == "" {
      continue
    }
    if starts_with(value, "\"") && ends_with(value, "\"") && !contains(byte_slice(value, 1, byte_len(value) - 1), "\"") && !contains(value, "\\") {
      mut out.push(f"/// `{name}`.\npub fn {short}() -> String {{\n  {value}\n}}")
    } else {
      match evaluated(tokens(value), values) {
        Some(n) => {
          mut values.insert(name, n)
          ty := if n >= -2147483648 && n <= 2147483647 {
            "I32"
          } else {
            "I64"
          }
          mut out.push(f"/// `{name}`.\npub fn {short}() -> {ty} {{\n  {n}\n}}")
        },
        None => (),
      }
    }
  }
  out
}

fn constant_name(s: String) -> String {
  n := to_lower(s)
  if n == "" || is_keyword(n) || contains("0123456789", byte_slice(n, 0, 1)) {
    if n == "" { "" } else { "c_" + n }
  } else {
    n
  }
}

fn tokens(s: String) -> List[String] {
  mut out := []
  mut word := ""
  for ch in chars(s) {
    if ch == " " || ch == "(" || ch == ")" || ch == "|" || ch == "<" {
      if word != "" {
        mut out.push(word)
        word = ""
      }
      if ch != " " {
        mut out.push(ch)
      }
    } else {
      word = word + ch
    }
  }
  if word != "" {
    mut out.push(word)
  }
  out
}

/// The value of a constant expression: numbers, earlier constants, `(…)`,
/// `|` and `<<`. `None` for anything else.
fn evaluated(ts: List[String], values: Dict[String, Int]) -> Option[Int] {
  match expression(ts, 0, values) {
    Some((n, at)) => if at == len(ts) { Some(n) } else { None },
    None => None,
  }
}

fn expression(ts: List[String], at: Int, values: Dict[String, Int]) -> Option[(Int, Int)] {
  (first, next) := shifted(ts, at, values)?
  mut n := first
  mut i := next
  while i < len(ts) && ts[i] == "|" {
    (m, after) := shifted(ts, i + 1, values)?
    n = bit_or(n, m)
    i = after
  }
  Some((n, i))
}

fn shifted(ts: List[String], at: Int, values: Dict[String, Int]) -> Option[(Int, Int)] {
  (n, next) := atom(ts, at, values)?
  if next + 1 < len(ts) && ts[next] == "<" && ts[next + 1] == "<" {
    (m, after) := atom(ts, next + 2, values)?
    if m < 0 || m > 62 {
      return None
    }
    Some((n * power_of_two(m), after))
  } else {
    Some((n, next))
  }
}

fn atom(ts: List[String], at: Int, values: Dict[String, Int]) -> Option[(Int, Int)] {
  if at >= len(ts) {
    return None
  }
  t := ts[at]
  if t == "(" {
    (n, next) := expression(ts, at + 1, values)?
    if next < len(ts) && ts[next] == ")" {
      Some((n, next + 1))
    } else {
      None
    }
  } else {
    match get(values, t) {
      Some(n) => Some((n, at + 1)),
      None => match literal(t) {
        Some(n) => Some((n, at + 1)),
        None => None,
      },
    }
  }
}

fn power_of_two(m: Int) -> Int {
  mut n := 1
  for _ in 0..m {
    n = n * 2
  }
  n
}

fn bit_or(a: Int, b: Int) -> Int {
  if a < 0 || b < 0 {
    return a
  }
  mut out := 0
  mut x := a
  mut y := b
  mut bit := 1
  while x > 0 || y > 0 {
    if x % 2 == 1 || y % 2 == 1 {
      out = out + bit
    }
    x = x / 2
    y = y / 2
    bit = bit * 2
  }
  out
}

/// A decimal or `0x` literal, with C's `u`/`l` suffixes dropped.
fn literal(t0: String) -> Option[Int] {
  mut t := to_lower(t0)
  while ends_with(t, "u") || ends_with(t, "l") {
    t = byte_slice(t, 0, byte_len(t) - 1)
  }
  if t == "" {
    return None
  }
  (digits, base) := if starts_with(t, "0x") {
    (byte_slice(t, 2, byte_len(t)), 16)
  } else {
    (t, 10)
  }
  if digits == "" {
    return None
  }
  mut n := 0
  for ch in chars(digits) {
    d := index_of("0123456789abcdef", ch) ?? 99
    if d >= base {
      return None
    }
    n = n * base + d
  }
  Some(n)
}

/// `[foreign]` libraries: each read into a binding package in the depending
/// package's `.strata/foreign/NAME`, made again when the library or the
/// package's notes module (`foreign/NAME.strata`) changes.
pub fn bindings_made(
  mut commands: Commands,
  mut disk: Disk,
  dir: String,
) -> Result[(), String] {
  text := disk.read(dir + "/strata.toml") except { return Ok(()) }
  for entry in foreign_entries(text)! {
    if entry.language == "c" {
      c_binding_made(mut commands, mut disk, dir, entry)!
    } else if entry.language == "rust" {
      rust_binding_made(mut commands, mut disk, dir, entry)!
    } else if entry.language == "python" {
      python_binding_made(mut commands, mut disk, dir, entry, python_executable(text))!
    } else {
      return Err(f"[foreign] {entry.name}: only C libraries, Rust crates and Python modules are read so far")
    }
  }
  Ok(())
}

/// Where a library's binding package is kept.
pub fn binding_dir(dir: String, name: String) -> String {
  dir + "/.strata/foreign/" + name
}

/// The version of the binding's generator, part of every stamp.
fn generator_version() -> String {
  "foreign-c 1"
}

/// The header's path: as written when absolute or found in the package,
/// else in the SDK's `usr/include`, else Homebrew's `include`.
fn header_path(mut commands: Commands, disk: Disk, dir: String, header: String) -> Result[String, String] {
  if starts_with(header, "/") {
    return Ok(header)
  }
  if disk.exists(dir + "/" + header) {
    return Ok(dir + "/" + header)
  }
  sdk := match mut commands.run("xcrun", ["--show-sdk-path"], "") {
    Ok(f) => trim(f.out),
    Err(_) => "",
  }
  for d in [sdk + "/usr/include", "/opt/homebrew/include", "/usr/include"] {
    if disk.exists(d + "/" + header) {
      return Ok(d + "/" + header)
    }
  }
  Err(f"`{header}`: not in the package, the SDK or /opt/homebrew/include")
}

fn c_binding_made(
  mut commands: Commands,
  mut disk: Disk,
  dir: String,
  entry: ForeignEntry,
) -> Result[(), String] {
  place := binding_dir(dir, entry.name)
  header := header_path(mut commands, disk, dir, entry.what)!
  header_text := disk.read(header) except e { return Err(f"[foreign] {entry.name}: {header}: {e}") }
  notes_path := dir + "/foreign/" + entry.name + ".strata"
  notes_bytes := disk.read_bytes(notes_path) !! []
  stamp := sha256_hex(
    generator_version() + "\n" + header + "\n" + header_text + "\n" + join(notes_bytes.map(b -> f"{b}"), ","),
  )
  if (disk.read(place + "/stamp") !! "") == stamp {
    return Ok(())
  }
  dump := match mut commands.run(
    "clang",
    ["-Xclang", "-ast-dump=json", "-Xclang", "-ast-dump-filter=" + entry.name, "-fsyntax-only", "-fparse-all-comments", header],
    "",
  ) {
    Ok(f) => if f.code == 0 {
      f.out
    } else {
      return Err(f"[foreign] {entry.name}: clang couldn't read {header}: {f.err}")
    },
    Err(e) => return Err(f"[foreign] {entry.name}: clang: {e}"),
  }
  macros := match mut commands.run("clang", ["-dM", "-E", header], "") {
    Ok(f) => f.out,
    Err(_) => "",
  }
  ds := declarations(dump)!
  prefix := function_prefix(ds, entry.name)
  reading := read_header(ds, macros, prefix, to_upper(entry.name) + "_")
  notes := if notes_bytes == [] {
    []
  } else {
    (binary.read(notes_bytes) except e { return Err(f"{notes_path}: {e}") }).decls
  }
  generated := parse_module(c_binding_text(reading, entry), "") except e {
    return Err(f"[foreign] {entry.name}: the generated binding doesn't parse: {e}")
  }
  decls := with_notes(generated, notes, entry.name)!
  capability := parse_module(capability_text(decls, prefix, type_name(entry.name)), "") except e {
    return Err(f"[foreign] {entry.name}: the generated capability doesn't parse: {e}")
  }
  all := decls + capability
  bytes := codebase.module_bytes([], "", all, [], all, false, Dict[String, Key] {})
  mut disk.make_dir(place) !! ()
  codebase.write_file(mut disk, place + "/main.strata", bytes)!
  manifest := f"# The binding of {header}, made by strata from the header (clang) and foreign/{entry.name}.strata: don't edit.\nname = \"{entry.name}\"\n\n[native]\nlibs = [\"{entry.link}\"]\n"
  mut disk.write(place + "/strata.toml", manifest) except e { return Err(f"{place}: {e}") }
  mut disk.write(place + "/skipped.txt", join(reading.skipped.map(s -> s.0 + ": " + s.1), "\n") + "\n") !! ()
  mut disk.write(place + "/stamp", stamp) except e { return Err(f"{place}: {e}") }
  Ok(())
}

/// The most common `word_` the functions' names start with (`sqlite3_`).
fn function_prefix(ds: List[JsonValue], fallback: String) -> String {
  mut counts := Dict[String, Int] {}
  for d in ds {
    if text_field(d, "kind") == "FunctionDecl" {
      name := text_field(d, "name")
      match index_of(name, "_") {
        Some(at) => {
          p := byte_slice(name, 0, at + 1)
          mut counts.insert(p, (get(counts, p) ?? 0) + 1)
        },
        None => (),
      }
    }
  }
  mut best := fallback + "_"
  mut most := 0
  for (p, n) in counts {
    if n > most {
      best = p
      most = n
    }
  }
  best
}

/// The binding's text before the notes: its handles, externs and constants.
fn c_binding_text(r: CReading, entry: ForeignEntry) -> String {
  mut out := [f"//! {entry.what}, read by clang ({len(r.functions)} functions, {len(r.constants)} constants; {len(r.skipped)} left out, listed in skipped.txt). Made by strata: what the header doesn't say goes in foreign/{entry.name}.strata."]
  for (c, s) in r.handles {
    mut out.push(f"/// A `{c} *` from {entry.what}.\npub extern c type {s}")
  }
  for f in r.functions {
    mut out.push(join(f.doc.map(l -> "/// " + l) + [f.text], "\n"))
  }
  out = out + r.constants
  join(out, "\n\n") + "\n"
}

/// The generated declarations with the notes': a note's `extern` replaces
/// the one of its symbol, which must cross the same C types; its other
/// definitions are added, but for imports of the binding itself.
fn with_notes(generated: List[Decl], notes: List[Decl], name: String) -> Result[List[Decl], String] {
  mut out := []
  for g in generated {
    match extern_of(g) {
      Some(gf) => match notes.find(n -> extern_name(n) == gf.name) {
        Some(n) => {
          nf := extern_of(n) ?? gf
          agree(gf, nf, name)!
          mut out.push(Decl { ..n, module: "", doc: if n.doc == [] { g.doc } else { n.doc } })
        },
        None => mut out.push(g),
      },
      None => mut out.push(g),
    }
  }
  for n in notes {
    added := match n.kind {
      UseDef(u) => u.path != name,
      ExternDef(_) => !generated.any(g -> extern_name(g) == extern_name(n)),
      _ => true,
    }
    if added {
      mut out.push(Decl { ..n, module: "" })
    }
  }
  Ok(out)
}

fn extern_of(d: Decl) -> Option[FnDecl] {
  match d.kind {
    ExternDef(x) => match x.item {
      ExternFn(f) => Some(f),
      _ => None,
    },
    _ => None,
  }
}

fn extern_name(d: Decl) -> String {
  match extern_of(d) {
    Some(f) => f.name,
    None => "",
  }
}

/// A note's extern crosses what the header declares: as many parameters,
/// each and the result of the same C shape (a number of the same type, or
/// a pointer: a `String`, a handle or an `Option` of one).
fn agree(generated: FnDecl, note: FnDecl, name: String) -> Result[(), String] {
  place := f"foreign/{name}.strata: `{note.name}`"
  if len(generated.params) != len(note.params) {
    return Err(f"{place} has {len(note.params)} parameters; the header's has {len(generated.params)}")
  }
  for i in 0..len(note.params) {
    g := generated.params[i]
    n := note.params[i]
    if c_shape(g.ty) != c_shape(n.ty) || g.mutable != n.mutable {
      return Err(f"{place}: parameter {i + 1} is `{type_text(n.ty)}`; the header's crosses as `{type_text(g.ty)}`")
    }
  }
  if c_shape(generated.ret) != c_shape(note.ret) {
    return Err(f"{place}: its result is `{type_text(note.ret)}`; the header's crosses as `{type_text(generated.ret)}`")
  }
  Ok(())
}

/// How a Strata type crosses in C: its number type, `pointer`, or `void`.
fn c_shape(t: TypeExpr) -> String {
  match t {
    UnitType => "void",
    Refined { base, .. } => c_shape(base),
    Named { name, .. } => if contains(["I8", "I16", "I32", "I64", "U8", "U16", "U32", "U64", "Float", "Bool"], name) {
      name
    } else {
      "pointer"
    },
    _ => "pointer",
  }
}

/// The library's capability: a method per extern, named without the
/// library's prefix (`sqlite3_open` is `open`), with the extern's doc.
fn capability_text(ds: List[Decl], prefix: String, name: String) -> String {
  mut methods := []
  for d in ds {
    match extern_of(d) {
      Some(f) => {
        short0 := if starts_with(f.name, prefix) {
          byte_slice(f.name, byte_len(prefix), byte_len(f.name))
        } else {
          f.name
        }
        short := if is_keyword(short0) { short0 + "_c" } else { short0 }
        params := f.params.map(p -> if p.mutable {
          f"mut {p.name}: {type_text(p.ty)}"
        } else {
          f"{p.name}: {type_text(p.ty)}"
        })
        args := f.params.map(p -> if p.mutable { "mut " + p.name } else { p.name })
        arrow := match f.ret {
          UnitType => "",
          t => " -> " + type_text(t),
        }
        doc := d.doc.map(l -> "  /// " + l)
        mut methods.push(join(doc + [f"  fn {short}({join(params, ", ")}){arrow} {{", f"    {f.name}({join(args, ", ")})", "  }"], "\n"))
      },
      None => (),
    }
  }
  f"/// The library: each of its functions, as a method.\npub capability {name} {{\n{join(methods, "\n\n")}\n}}\n"
}

// ---- Rust: the crate's public API from rustdoc's JSON, called through generated glue ----

/// A Rust function bound: its glue (a Rust `extern "C"` function), its
/// `extern c` declaration, and the Strata function calling it, with its doc.
type RustBound = { glue: String, declaration: String, wrapper: String }

/// How a Rust type crosses: its Strata type, its C type in the glue, and
/// how the glue converts it (`{}` is the value).
type RustCrossing = { strata: String, c: String, convert: String, wrapper: String = "", handle: Bool = false }

/// A struct with lifetimes, read as a record of the numbers its getters give
/// (`Match`: `start`, `end`, `len`).
type GetterRecord = { name: String, fields: List[(String, String, String)] }

fn rust_number(p: String) -> Option[(String, String)] {
  match p {
    "bool" => Some(("Bool", "bool")),
    "u8" => Some(("U8", "u8")),
    "u16" => Some(("U16", "u16")),
    "u32" => Some(("U32", "u32")),
    "u64" => Some(("U64", "u64")),
    "usize" => Some(("U64", "usize")),
    "i8" => Some(("I8", "i8")),
    "i16" => Some(("I16", "i16")),
    "i32" => Some(("I32", "i32")),
    "i64" => Some(("I64", "i64")),
    "isize" => Some(("I64", "isize")),
    "f64" => Some(("Float", "f64")),
    _ => None,
  }
}

fn path_name(t: JsonValue) -> String {
  match field(t, "resolved_path") {
    Some(p) => {
      full := text_field(p, "path")
      match split(full, "::").reversed() {
        [last, ..] => last,
        [] => full,
      }
    },
    None => "",
  }
}

fn type_args(t: JsonValue) -> List[JsonValue] {
  match field(t, "resolved_path") {
    Some(p) => match field(p, "args") {
      Some(a) => match field(a, "angle_bracketed") {
        Some(ab) => match field(ab, "args") {
          Some(Array(xs)) => xs.filter(x -> field(x, "type") != None).map(x -> field(x, "type") ?? x),
          _ => [],
        },
        None => [],
      },
      None => [],
    },
    None => [],
  }
}

fn is_str(t: JsonValue) -> Bool {
  match field(t, "borrowed_ref") {
    Some(r) => match field(r, "type") {
      Some(x) => text_field(x, "primitive") == "str",
      None => false,
    },
    None => path_name(t) == "String",
  }
}

/// A parameter: a number, a `&str` or `String`, or a reference to a handle.
fn rust_parameter(t: JsonValue, handles: Dict[String, String]) -> Result[RustCrossing, String] {
  if text_field(t, "primitive") != "" {
    return match rust_number(text_field(t, "primitive")) {
      Some((s, c)) => Ok(RustCrossing { strata: s, c, convert: "{}" }),
      None => Err(f"`{text_field(t, "primitive")}` doesn't cross"),
    }
  }
  if is_str(t) {
    return Ok(RustCrossing {
      strata: "String",
      c: "*const c_char",
      convert: if path_name(t) == "String" { "text_in({}).to_owned()" } else { "text_in({})" },
    })
  }
  target := match field(t, "borrowed_ref") {
    Some(r) => field(r, "type") ?? t,
    None => t,
  }
  mutable := match field(t, "borrowed_ref") {
    Some(r) => field(r, "is_mutable") == Some(Boolean(true)),
    None => false,
  }
  match get(handles, path_name(target)) {
    Some(rust) => Ok(if mutable {
      RustCrossing { strata: path_name(target) + "Handle", c: f"*mut {rust}", convert: "unsafe { &mut *{} }", wrapper: path_name(target), handle: true }
    } else {
      RustCrossing { strata: path_name(target) + "Handle", c: f"*const {rust}", convert: "unsafe { &*{} }", wrapper: path_name(target), handle: true }
    }),
    None => Err("a generic, a trait object, a closure or a type with lifetimes"),
  }
}

/// The receiver's Rust path when `t` is `&self`.
fn is_receiver(name: String, t: JsonValue) -> Bool {
  name == "self" && match field(t, "borrowed_ref") {
    Some(r) => match field(r, "is_mutable") {
      Some(Boolean(m)) => !m,
      _ => false,
    },
    None => false,
  }
}

/// A function of the crate (`owner` its type, `""` for none) as glue, its
/// extern and the Strata function over it.
fn rust_bound(
  crate_name: String,
  owner: String,
  owner_rust: String,
  name: String,
  sig: JsonValue,
  handles: Dict[String, String],
  records: Dict[String, GetterRecord],
  doc: List[String],
) -> Result[RustBound, String] {
  symbol := to_lower(f"foreign_{crate_name}_{if owner == "" { "" } else { owner + "_" }}{name}")
  inputs := match field(sig, "inputs") {
    Some(Array(xs)) => xs,
    _ => [],
  }
  mut glue_params := []
  mut extern_params := []
  mut wrapper_params := []
  mut call_args := []
  mut rust_args := []
  mut method := false
  for input in inputs {
    (pname0, t) := match input {
      Array([Text(n), t]) => (n, t),
      _ => return Err("an unreadable parameter"),
    }
    if is_receiver(pname0, t) && owner != "" {
      method = true
      mut glue_params.push(f"this: *const {owner_rust}")
      mut extern_params.push(f"this: {owner}Handle")
      mut call_args.push("self.handle")
      continue
    }
    if pname0 == "self" {
      return Err("takes `self` by value or `&mut self`")
    }
    pname := local_name(pname0)
    c := rust_parameter(t, handles)!
    mut glue_params.push(f"{pname}: {c.c}")
    mut extern_params.push(f"{pname}: {c.strata}")
    mut wrapper_params.push(f"{pname}: {if c.handle { c.wrapper } else { c.strata }}")
    mut call_args.push(if c.handle { pname + ".handle" } else { pname })
    mut rust_args.push(replace(c.convert, "{}", pname))
  }
  receiver := if method { "unsafe { &*this }." } else { "" }
  callee := if method {
    f"{receiver}{name}"
  } else if owner == "" {
    f"{crate_name}::{name}"
  } else {
    f"{owner_rust}::{name}"
  }
  call := f"{callee}({join(rust_args, ", ")})"
  output := field(sig, "output") ?? Null
  (glue_tail, glue_ret, body, extern_ret, prelude_lines, strata_call) := rust_result(output, call, handles, records, call_args, symbol)!
  glue := join(
    [
      "#[no_mangle]",
      f"pub extern \"C\" fn {symbol}({join(glue_params + glue_tail, ", ")}){glue_ret} {{",
      f"    guarded(\"{owner}{if owner == "" { "" } else { "::" }}{name}\", || {{ {body} }})",
      "}",
    ],
    "\n",
  )
  declaration := f"extern c fn {symbol}({join(extern_params + extern_tail_of(output, handles, records), ", ")}){extern_ret}"
  strata_name := if owner != "" && !method {
    local_name(owner) + "_" + name
  } else {
    name
  }
  self_param := if method { ["self"] } else { [] }
  wrapper_ret := wrapper_result(output, handles, records)
  wrapper := join(
    doc.map(l -> "  /// " + l)
      + [f"  fn {strata_name}({join(self_param + wrapper_params, ", ")}){wrapper_ret} {{"]
      + prelude_lines.map(l -> "    " + l)
      + [f"    {strata_call}", "  }"],
    "\n",
  )
  Ok(RustBound { glue, declaration, wrapper })
}

/// The glue's extra parameters, result type and body for a result, the
/// extern's result, and the Strata lines before the call and the call.
fn rust_result(
  output: JsonValue,
  call: String,
  handles: Dict[String, String],
  records: Dict[String, GetterRecord],
  args: List[String],
  symbol: String,
) -> Result[(List[String], String, String, String, List[String], String), String] {
  plain_call := f"{symbol}({join(args, ", ")})"
  if output == Null {
    return Ok(([], "", f"{call};", "", [], plain_call))
  }
  if text_field(output, "primitive") != "" {
    (s, c) := rust_number(text_field(output, "primitive")) or { return Err(f"a result `{text_field(output, "primitive")}`") }
    return Ok(([], f" -> {c}", call, f" -> {s}", [], plain_call))
  }
  if is_str(output) || path_name(output) == "Cow" {
    return Ok(([], " -> *const c_char", f"text_out(&{call})", " -> String", [], plain_call))
  }
  name := path_name(output)
  match get(handles, name) {
    Some(rust) => return Ok(([], f" -> *mut {rust}", f"boxed({call})", f" -> {name}Handle", [], f"{name} {{ handle: {plain_call} }}")),
    None => (),
  }
  args_of := type_args(output)
  if name == "Option" && len(args_of) == 1 {
    inner_type := first_of(args_of)
    match rust_number(text_field(inner_type, "primitive")) {
      Some((s, c)) => return Ok((
        [f"out_value: *mut {c}"],
        " -> bool",
        f"match {call} {{ Some(v) => {{ unsafe {{ *out_value = v }}; true }} None => false }}",
        " -> Bool",
        [f"mut out_value: {s} = 0"],
        f"if {symbol}({join(args + ["mut out_value"], ", ")}) {{ Some(out_value) }} else {{ None }}",
      )),
      None => (),
    }
    match get(records, path_name(inner_type)) {
      Some(r) => {
        outs := r.fields.map(f -> f"out_{f.0}: *mut {f.2}")
        sets := r.fields.map(f -> f"*out_{f.0} = m.{f.0}()").fold("", (a, b) -> a + b + "; ")
        return Ok((
          outs,
          " -> bool",
          f"match {call} {{ Some(m) => {{ unsafe {{ {sets}}} true }} None => false }}",
          " -> Bool",
          r.fields.map(f -> f"mut out_{f.0}: {f.1} = 0"),
          f"if {symbol}({join(args + r.fields.map(f -> "mut out_" + f.0), ", ")}) {{ Some({r.name} {{ {join(r.fields.map(f -> f.0 + ": out_" + f.0), ", ")} }}) }} else {{ None }}",
        ))
      },
      None => (),
    }
    return Err("an `Option` of a type that doesn't cross")
  }
  if name == "Result" && len(args_of) == 2 {
    ok := first_of(args_of)
    (c, s, convert) := match get(handles, path_name(ok)) {
      Some(rust) => (f"*mut {rust}", path_name(ok) + "Handle", "boxed(v)"),
      None => match rust_number(text_field(ok, "primitive")) {
        Some((s, c)) => (c, s, "v"),
        None => if is_str(ok) {
          ("*const c_char", "String", "text_out(&v)")
        } else {
          return Err("a `Result` of a type that doesn't cross")
        },
      },
    }
    return Ok((
      [f"out_value: *mut {c}", "out_message: *mut *const c_char"],
      " -> i32",
      f"match {call} {{ Ok(v) => {{ unsafe {{ *out_value = {convert} }}; 0 }} Err(e) => {{ message_out(e.to_string(), out_message); 1 }} }}",
      f" -> Result[{s}, ForeignError]",
      [],
      if contains(handles, path_name(ok)) {
        f"match {plain_call} {{\n      Ok(h) => Ok({path_name(ok)} {{ handle: h }}),\n      Err(e) => Err(e),\n    }}"
      } else {
        plain_call
      },
    ))
  }
  Err(f"a result `{name}`")
}

fn extern_tail_of(output: JsonValue, _handles: Dict[String, String], records: Dict[String, GetterRecord]) -> List[String] {
  if path_name(output) != "Option" {
    return []
  }
  inner_type := first_of(type_args(output))
  match rust_number(text_field(inner_type, "primitive")) {
    Some((s, _)) => [f"mut out_value: {s}"],
    None => match get(records, path_name(inner_type)) {
      Some(r) => r.fields.map(f -> f"mut out_{f.0}: {f.1}"),
      None => [],
    },
  }
}

fn wrapper_result(output: JsonValue, handles: Dict[String, String], _records: Dict[String, GetterRecord]) -> String {
  if output == Null {
    return ""
  }
  if text_field(output, "primitive") != "" {
    return " -> " + ((rust_number(text_field(output, "primitive")) ?? ("", "")).0)
  }
  if is_str(output) || path_name(output) == "Cow" {
    return " -> String"
  }
  name := path_name(output)
  if contains(handles, name) {
    return " -> " + name
  }
  args_of := type_args(output)
  if name == "Option" {
    inner_type := first_of(args_of)
    t := match rust_number(text_field(inner_type, "primitive")) {
      Some((s, _)) => s,
      None => path_name(inner_type),
    }
    return f" -> Option[{t}]"
  }
  ok := first_of(args_of)
  t := match rust_number(text_field(ok, "primitive")) {
    Some((s, _)) => s,
    None => if is_str(ok) { "String" } else { path_name(ok) },
  }
  f" -> Result[{t}, ForeignError]"
}

/// The first paragraph of a rustdoc comment.
fn rust_doc(item: JsonValue) -> List[String] {
  mut out := []
  for l in lines(text_field(item, "docs")) {
    if trim(l) == "" {
      if len(out) > 0 {
        break
      }
    } else {
      mut out.push(trim(l))
    }
  }
  out
}

/// What the reader made of a crate: the glue's functions, the binding's
/// text, and what it left out, each with why.
type RustReading = { glue: List[String], text: List[String], skipped: List[(String, String)] }

fn id_text(v: JsonValue) -> String {
  match v {
    Integer(n) => f"{n}",
    Text(s) => s,
    _ => "",
  }
}

/// The crate root's public items, by the name they have there: its own,
/// and those its `pub use`s bring in (globs followed three deep).
fn root_items(index: Dict[String, JsonValue], module_id: String, depth: Int) -> List[(String, JsonValue)] {
  module := get(index, module_id) or { return [] }
  items := match field(field(module, "inner") ?? Null, "module") {
    Some(m) => match field(m, "items") {
      Some(Array(xs)) => xs,
      _ => [],
    },
    None => [],
  }
  mut out := []
  for i in items {
    item := get(index, id_text(i)) or { continue }
    match field(field(item, "inner") ?? Null, "use") {
      Some(u) => {
        target := id_text(field(u, "id") ?? Null)
        glob := field(u, "is_glob") == Some(Boolean(true))
        if glob && depth < 3 {
          out = out + root_items(index, target, depth + 1)
        } else if !glob {
          match get(index, target) {
            Some(t) => mut out.push((text_field(u, "name"), t)),
            None => (),
          }
        }
      },
      None => mut out.push((text_field(item, "name"), item)),
    }
  }
  out
}

fn kind_of(item: JsonValue) -> String {
  match field(item, "inner") {
    Some(Object([(k, _), ..])) => k,
    _ => "",
  }
}

fn struct_part(item: JsonValue, key: String) -> Option[JsonValue] {
  field(field(field(item, "inner") ?? Null, "struct") ?? Null, key)
}

fn generic_names(item: JsonValue) -> List[String] {
  match field(struct_part(item, "generics") ?? Null, "params") {
    Some(Array(ps)) => ps.map(p -> text_field(p, "name")),
    _ => [],
  }
}

/// Each impl of a struct: its trait's name (`""` for its own methods) and
/// its items.
fn impls_of(index: Dict[String, JsonValue], item: JsonValue) -> List[(String, List[JsonValue])] {
  ids := match struct_part(item, "impls") {
    Some(Array(xs)) => xs,
    _ => [],
  }
  mut out := []
  for i in ids {
    imp := get(index, id_text(i)) or { continue }
    body := field(field(imp, "inner") ?? Null, "impl") ?? Null
    trait_name := match field(body, "trait") {
      Some(Null) => "",
      Some(t) => text_field(t, "path"),
      None => "",
    }
    items := match field(body, "items") {
      Some(Array(xs)) => xs.map(x -> get(index, id_text(x)) ?? Null).filter(x -> x != Null),
      _ => [],
    }
    mut out.push((trait_name, items))
  }
  out
}

fn signature(item: JsonValue) -> Option[JsonValue] {
  field(field(field(item, "inner") ?? Null, "function") ?? Null, "sig")
}

/// A crate's binding from rustdoc's JSON (`doc`): its handles, records,
/// methods and functions, with the Rust glue they are called through.
fn read_crate(doc: JsonValue, crate_name: String, library: String) -> RustReading {
  mut index := Dict[String, JsonValue] {}
  match field(doc, "index") {
    Some(Object(fs)) => {
      for (k, v) in fs {
        mut index.insert(k, v)
      }
    },
    _ => (),
  }
  items := root_items(index, id_text(field(doc, "root") ?? Null), 0)
  mut handles := Dict[String, String] {}
  mut records := Dict[String, GetterRecord] {}
  mut structs := []
  for (name, item) in items {
    if kind_of(item) != "struct" {
      continue
    }
    params := generic_names(item)
    if params == [] {
      mut handles.insert(name, f"{crate_name}::{name}")
      mut structs.push((name, item))
    } else if params.all(p -> starts_with(p, "'")) {
      mut fields := []
      for (t, fs) in impls_of(index, item) {
        if t == "" {
          for f in fs {
            match signature(f) {
              Some(sig) => match (field(sig, "inputs"), field(sig, "output")) {
                (Some(Array([_])), Some(o)) => match rust_number(text_field(o, "primitive")) {
                  Some((s, c)) => if text_field(o, "primitive") != "bool" {
                    mut fields.push((text_field(f, "name"), s, c))
                  },
                  None => (),
                },
                _ => (),
              },
              None => (),
            }
          }
        }
      }
      if fields != [] {
        mut records.insert(name, GetterRecord { name, fields })
      }
    }
  }
  mut glue := []
  mut text := []
  mut skipped := []
  mut capability := []
  for (name, r) in records {
    mut text.push(f"/// `{crate_name}::{name}`, read through its getters: a copy.\npub type {name} = {{ {join(r.fields.map(f -> f.0 + ": " + f.1), ", ")} }}")
  }
  for (name, item) in structs {
    rust := f"{crate_name}::{name}"
    drop_symbol := to_lower(f"foreign_{crate_name}_{name}_drop")
    mut glue.push(f"#[no_mangle]\npub extern \"C\" fn {drop_symbol}(this: *mut {rust}) {{\n    LIVE.fetch_sub(1, Ordering::Relaxed);\n    drop(unsafe {{ Box::from_raw(this) }});\n}}")
    impls := impls_of(index, item)
    send := impls.any(i -> i.0 == "Send")
    doc_lines := rust_doc(item).map(l -> "/// " + l)
    mut text.push(f"/// A `{rust}` the glue boxed.\npub extern c type {name}Handle")
    mut text.push(join(doc_lines + [f"pub type {name} = {{ handle: {name}Handle }}"], "\n"))
    mut text.push(f"extern c fn {drop_symbol}(this: {name}Handle)")
    mut text.push(f"/// Rust's `Drop`, run when the last holder lets go.\nimpl Release for {name}Handle {{\n  fn release(self) {{\n    {drop_symbol}(self)\n  }}\n}}")
    if !send {
      mut text.push(f"/// Not `Send` in Rust: a value stays in the task that made it.\nimpl Local for {name} {{\n}}")
    }
    mut methods := []
    for (t, fs) in impls {
      if t != "" {
        continue
      }
      for f in fs {
        fname := text_field(f, "name")
        sig := signature(f) or { continue }
        match rust_bound(crate_name, name, rust, fname, sig, handles, records, rust_doc(f)) {
          Ok(b) => {
            mut glue.push(b.glue)
            mut text.push(b.declaration)
            if contains(b.wrapper, "(self") {
              mut methods.push(b.wrapper)
            } else {
              mut capability.push(b.wrapper)
            }
          },
          Err(why) => mut skipped.push((f"{name}::{fname}", why)),
        }
      }
    }
    if methods != [] {
      mut text.push(f"impl {name} {{\n{join(methods, "\n\n")}\n}}")
    }
  }
  for (name, item) in items {
    if kind_of(item) == "function" {
      sig := signature(item) or { continue }
      match rust_bound(crate_name, "", "", name, sig, handles, records, rust_doc(item)) {
        Ok(b) => {
          mut glue.push(b.glue)
          mut text.push(b.declaration)
          mut capability.push(b.wrapper)
        },
        Err(why) => mut skipped.push((name, why)),
      }
    }
  }
  mut text.push(f"/// The crate's functions and constructors, as methods.\npub capability {library} {{\n{join(capability, "\n\n")}\n}}")
  RustReading { glue, text, skipped }
}

/// The glue crate's code before its functions.
fn glue_head(crate_name: String) -> String {
  join(
    [
      f"// Made by strata for the binding of `{crate_name}`: don't edit.",
      "#![allow(non_snake_case, unused_unsafe, clippy::all)]",
      "use std::cell::RefCell;",
      "use std::ffi::{c_char, CStr, CString};",
      "use std::sync::atomic::{AtomicI64, Ordering};",
      "",
      "static LIVE: AtomicI64 = AtomicI64::new(0);",
      "thread_local! {",
      "    static TEXT: RefCell<CString> = RefCell::new(CString::default());",
      "    static MESSAGE: RefCell<CString> = RefCell::new(CString::default());",
      "}",
      "",
      "fn text_in<'a>(p: *const c_char) -> &'a str {",
      "    unsafe { CStr::from_ptr(p) }.to_str().unwrap_or(\"\")",
      "}",
      "fn text_out(s: &str) -> *const c_char {",
      "    TEXT.with(|t| {",
      "        *t.borrow_mut() = CString::new(s.replace('\\0', \"\")).unwrap_or_default();",
      "        t.borrow().as_ptr()",
      "    })",
      "}",
      "fn message_out(s: String, out: *mut *const c_char) {",
      "    MESSAGE.with(|m| {",
      "        *m.borrow_mut() = CString::new(s.replace('\\0', \"\")).unwrap_or_default();",
      "        unsafe { *out = m.borrow().as_ptr() }",
      "    })",
      "}",
      "fn boxed<T>(v: T) -> *mut T {",
      "    LIVE.fetch_add(1, Ordering::Relaxed);",
      "    Box::into_raw(Box::new(v))",
      "}",
      "fn guarded<R>(name: &str, f: impl FnOnce() -> R) -> R {",
      "    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {",
      "        Ok(r) => r,",
      "        Err(_) => {",
      "            eprintln!(\"a Rust panic in {name}: the program ends\");",
      "            std::process::abort()",
      "        }",
      "    }",
      "}",
      "/// Handles made and not yet dropped.",
      "#[no_mangle]",
      f"pub extern \"C\" fn foreign_{crate_name}_live() -> i64 {{",
      "    LIVE.load(Ordering::Relaxed)",
      "}",
      "",
    ],
    "\n",
  )
}

/// A `[foreign]` crate: the glue crate built by cargo beside the binding,
/// rustdoc's JSON of the crate read for its API.
fn rust_binding_made(
  mut commands: Commands,
  mut disk: Disk,
  dir: String,
  entry: ForeignEntry,
) -> Result[(), String] {
  place := binding_dir(dir, entry.name)
  (crate_name, version) := match index_of(entry.what, "@") {
    Some(at) => (byte_slice(entry.what, 0, at), byte_slice(entry.what, at + 1, byte_len(entry.what))),
    None => (entry.what, "*"),
  }
  notes_path := dir + "/foreign/" + entry.name + ".strata"
  notes_bytes := disk.read_bytes(notes_path) !! []
  stamp := sha256_hex(generator_version() + "\nrust\n" + entry.what + "\n" + join(notes_bytes.map(b -> f"{b}"), ","))
  if (disk.read(place + "/stamp") !! "") == stamp {
    return Ok(())
  }
  glue_name := f"strata_foreign_{crate_name}"
  mut disk.make_dir(place + "/glue/src") !! ()
  mut disk.write(place + "/glue/Cargo.toml", f"[package]\nname = \"{glue_name}\"\nversion = \"0.1.0\"\nedition = \"2021\"\n\n[lib]\ncrate-type = [\"cdylib\"]\npath = \"src/lib.rs\"\n\n[dependencies]\n{crate_name} = \"{version}\"\n\n[profile.release]\npanic = \"unwind\"\n") except e { return Err(f"{place}: {e}") }
  if !disk.exists(place + "/glue/src/lib.rs") {
    mut disk.write(place + "/glue/src/lib.rs", "") except e { return Err(f"{place}: {e}") }
  }
  cargo_env := [("RUSTC_BOOTSTRAP", "1"), ("CARGO_TARGET_DIR", place + "/target")]
  documented := mut commands.run_with(
    "cargo",
    ["rustdoc", "--offline", "-p", crate_name, "--lib", "--", "-Z", "unstable-options", "--output-format", "json"],
    place + "/glue",
    RunOptions { env: cargo_env },
  ) except e { return Err(f"[foreign] {entry.name}: cargo: {e}") }
  if documented.code != 0 {
    return Err(f"[foreign] {entry.name}: rustdoc couldn't read `{crate_name}`: {documented.err}")
  }
  json := disk.read(f"{place}/target/doc/{replace(crate_name, "-", "_")}.json") except e { return Err(f"[foreign] {entry.name}: rustdoc's JSON: {e}") }
  doc := parse_json(json) except e { return Err(f"[foreign] {entry.name}: rustdoc's JSON: {e}") }
  library0 := type_name(entry.name)
  reading := read_crate(doc, crate_name, if reading_has_type(doc, library0) { library0 + "Library" } else { library0 })
  mut disk.write(place + "/glue/src/lib.rs", glue_head(crate_name) + join(reading.glue, "\n\n") + "\n") except e { return Err(f"{place}: {e}") }
  built := mut commands.run_with("cargo", ["build", "--release", "--offline", "--quiet"], place + "/glue", RunOptions { env: [("CARGO_TARGET_DIR", place + "/target")] }) except e { return Err(f"[foreign] {entry.name}: cargo: {e}") }
  if built.code != 0 {
    return Err(f"[foreign] {entry.name}: the glue doesn't build: {built.err}")
  }
  head := f"//! The crate `{entry.what}`, read from rustdoc's JSON and called through glue cargo builds ({len(reading.glue)} glue functions; {len(reading.skipped)} left out, listed in skipped.txt). Made by strata: what the crate doesn't say goes in foreign/{entry.name}.strata."
  text := join([head] + reading.text, "\n\n") + "\n"
  generated := parse_module(text, "") except e {
    mut disk.write(place + "/binding.st", text) !! ()
    return Err(f"[foreign] {entry.name}: the generated binding doesn't parse: {e} (in {place}/binding.st)")
  }
  notes := if notes_bytes == [] {
    []
  } else {
    (binary.read(notes_bytes) except e { return Err(f"{notes_path}: {e}") }).decls
  }
  all := with_notes(generated, notes, entry.name)!
  bytes := codebase.module_bytes([], "", all, [], all, false, Dict[String, Key] {})
  codebase.write_file(mut disk, place + "/main.strata", bytes)!
  manifest := f"# The binding of the crate `{entry.what}`, made by strata from rustdoc's JSON and foreign/{entry.name}.strata: don't edit.\nname = \"{entry.name}\"\n\n[native]\nlib_dirs = [\"target/release\"]\nlibs = [\"{glue_name}\"]\n"
  mut disk.write(place + "/strata.toml", manifest) except e { return Err(f"{place}: {e}") }
  mut disk.write(place + "/skipped.txt", join(reading.skipped.map(s -> s.0 + ": " + s.1), "\n") + "\n") !! ()
  mut disk.write(place + "/stamp", stamp) except e { return Err(f"{place}: {e}") }
  Ok(())
}

fn reading_has_type(doc: JsonValue, name: String) -> Bool {
  match field(doc, "index") {
    Some(Object(fs)) => fs.any(p -> text_field(p.1, "name") == name && kind_of(p.1) == "struct"),
    _ => false,
  }
}

fn first_of(xs: List[JsonValue]) -> JsonValue {
  match xs {
    [x, ..] => x,
    [] => Null,
  }
}

// ---- Python: the module's declarations read by Python itself, the interpreter embedded ----

fn json_strings(v: Option[JsonValue]) -> List[String] {
  match v {
    Some(Array(xs)) => xs.map(x -> match x {
      Text(s) => s,
      _ => "",
    }),
    _ => [],
  }
}

/// A Python name Strata can call a method by: lower case, digits and `_`.
fn python_callable_name(n: String) -> Bool {
  n != "" && chars(n).all(c -> contains("abcdefghijklmnopqrstuvwxyz0123456789_", c)) && !contains("0123456789", byte_slice(n, 0, 1))
}

/// A call's Strata parameters (each a `ToPython`) and arguments.
fn python_parameters(params: List[String]) -> (String, String, String) {
  names := params.map(p -> local_name(p))
  mut type_params := []
  mut typed := []
  mut i := 0
  for n in names {
    i = i + 1
    mut type_params.push(f"A{i}: ToPython")
    mut typed.push(f"{n}: A{i}")
  }
  generics := if type_params == [] { "" } else { "[" + join(type_params, ", ") + "]" }
  (generics, join(typed, ", "), "[" + join(names.map(n -> n + ".to_python()"), ", ") + "]")
}

/// The binding's text for a module's items read by `python_reader`.
fn python_binding_text(read: JsonValue, library: String, skipped: List[(String, String)]) -> (String, List[(String, String)]) {
  module := text_field(read, "module")
  items := match field(read, "items") {
    Some(Array(xs)) => xs,
    _ => [],
  }
  mut out := []
  mut methods := []
  mut taken := Set[String] {}
  mut left := skipped
  for item in items {
    name := text_field(item, "name")
    doc := json_strings(field(item, "doc")).map(l -> "/// " + l)
    params := json_strings(field(item, "params"))
    (generics, typed, args) := python_parameters(params)
    if text_field(item, "kind") == "function" {
      if !python_callable_name(name) || contains(taken, name) || is_keyword(name) {
        mut left.push((name, "not a name a Strata method can have"))
        continue
      }
      mut taken.insert(name)
      mut methods.push(join(doc.map(l -> "  " + l) + [
        f"  fn {name}{generics}({typed}) -> Result[PyObject, PythonError] {{",
        f"    imported(\"{module}\")!.call(\"{name}\", {args})",
        "  }",
      ], "\n"))
    } else {
      constructor := local_name(name)
      if contains(taken, constructor) || type_name(name) != name {
        mut left.push((name, "a class whose name isn't UpperCamel, or taken"))
        continue
      }
      mut taken.insert(constructor)
      mut out.push(join(doc + [f"pub type {name} = {{ object: PyObject }}"], "\n"))
      mut out.push(f"impl ToPython for {name} {{\n  fn to_python(self) -> PyObject {{\n    self.object\n  }}\n}}")
      mut own := []
      mut own_names := Set[String] {}
      for m in match field(item, "methods") {
        Some(Array(xs)) => xs,
        _ => [],
      } {
        mname := text_field(m, "name")
        if !python_callable_name(mname) || is_keyword(mname) || contains(own_names, mname) {
          mut left.push((f"{name}.{mname}", "not a name a Strata method can have"))
          continue
        }
        mut own_names.insert(mname)
        (mg, mt, ma) := python_parameters(json_strings(field(m, "params")))
        self_params := if mt == "" { "self" } else { "self, " + mt }
        mut own.push(join(json_strings(field(m, "doc")).map(l -> "  /// " + l) + [
          f"  fn {mname}{mg}({self_params}) -> Result[PyObject, PythonError] {{",
          f"    self.object.call(\"{mname}\", {ma})",
          "  }",
        ], "\n"))
      }
      for a in json_strings(field(item, "attributes")) {
        if !python_callable_name(a) || is_keyword(a) || contains(own_names, a) {
          continue
        }
        mut own_names.insert(a)
        mut own.push(f"  /// The attribute `{a}`, read: a property can run code and raise.\n  fn {a}(self) -> Result[PyObject, PythonError] {{\n    self.object.get(\"{a}\")\n  }}")
      }
      if own != [] {
        mut out.push(f"impl {name} {{\n{join(own, "\n\n")}\n}}")
      }
      mut methods.push(join(doc.map(l -> "  " + l) + [
        f"  fn {constructor}{generics}({typed}) -> Result[{name}, PythonError] {{",
        f"    object := imported(\"{module}\")!.call(\"{name}\", {args})!",
        f"    Ok({name} {{ object }})",
        "  }",
      ], "\n"))
    }
  }
  mut out.push(f"/// The module `{module}`: its functions and classes' constructors, as methods.\npub capability {library} {{\n{join(methods, "\n\n")}\n}}")
  (join(out, "\n\n"), left)
}

/// The embedded interpreter's package, `.strata/foreign/python`, for the
/// Python `python` names: its headers, library and `site-packages`.
fn python_package_made(mut commands: Commands, mut disk: Disk, dir: String, python: String) -> Result[(), String] {
  place := binding_dir(dir, "python")
  asked := mut commands.run(
    python,
    ["-I", "-c", "import sysconfig as s; print(s.get_paths()['include']); print(s.get_config_var('LIBDIR')); print(s.get_config_var('VERSION')); print(s.get_paths()['purelib'])"],
    "",
  ) except e { return Err(f"[foreign]: Python (`{python}`): {e}") }
  if asked.code != 0 {
    return Err(f"[foreign]: `{python}` couldn't say where its headers are: {asked.err}")
  }
  (include, libdir, version, site) := match lines(asked.out) {
    [a, b, c, d, ..] => (a, b, c, d),
    _ => return Err(f"[foreign]: `{python}` didn't say where its headers are"),
  }
  stamp := sha256_hex(generator_version() + "\npython\n" + python + "\n" + asked.out + python_glue() + python_prelude())
  if (disk.read(place + "/stamp") !! "") == stamp {
    return Ok(())
  }
  mut disk.make_dir(place + "/c") !! ()
  mut disk.write(place + "/c/python.c", f"#define STRATA_SITE_PACKAGES \"{site}\"\n" + python_glue()) except e { return Err(f"{place}: {e}") }
  decls := parse_module(python_prelude(), "") except e { return Err(f"the python package doesn't parse: {e}") }
  codebase.write_file(mut disk, place + "/main.strata", codebase.module_bytes([], "", decls, [], decls, false, Dict[String, Key] {}))!
  mut disk.write(place + "/strata.toml", f"# The embedded Python interpreter ({python}, Python {version}), made by strata: don't edit.\nname = \"python\"\n\n[native]\nsources = [\"c/python.c\"]\ninclude_dirs = [\"{include}\"]\nlib_dirs = [\"{libdir}\"]\nlibs = [\"python{version}\"]\n") except e { return Err(f"{place}: {e}") }
  mut disk.write(place + "/stamp", stamp) except e { return Err(f"{place}: {e}") }
  Ok(())
}

/// A `[foreign]` Python module: its declarations read by the package's
/// Python (`[python] executable`, else `python3`), called in the embedded
/// interpreter.
fn python_binding_made(mut commands: Commands, mut disk: Disk, dir: String, entry: ForeignEntry, python: String) -> Result[(), String] {
  python_package_made(mut commands, mut disk, dir, python)!
  place := binding_dir(dir, entry.name)
  notes_path := dir + "/foreign/" + entry.name + ".strata"
  notes_bytes := disk.read_bytes(notes_path) !! []
  read_out := mut commands.run(python, ["-I", "-c", python_reader(), entry.what], "") except e { return Err(f"[foreign] {entry.name}: {python}: {e}") }
  if read_out.code != 0 {
    return Err(f"[foreign] {entry.name}: Python couldn't import `{entry.what}`: {read_out.err}")
  }
  stamp := sha256_hex(generator_version() + "\npython\n" + read_out.out + join(notes_bytes.map(b -> f"{b}"), ","))
  if (disk.read(place + "/stamp") !! "") == stamp {
    return Ok(())
  }
  read := parse_json(read_out.out) except e { return Err(f"[foreign] {entry.name}: the reader's output: {e}") }
  (body, skipped) := python_binding_text(read, type_name(entry.name), [])
  text := f"//! The Python module `{entry.what}` ({text_field(read, "version")}), read by Python and called in the embedded interpreter ({len(skipped)} names left out, listed in skipped.txt). Made by strata: what the module doesn't say goes in foreign/{entry.name}.strata.\n\nfrom python use PyObject, PythonError, ToPython, imported\n\n" + body + "\n"
  generated := parse_module(text, "") except e {
    mut disk.make_dir(place) !! ()
    mut disk.write(place + "/binding.st", text) !! ()
    return Err(f"[foreign] {entry.name}: the generated binding doesn't parse: {e} (in {place}/binding.st)")
  }
  notes := if notes_bytes == [] {
    []
  } else {
    (binary.read(notes_bytes) except e { return Err(f"{notes_path}: {e}") }).decls
  }
  all := with_notes(generated, notes, entry.name)!
  mut disk.make_dir(place) !! ()
  codebase.write_file(mut disk, place + "/main.strata", codebase.module_bytes([], "", all, [], all, false, Dict[String, Key] {}))!
  mut disk.write(place + "/strata.toml", f"# The binding of the Python module `{entry.what}`, made by strata: don't edit.\nname = \"{entry.name}\"\n\n[deps]\npython = {{ path = \"../python\" }}\n") except e { return Err(f"{place}: {e}") }
  mut disk.write(place + "/skipped.txt", join(skipped.map(s -> s.0 + ": " + s.1), "\n") + "\n") !! ()
  mut disk.write(place + "/stamp", stamp) except e { return Err(f"{place}: {e}") }
  Ok(())
}

/// The program reading a Python module's declarations: its public functions and classes, their required parameters, first doc paragraphs and documented attributes, as JSON.
fn python_reader() -> String {
  join(
    [
      "import inspect, json, re, sys, importlib",
      "m = importlib.import_module(sys.argv[1])",
      "names = getattr(m, \"__all__\", None) or [n for n in dir(m) if not n.startswith(\"_\")]",
      "def para(doc):",
      "    out = []",
      "    for l in (doc or \"\").strip().splitlines():",
      "        if not l.strip():",
      "            if out: break",
      "            continue",
      "        out.append(l.strip())",
      "    return out",
      "def required(f):",
      "    try:",
      "        s = inspect.signature(f)",
      "    except (TypeError, ValueError):",
      "        n = getattr(f, \"nin\", None)",
      "        return [\"x%d\" % i for i in range(1, n + 1)] if isinstance(n, int) else None",
      "    out = []",
      "    for p in s.parameters.values():",
      "        if p.name == \"self\": continue",
      "        if p.kind in (p.VAR_POSITIONAL, p.VAR_KEYWORD): continue",
      "        if p.default is p.empty and p.kind != p.KEYWORD_ONLY: out.append(p.name)",
      "    return out",
      "def attributes(doc):",
      "    lines = (doc or \"\").splitlines(); out = []; on = False",
      "    for i, l in enumerate(lines):",
      "        if l.strip() == \"Attributes\" and i + 1 < len(lines) and set(lines[i + 1].strip()) == {\"-\"}:",
      "            on = True; continue",
      "        if on:",
      "            if l.strip() and set(l.strip()) == {\"-\"}: continue",
      "            if l.strip() and i + 1 < len(lines) and lines[i + 1].strip() and set(lines[i + 1].strip()) == {\"-\"}: break",
      "            g = re.match(r\"^\\s{0,4}(\\w+)\\s*:\", l)",
      "            if g: out.append(g.group(1))",
      "    return out",
      "items = []",
      "for n in names:",
      "    try: o = getattr(m, n)",
      "    except Exception: continue",
      "    if inspect.isclass(o):",
      "        ms = []",
      "        for k, f in inspect.getmembers(o):",
      "            if k.startswith(\"_\") or not callable(f) or inspect.isclass(f): continue",
      "            r = required(f)",
      "            if r is not None: ms.append({\"name\": k, \"params\": r, \"doc\": para(f.__doc__)})",
      "        items.append({\"kind\": \"class\", \"name\": n, \"params\": required(o) or [], \"doc\": para(o.__doc__), \"methods\": ms, \"attributes\": attributes(o.__doc__)})",
      "    elif callable(o):",
      "        r = required(o)",
      "        if r is not None: items.append({\"kind\": \"function\", \"name\": n, \"params\": r, \"doc\": para(o.__doc__)})",
      "print(json.dumps({\"module\": sys.argv[1], \"version\": str(getattr(importlib.import_module(sys.argv[1].split(\".\")[0]), \"__version__\", \"\")), \"items\": items}))",
    ],
    "\n",
  ) + "\n"
}

/// The C entries of the embedded interpreter.
fn python_glue() -> String {
  join(
    [
      "// Made by strata for a Python binding: the embedded interpreter's entries.",
      "// Each entry takes the GIL, so any thread may call; errors come back as",
      "// (status, message), the message this thread's until its next failure.",
      "#include <Python.h>",
      "#include <pthread.h>",
      "#include <stdatomic.h>",
      "#include <stdbool.h>",
      "#include <stdint.h>",
      "#include <stdio.h>",
      "#include <stdlib.h>",
      "#include <string.h>",
      "",
      "static pthread_once_t started = PTHREAD_ONCE_INIT;",
      "static _Thread_local char *kept;",
      "static atomic_long live;",
      "",
      "static void start(void) {",
      "  Py_InitializeEx(0);",
      "  PyObject *path = PySys_GetObject(\"path\");",
      "  PyObject *site = PyUnicode_FromString(STRATA_SITE_PACKAGES);",
      "  PyList_Insert(path, 0, site);",
      "  Py_DECREF(site);",
      "  PyEval_SaveThread();",
      "}",
      "",
      "#define ENTER pthread_once(&started, start); PyGILState_STATE gil = PyGILState_Ensure();",
      "#define LEAVE PyGILState_Release(gil);",
      "",
      "static int32_t failed(const char **message) {",
      "  PyObject *e = PyErr_GetRaisedException();",
      "  PyObject *s = e ? PyObject_Str(e) : NULL;",
      "  const char *text = s ? PyUnicode_AsUTF8(s) : NULL;",
      "  free(kept);",
      "  if (asprintf(&kept, \"%s: %s\", e ? Py_TYPE(e)->tp_name : \"Error\", text ? text : \"\") < 0) kept = NULL;",
      "  Py_XDECREF(s);",
      "  Py_XDECREF(e);",
      "  PyErr_Clear();",
      "  *message = kept ? kept : \"Error\";",
      "  return 1;",
      "}",
      "",
      "static int32_t made(PyObject *o, PyObject **value, const char **message) {",
      "  if (!o) return failed(message);",
      "  atomic_fetch_add(&live, 1);",
      "  *value = o;",
      "  return 0;",
      "}",
      "",
      "int64_t foreign_python_live(void) { return atomic_load(&live); }",
      "",
      "void foreign_python_release(PyObject *o) {",
      "  ENTER",
      "  atomic_fetch_sub(&live, 1);",
      "  Py_DECREF(o);",
      "  LEAVE",
      "}",
      "",
      "int32_t foreign_python_import(const char *name, PyObject **value, const char **message) {",
      "  ENTER",
      "  int32_t r = made(PyImport_ImportModule(name), value, message);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_get(PyObject *o, const char *name, PyObject **value, const char **message) {",
      "  ENTER",
      "  int32_t r = made(PyObject_GetAttrString(o, name), value, message);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_set(PyObject *o, const char *name, PyObject *v, const char **message) {",
      "  ENTER",
      "  int32_t r = PyObject_SetAttrString(o, name, v) == 0 ? 0 : failed(message);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "// `o.name(*arguments)`, the arguments a tuple (NULL: none).",
      "int32_t foreign_python_call_method(PyObject *o, const char *name, PyObject *arguments, PyObject **value, const char **message) {",
      "  ENTER",
      "  PyObject *f = PyObject_GetAttrString(o, name);",
      "  int32_t r;",
      "  if (!f) {",
      "    r = failed(message);",
      "  } else {",
      "    r = made(PyObject_Call(f, arguments ? arguments : PyTuple_New(0), NULL), value, message);",
      "    Py_DECREF(f);",
      "  }",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_call(PyObject *f, PyObject *arguments, PyObject **value, const char **message) {",
      "  ENTER",
      "  int32_t r = made(PyObject_Call(f, arguments, NULL), value, message);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "PyObject *foreign_python_tuple(int64_t n) {",
      "  ENTER",
      "  PyObject *t = PyTuple_New(n);",
      "  for (int64_t i = 0; i < n; i++) PyTuple_SET_ITEM(t, i, Py_NewRef(Py_None));",
      "  atomic_fetch_add(&live, 1);",
      "  LEAVE",
      "  return t;",
      "}",
      "",
      "void foreign_python_tuple_set(PyObject *t, int64_t i, PyObject *item) {",
      "  ENTER",
      "  if (i >= 0 && i < PyTuple_GET_SIZE(t)) {",
      "    PyObject *old = PyTuple_GET_ITEM(t, i);",
      "    PyTuple_SET_ITEM(t, i, Py_NewRef(item));",
      "    Py_DECREF(old);",
      "  }",
      "  LEAVE",
      "}",
      "",
      "PyObject *foreign_python_float(double x) {",
      "  ENTER",
      "  PyObject *o = PyFloat_FromDouble(x);",
      "  atomic_fetch_add(&live, 1);",
      "  LEAVE",
      "  return o;",
      "}",
      "",
      "PyObject *foreign_python_int(int64_t x) {",
      "  ENTER",
      "  PyObject *o = PyLong_FromLongLong(x);",
      "  atomic_fetch_add(&live, 1);",
      "  LEAVE",
      "  return o;",
      "}",
      "",
      "PyObject *foreign_python_text(const char *s) {",
      "  ENTER",
      "  PyObject *o = PyUnicode_FromString(s);",
      "  atomic_fetch_add(&live, 1);",
      "  LEAVE",
      "  return o;",
      "}",
      "",
      "// A list of `n` floats, copied.",
      "PyObject *foreign_python_floats(const double *xs, int64_t n) {",
      "  ENTER",
      "  PyObject *l = PyList_New(n);",
      "  for (int64_t i = 0; i < n; i++) PyList_SET_ITEM(l, i, PyFloat_FromDouble(xs[i]));",
      "  atomic_fetch_add(&live, 1);",
      "  LEAVE",
      "  return l;",
      "}",
      "",
      "// The object's numbers through the buffer protocol (a NumPy array of",
      "// float64, C order), copied into `out`, which holds `n`; the count.",
      "int32_t foreign_python_read_floats(PyObject *o, double *out, int64_t n, int64_t *value, const char **message) {",
      "  ENTER",
      "  Py_buffer view;",
      "  int32_t r = 0;",
      "  if (PyObject_GetBuffer(o, &view, PyBUF_C_CONTIGUOUS | PyBUF_FORMAT) != 0) {",
      "    r = failed(message);",
      "  } else {",
      "    if (!view.format || strcmp(view.format, \"d\") != 0) {",
      "      PyErr_SetString(PyExc_TypeError, \"not a buffer of float64\");",
      "      r = failed(message);",
      "    } else {",
      "      int64_t count = view.len / 8;",
      "      memcpy(out, view.buf, (size_t)(count < n ? count : n) * 8);",
      "      *value = count;",
      "    }",
      "    PyBuffer_Release(&view);",
      "  }",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_as_float(PyObject *o, double *value, const char **message) {",
      "  ENTER",
      "  double x = PyFloat_AsDouble(o);",
      "  int32_t r = (x == -1.0 && PyErr_Occurred()) ? failed(message) : (*value = x, 0);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_as_int(PyObject *o, int64_t *value, const char **message) {",
      "  ENTER",
      "  long long x = PyLong_AsLongLong(o);",
      "  int32_t r = (x == -1 && PyErr_Occurred()) ? failed(message) : (*value = x, 0);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "// str(o), copied by the caller at once.",
      "int32_t foreign_python_str(PyObject *o, const char **value, const char **message) {",
      "  ENTER",
      "  PyObject *s = PyObject_Str(o);",
      "  int32_t r;",
      "  if (!s) {",
      "    r = failed(message);",
      "  } else {",
      "    free(kept);",
      "    kept = strdup(PyUnicode_AsUTF8(s));",
      "    *value = kept;",
      "    Py_DECREF(s);",
      "    r = 0;",
      "  }",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_len(PyObject *o, int64_t *value, const char **message) {",
      "  ENTER",
      "  Py_ssize_t n = PyObject_Length(o);",
      "  int32_t r = n < 0 ? failed(message) : (*value = n, 0);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_item(PyObject *o, int64_t i, PyObject **value, const char **message) {",
      "  ENTER",
      "  PyObject *k = PyLong_FromLongLong(i);",
      "  int32_t r = made(PyObject_GetItem(o, k), value, message);",
      "  Py_DECREF(k);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "// a OP b: 0 +, 1 -, 2 *, 3 /, 4 %, 5 **, 6 @.",
      "int32_t foreign_python_binary(int32_t op, PyObject *a, PyObject *b, PyObject **value, const char **message) {",
      "  ENTER",
      "  PyObject *o = NULL;",
      "  switch (op) {",
      "    case 0: o = PyNumber_Add(a, b); break;",
      "    case 1: o = PyNumber_Subtract(a, b); break;",
      "    case 2: o = PyNumber_Multiply(a, b); break;",
      "    case 3: o = PyNumber_TrueDivide(a, b); break;",
      "    case 4: o = PyNumber_Remainder(a, b); break;",
      "    case 5: o = PyNumber_Power(a, b, Py_None); break;",
      "    case 6: o = PyNumber_MatrixMultiply(a, b); break;",
      "    default: PyErr_SetString(PyExc_ValueError, \"no such operator\");",
      "  }",
      "  int32_t r = made(o, value, message);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "int32_t foreign_python_negative(PyObject *a, PyObject **value, const char **message) {",
      "  ENTER",
      "  int32_t r = made(PyNumber_Negative(a), value, message);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "// a OP b compared, as Python's truth of the result: Py_LT 0 … Py_GE 5.",
      "int32_t foreign_python_compare(PyObject *a, PyObject *b, int32_t op, bool *value, const char **message) {",
      "  ENTER",
      "  int t = PyObject_RichCompareBool(a, b, op);",
      "  int32_t r = t < 0 ? failed(message) : (*value = t == 1, 0);",
      "  LEAVE",
      "  return r;",
      "}",
      "",
      "bool foreign_python_same(PyObject *a, PyObject *b) { return a == b; }",
      "",
      "// a OP b, for core's operator traits, which give no Result: an exception",
      "// raised ends the program with Python's message.",
      "PyObject *foreign_python_operated(int32_t op, PyObject *a, PyObject *b) {",
      "  PyObject *value = NULL;",
      "  const char *message = NULL;",
      "  if (op == 7 ? foreign_python_negative(a, &value, &message) : foreign_python_binary(op, a, b, &value, &message)) {",
      "    fprintf(stderr, \"a Python exception in an operator: %s\\n\", message);",
      "    exit(1);",
      "  }",
      "  return value;",
      "}",
    ],
    "\n",
  ) + "\n"
}

/// The `python` package every Python binding depends on.
fn python_prelude() -> String {
  join(
    [
      "//! The embedded Python interpreter, shared by every Python binding: objects as counted `PyObject` handles, reached by name. Made by strata: don't edit.",
      "",
      "/// A Python reference, given back when its last holder lets go.",
      "pub extern c type PyHandle",
      "",
      "/// A Python object. Any task may hold one: each call takes the",
      "/// interpreter's lock.",
      "pub type PyObject = { handle: PyHandle }",
      "",
      "/// Why a Python call failed: the exception's type and text",
      "/// (`ValueError: …`), as Python gave it.",
      "pub type PythonError = { message: String }",
      "",
      "extern c fn foreign_python_release(o: PyHandle)",
      "",
      "extern c fn foreign_python_live() -> I64",
      "",
      "extern c fn foreign_python_import(name: String) -> Result[PyHandle, ForeignError]",
      "",
      "extern c fn foreign_python_get(o: PyHandle, name: String) -> Result[PyHandle, ForeignError]",
      "",
      "extern c fn foreign_python_set(o: PyHandle, name: String, v: PyHandle) -> Result[(), ForeignError]",
      "",
      "extern c fn foreign_python_call_method(o: PyHandle, name: String, arguments: PyHandle) -> Result[PyHandle, ForeignError]",
      "",
      "extern c fn foreign_python_tuple(n: I64) -> PyHandle",
      "",
      "extern c fn foreign_python_tuple_set(t: PyHandle, i: I64, item: PyHandle)",
      "",
      "extern c fn foreign_python_float(x: Float) -> PyHandle",
      "",
      "extern c fn foreign_python_int(x: I64) -> PyHandle",
      "",
      "extern c fn foreign_python_text(s: String) -> PyHandle",
      "",
      "extern c fn foreign_python_floats(xs: Packed[Float], n: I64) -> PyHandle",
      "",
      "extern c fn foreign_python_read_floats(o: PyHandle, mut out: Packed[Float], n: I64) -> Result[I64, ForeignError]",
      "",
      "extern c fn foreign_python_as_float(o: PyHandle) -> Result[Float, ForeignError]",
      "",
      "extern c fn foreign_python_as_int(o: PyHandle) -> Result[I64, ForeignError]",
      "",
      "extern c fn foreign_python_str(o: PyHandle) -> Result[String, ForeignError]",
      "",
      "extern c fn foreign_python_len(o: PyHandle) -> Result[I64, ForeignError]",
      "",
      "extern c fn foreign_python_item(o: PyHandle, i: I64) -> Result[PyHandle, ForeignError]",
      "",
      "extern c fn foreign_python_binary(op: I32, a: PyHandle, b: PyHandle) -> Result[PyHandle, ForeignError]",
      "",
      "extern c fn foreign_python_compare(a: PyHandle, b: PyHandle, op: I32) -> Result[Bool, ForeignError]",
      "",
      "extern c fn foreign_python_same(a: PyHandle, b: PyHandle) -> Bool",
      "",
      "/// The reference given back to Python.",
      "impl Release for PyHandle {",
      "  fn release(self) {",
      "    foreign_python_release(self)",
      "  }",
      "}",
      "",
      "fn python_error[T](r: Result[T, ForeignError]) -> Result[T, PythonError] {",
      "  match r {",
      "    Ok(x) => Ok(x),",
      "    Err(e) => Err(PythonError { message: e.message }),",
      "  }",
      "}",
      "",
      "fn object(r: Result[PyHandle, ForeignError]) -> Result[PyObject, PythonError] {",
      "  match r {",
      "    Ok(handle) => Ok(PyObject { handle }),",
      "    Err(e) => Err(PythonError { message: e.message }),",
      "  }",
      "}",
      "",
      "/// A value Python can be given: converted, or the object itself.",
      "pub trait ToPython {",
      "  fn to_python(self) -> PyObject",
      "}",
      "",
      "impl ToPython for PyObject {",
      "  fn to_python(self) -> PyObject {",
      "    self",
      "  }",
      "}",
      "",
      "impl ToPython for Float {",
      "  fn to_python(self) -> PyObject {",
      "    PyObject { handle: foreign_python_float(self) }",
      "  }",
      "}",
      "",
      "impl ToPython for I64 {",
      "  fn to_python(self) -> PyObject {",
      "    PyObject { handle: foreign_python_int(self) }",
      "  }",
      "}",
      "",
      "impl ToPython for String {",
      "  fn to_python(self) -> PyObject {",
      "    PyObject { handle: foreign_python_text(self) }",
      "  }",
      "}",
      "",
      "/// A list of floats, copied into a Python list of `float`s (a function: an",
      "/// `impl ToPython for List[Float]` sees its elements wrong in compiled code).",
      "pub fn floats(xs: List[Float]) -> PyObject {",
      "  PyObject { handle: foreign_python_floats(to_packed(xs), len(xs).to_i64()) }",
      "}",
      "",
      "/// Rows of floats, as a Python tuple of lists.",
      "pub fn rows(xs: List[List[Float]]) -> PyObject {",
      "  t := foreign_python_tuple(len(xs).to_i64())",
      "  mut i := 0",
      "  for row in xs {",
      "    foreign_python_tuple_set(t, i.to_i64(), floats(row).handle)",
      "    i = i + 1",
      "  }",
      "  PyObject { handle: t }",
      "}",
      "",
      "/// The module `name`, imported (once: Python keeps it).",
      "pub fn imported(name: String) -> Result[PyObject, PythonError] {",
      "  object(foreign_python_import(name))",
      "}",
      "",
      "/// Arguments for a call, as a tuple.",
      "pub fn arguments(xs: List[PyObject]) -> PyObject {",
      "  t := foreign_python_tuple(len(xs).to_i64())",
      "  mut i := 0",
      "  for x in xs {",
      "    foreign_python_tuple_set(t, i.to_i64(), x.handle)",
      "    i = i + 1",
      "  }",
      "  PyObject { handle: t }",
      "}",
      "",
      "/// The embedded interpreter, as a capability: modules imported by name.",
      "pub capability Python {",
      "  /// `import name`.",
      "  fn import(name: String) -> Result[PyObject, PythonError] {",
      "    object(foreign_python_import(name))",
      "  }",
      "",
      "  /// Python objects made and not yet released.",
      "  fn live() -> I64 {",
      "    foreign_python_live()",
      "  }",
      "}",
      "",
      "impl PyObject {",
      "  /// The attribute `name` (a property's getter can raise).",
      "  fn get(self, name: String) -> Result[PyObject, PythonError] {",
      "    object(foreign_python_get(self.handle, name))",
      "  }",
      "",
      "  /// Sets the attribute `name`.",
      "  fn set(self, name: String, v: PyObject) -> Result[(), PythonError] {",
      "    python_error(foreign_python_set(self.handle, name, v.handle))",
      "  }",
      "",
      "  /// The method `name` called with `xs`.",
      "  fn call(self, name: String, xs: List[PyObject]) -> Result[PyObject, PythonError] {",
      "    object(foreign_python_call_method(self.handle, name, arguments(xs).handle))",
      "  }",
      "",
      "  /// The object as a `float`.",
      "  fn float(self) -> Result[Float, PythonError] {",
      "    python_error(foreign_python_as_float(self.handle))",
      "  }",
      "",
      "  /// The object as an `int` that fits 64 bits.",
      "  fn int(self) -> Result[I64, PythonError] {",
      "    python_error(foreign_python_as_int(self.handle))",
      "  }",
      "",
      "  /// `len(o)`.",
      "  fn size(self) -> Result[I64, PythonError] {",
      "    python_error(foreign_python_len(self.handle))",
      "  }",
      "",
      "  /// `o[i]`.",
      "  fn item(self, i: I64) -> Result[PyObject, PythonError] {",
      "    object(foreign_python_item(self.handle, i))",
      "  }",
      "",
      "  /// The object's float64 numbers (a NumPy array's, through the buffer",
      "  /// protocol), copied once.",
      "  fn floats(self) -> Result[List[Float], PythonError] {",
      "    n := python_error(foreign_python_len(self.handle))!",
      "    mut out := packed(n.to_int(), 0.0)",
      "    _ := python_error(foreign_python_read_floats(self.handle, mut out, n))!",
      "    Ok(to_list(out))",
      "  }",
      "",
      "  /// Whether `a` and `b` are the same Python object (`a is b`).",
      "  fn same(self, other: PyObject) -> Bool {",
      "    foreign_python_same(self.handle, other.handle)",
      "  }",
      "}",
      "",
      "extern c fn foreign_python_operated(op: I32, a: PyHandle, b: PyHandle) -> PyHandle",
      "",
      "fn operated(op: I32, a: PyObject, b: PyObject) -> PyObject {",
      "  PyObject { handle: foreign_python_operated(op, a.handle, b.handle) }",
      "}",
      "",
      "/// `__add__`: an exception raised ends the program, as core's `Add` gives no",
      "/// `Result` (the C side exits with Python's message).",
      "impl Add for PyObject {",
      "  fn add(self, other: PyObject) -> PyObject {",
      "    operated(0, self, other)",
      "  }",
      "}",
      "",
      "/// `__sub__`.",
      "impl Sub for PyObject {",
      "  fn sub(self, other: PyObject) -> PyObject {",
      "    operated(1, self, other)",
      "  }",
      "}",
      "",
      "/// `__mul__`.",
      "impl Mul for PyObject {",
      "  fn mul(self, other: PyObject) -> PyObject {",
      "    operated(2, self, other)",
      "  }",
      "}",
      "",
      "/// `__truediv__`.",
      "impl Div for PyObject {",
      "  fn div(self, other: PyObject) -> PyObject {",
      "    operated(3, self, other)",
      "  }",
      "}",
      "",
      "/// `__neg__`.",
      "impl Neg for PyObject {",
      "  fn neg(self) -> PyObject {",
      "    operated(7, self, self)",
      "  }",
      "}",
      "",
      "/// `__str__`.",
      "impl Display for PyObject {",
      "  fn to_string(self) -> String {",
      "    match foreign_python_str(self.handle) {",
      "      Ok(s) => s,",
      "      Err(e) => \"<\" + e.message + \">\",",
      "    }",
      "  }",
      "}",
    ],
    "\n",
  ) + "\n"
}
