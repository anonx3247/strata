//! The round-trip laws of SPEC.md section 2.11, run over the interim core and the samples that elaborate: printing a stored module and reading the text back gives the same stored module, and prints the same text.

use core.interim.{print_line}

use tree.{Module, Definition}

use program.{Package, PackageModule}

use walk.{Node, DefinitionNode}

use elaborate_tests.{Source, sources_in, elaborate_sources}

use print_scope.{Settings, default_settings, nodes_in_order}

use print.{print_module}

/// What the laws find wrong for each text of a folder, each a package of
/// one module read against the interim core. With `only_read`, a text
/// that does not elaborate is passed over.
fn folder_failures(
  _folder: String,
  _only_read: Bool,
) -> List[String] {
  folder_failures_under(_folder, _only_read, default_settings())
}

/// The same under a reader's settings.
fn folder_failures_under(
  _folder: String,
  _only_read: Bool,
  _settings: Settings,
) -> List[String] {
  mut failures: List[String] = []
  match stored_core() {
    Some(core) => {
      for source in sources_in(_folder) {
        for line in round_trip_failures("samples", [source], [core], _settings) {
          if !(_only_read && contains(line, "does not elaborate")) {
            mut failures.push(line)
          }
        }
      }
    },
    None => mut failures.push("core does not elaborate"),
  }
  failures
}

/// The stored interim core.
fn stored_core() -> Option[Package] {
  match elaborate_sources("core", sources_in("../core"), []) {
    Ok(core) => Some(core),
    Err(_) => None,
  }
}

/// What the laws find wrong for a package's texts, one line each; empty
/// when both hold for every module. `stored_round_trip`: the printed text of
/// each stored module elaborates to the same module (ids are drawn in the
/// order of the text, which printing keeps). `printing_is_stable`: that
/// module prints the same text.
pub fn round_trip_failures(
  _name: String,
  _sources: List[Source],
  _dependencies: List[Package],
  _settings: Settings,
) -> List[String] {
  stored := elaborate_sources(_name, _sources, _dependencies) except lines {
    return [f"{_name} does not elaborate: {get(lines, 0) or ""}"]
  }
  mut texts: List[Source] = []
  for module in stored.modules {
    mut texts.push(
      Source {
        path: module.path.path,
        text: print_module(module, _dependencies + [stored], _settings),
      },
    )
  }
  again := elaborate_sources(_name, texts, _dependencies) except lines {
    mut refused: List[String] = []
    for line in take(lines, 12) {
      mut refused.push(f"{_name}: the printed text is refused: {line}")
    }
    for line in take(lines, 3) {
      refused += context_of(texts, line)
    }
    return refused
  }
  mut failures: List[String] = []
  for module in stored.modules {
    title := _name + "." + join(module.path.path, ".")
    match module_at(again, module) {
      Some(read_back) => {
        if read_back.module != module.module {
          mut failures.push(
            f"{title}: stored_round_trip fails: {first_difference(module.module, read_back.module)}",
          )
        }
        first := print_module(module, _dependencies + [stored], _settings)
        second := print_module(read_back, _dependencies + [again], _settings)
        if first != second {
          mut failures.push(
            f"{title}: printing_is_stable fails: {first_line_difference(first, second)}",
          )
        }
      },
      None => mut failures.push(f"{title}: missing after reading back"),
    }
  }
  failures
}

/// The printed line a problem's `module:line:column: message` names.
fn context_of(_texts: List[Source], _problem: String) -> List[String] {
  parts := split(_problem, ":")
  module := get(parts, 0) or ""
  line := parse_int(get(parts, 1) or "") or 0
  for source in _texts {
    if join(source.path, ".") == module {
      lines := split(source.text, "\n")
      return [f"    {line}| {get(lines, line - 1) or ""}"]
    }
  }
  []
}

/// The module of a package at another module's path.
fn module_at(_package: Package, _wanted: PackageModule) -> Option[PackageModule] {
  for module in _package.modules {
    if module.path == _wanted.path {
      return module
    }
  }
  None
}

/// Where two modules first differ.
fn first_difference(_first: Module, _second: Module) -> String {
  if _first.doc != _second.doc {
    return "the module docs differ"
  }
  if _first.imports != _second.imports {
    return f"the imports differ: {clipped(debug(_first.imports))} / {clipped(debug(_second.imports))}"
  }
  if len(_first.definitions) != len(_second.definitions) {
    return f"{len(_first.definitions)} definitions became {len(_second.definitions)}"
  }
  mut index := 0
  for definition in _first.definitions {
    match get(_second.definitions, index) {
      Some(other) => if definition != other {
        name := get(_first.names, definition.id) or "an impl"
        return f"in `{name}` (definition {index}): {first_node_difference(definition, other)}"
      },
      None => (),
    }
    index += 1
  }
  if _first.names != _second.names {
    return f"the names differ: {clipped(debug(_first.names))} / {clipped(debug(_second.names))}"
  }
  if _first.local_names != _second.local_names {
    return f"the local names differ: {clipped(debug(_first.local_names))} / {clipped(debug(_second.local_names))}"
  }
  if _first.docs != _second.docs {
    return f"the docs differ: {clipped(debug(_first.docs))} / {clipped(debug(_second.docs))}"
  }
  if _first.comments != _second.comments {
    return f"the comments differ: {clipped(debug(_first.comments))} / {clipped(debug(_second.comments))}"
  }
  "no difference found"
}

/// A text's first 600 bytes.
fn clipped(_text: String) -> String {
  if byte_len(_text) <= 900 {
    _text
  } else {
    slice(_text, 0, 900) + "…"
  }
}

/// The first node, in the order of the indices, where two definitions
/// differ.
fn first_node_difference(_first: Definition, _second: Definition) -> String {
  ours := nodes_in_order(_first)
  theirs := nodes_in_order(_second)
  mut index := 0
  for node in ours {
    match get(theirs, index) {
      Some(other) => if node != other && !is_definition(node) {
        return f"node {index} of {len(ours)} / {len(theirs)}: {clipped(debug(node))} / {clipped(debug(other))}"
      },
      None => return f"node {index} is missing after reading back: {clipped(debug(node))}",
    }
    index += 1
  }
  f"{len(ours)} nodes became {len(theirs)}"
}

fn is_definition(_node: Node) -> Bool {
  match _node {
    DefinitionNode(_) => true,
    _ => false,
  }
}

/// The first line two texts differ at.
fn first_line_difference(_first: String, _second: String) -> String {
  ours := split(_first, "\n")
  theirs := split(_second, "\n")
  mut index := 0
  for line in ours {
    other := get(theirs, index) or "(no line)"
    if line != other {
      return f"line {index + 1}: `{line}` / `{other}`"
    }
    index += 1
  }
  f"{len(ours)} lines became {len(theirs)}"
}

/// the round-trip laws hold for the interim core
test the_round_trip_laws_hold_for_the_interim_core {
  failures := round_trip_failures(
    "core",
    sources_in("../core"),
    [],
    default_settings(),
  )
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the round-trip laws hold for the accepted samples
test the_round_trip_laws_hold_for_the_accepted_samples {
  failures := folder_failures("../elaborate_samples/accepted", false)
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the round-trip laws hold for the printer's samples
test the_round_trip_laws_hold_for_the_printers_samples {
  failures := folder_failures("../examples/print", false)
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the round-trip laws hold for the spec's samples that elaborate
test the_round_trip_laws_hold_for_the_specs_samples_that_elaborate {
  failures := folder_failures("../examples", true)
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the round-trip laws hold under the short notations, raw strings and a narrow line
test the_round_trip_laws_hold_under_the_short_notations_raw_strings_and_a_narrow_line {
  settings := Settings {
    ...default_settings(),
    short_option: true,
    short_list: true,
    short_result: true,
    raw_strings: true,
    indentation: 4,
    width: 40,
  }
  mut failures := round_trip_failures(
    "core",
    sources_in("../core"),
    [],
    settings,
  )
  failures += folder_failures_under("../examples/print", false, settings)
  failures += folder_failures_under(
    "../elaborate_samples/accepted",
    false,
    settings,
  )
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}

/// the round-trip laws hold with every type written
test the_round_trip_laws_hold_with_every_type_written {
  settings := Settings { ...default_settings(), types: true }
  mut failures := folder_failures_under("../examples/print", false, settings)
  failures += folder_failures_under(
    "../elaborate_samples/accepted",
    false,
    settings,
  )
  for line in failures {
    print_line(line)
  }
  assert len(failures) == 0
}
