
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
          f"  pub fn {mname}{mg}({self_params}) -> Result[PyObject, PythonError] {{",
          f"    self.object.call(\"{mname}\", {ma})",
          "  }",
        ], "\n"))
      }
      for a in json_strings(field(item, "attributes")) {
        if !python_callable_name(a) || is_keyword(a) || contains(own_names, a) {
          continue
        }
        mut own_names.insert(a)
        mut own.push(f"  /// The attribute `{a}`, read: a property can run code and raise.\n  pub fn {a}(self) -> Result[PyObject, PythonError] {{\n    self.object.get(\"{a}\")\n  }}")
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
