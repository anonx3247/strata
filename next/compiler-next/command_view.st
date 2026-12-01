//! `view` (SPEC.md 14.2): code printed as section 2.10 says. A module at
//! level 2 is the text `edit` reads back; level 1 is each definition's
//! interface, level 0 a map of names and kinds.

use std.io.Console
use std.fs.Files
use std.process.Process
use tree.{
  Module,
  Key,
  Definition,
  Function,
  Extern,
  TypeDefinition,
  Trait,
  Impl,
  Test,
  Conflict,
  Constant,
  Law,
  LawProof,
}
use program.{Package, PackageModule}
use print.{print_module, print_definition}
use print_scope.Settings
use renumber.{definition_place, placed_ids}
use loading.names_world
use command_edit.{json_text, dotted}
use command_line.{Options, load, failed, level_of, kinds_of, settings_of}

/// What a selector names: a package, one module of it, or one definition
/// of a module.
type Selected = { module: PackageModule, definition: Option[Definition] }

/// `next view FOLDER [SELECTOR]`: prints the package (the last of
/// `program`), a module, or a definition, at a level, the kinds asked for
/// alone. The exit code: 0, or 2 for a selector that names nothing.
pub fn run_view(
  program: List[Package],
  selector: Option[String],
  level: Option[Int],
  kinds: List[String],
  settings: Settings,
  json: Bool,
  cap console: Console,
) -> Int {
  mut own := Package { name: "", modules: [] }
  for package in program {
    own = package
  }
  world := names_world(program)
  match selector {
    None => {
      level_ := level or 0
      for member in own.modules {
        if !json && level_ == 0 {
          console.print(dotted(member.path))
        }
        show_module(
          program,
          member,
          level: level_,
          kinds,
          settings,
          json,
          indented: true,
          cap console,
        )
      }
      0
    },
    Some(selector_) => {
      for member in own.modules {
        if dotted(member.path) == selector_ {
          show_module(
            program,
            member,
            level: level or 2,
            kinds,
            settings,
            json,
            indented: false,
            cap console,
          )
          return 0
        }
      }
      mut found: List[Selected] = []
      for member in own.modules {
        prefix := dotted(member.path) + "."
        for definition in selected_in(
          member,
          world,
          selector: selector_,
          prefix,
        ) {
          mut found.push(Selected { module: member, definition: definition })
        }
      }
      if found.len() == 0 {
        console.print_error(
          f"next view: `{selector_}` names no module, definition, member or method of the package",
        )
        return 2
      }
      for selected in found {
        match selected.definition {
          Some(definition) => show_definition(
            program,
            member: selected.module,
            world,
            definition,
            level: level or 2,
            settings,
            json,
            indented: false,
            cap console,
          ),
          None => (),
        }
      }
      0
    },
  }
}

/// The definitions of a module a selector names: one by its name, alone or
/// after the module's path, or the one that holds a member, a field or a
/// method of that name (`Shape.Circle`, `Money.add`).
fn selected_in(
  member: PackageModule,
  world: Dict[Key, String],
  selector, prefix: String,
) -> List[Definition] {
  wanted := if selector.starts_with(prefix) {
    selector.slice(from: prefix.byte_len(), to: selector.byte_len())
  } else {
    selector
  }
  mut found: List[Definition] = []
  for definition in member.module.definitions {
    if definition_place(
      path: member.path,
      module: member.module,
      world,
      definition,
    )
      == wanted {
      mut found.push(definition)
    }
  }
  if found.len() > 0 {
    return found
  }
  only := Module { ...member.module, definitions: [] }
  for definition in member.module.definitions {
    alone := Module { ...only, definitions: [definition] }
    for placed in placed_ids(path: member.path, module: alone, world) {
      if placed.place == wanted {
        mut found.push(definition)
      }
    }
  }
  found
}

/// A definition's kind, as `--kind` names it.
pub fn kind_of(_definition: Definition) -> String {
  match _definition.form {
    Function { .. } => "fn",
    Extern { .. } => "extern",
    TypeDefinition { .. } => "type",
    Trait { .. } => "trait",
    Impl { .. } => "impl",
    Test { .. } => "test",
    Conflict { .. } => "conflict",
    Constant { .. } => "let",
    Law { .. } => "law",
  }
}

/// A definition with each body left out: a function's, a law's proof, the
/// bodies of a trait's and an impl's methods.
pub fn interface_of(_definition: Definition) -> Definition {
  form := match _definition.form {
    Function { type_parameters, parameters, result, contracts, .. } => Function {
      type_parameters,
      parameters,
      result,
      contracts,
      body: None,
    },
    Law { type_parameters, parameters, requires_: required, holds_: held, .. } => Law {
      type_parameters,
      parameters,
      requires_: required,
      holds_: held,
      proof: None,
    },
    Trait { type_parameters, supertraits, models, contracts, laws, methods } => Trait {
      type_parameters,
      supertraits,
      models,
      contracts,
      laws: interfaces_of(laws),
      methods: interfaces_of(methods),
    },
    Impl { type_parameters, trait_: implemented, target, models, laws, derived, methods } => {
      mut stated: List[LawProof] = []
      for proven in laws {
        mut stated.push(LawProof { law_: proven.law_, proof: None })
      }
      Impl {
        type_parameters,
        trait_: implemented,
        target,
        models,
        laws: stated,
        derived,
        methods: interfaces_of(methods),
      }
    },
    _ => _definition.form,
  }
  Definition { id: _definition.id, public: _definition.public, form }
}

fn interfaces_of(_definitions: List[Definition]) -> List[Definition] {
  mut all: List[Definition] = []
  for definition in _definitions {
    mut all.push(interface_of(definition))
  }
  all
}

/// Prints a module: at level 2 with no kind asked for, its whole text;
/// else each definition of the kinds asked for.
fn show_module(
  program: List[Package],
  member: PackageModule,
  level: Int,
  kinds: List[String],
  settings: Settings,
  json, indented: Bool,
  cap console: Console,
) {
  if level >= 2 && kinds.len() == 0 && !json {
    console.print(
      without_last_newline(print_module(module: member, program, settings)),
    )
    return
  }
  world := names_world(program)
  mut first := true
  for definition in member.module.definitions {
    if kinds.len() == 0 || kinds.contains(kind_of(definition)) {
      if !first && level >= 1 && !json {
        console.print("")
      }
      show_definition(
        program,
        member,
        world,
        definition,
        level,
        settings,
        json,
        indented,
        cap console,
      )
      first = false
    }
  }
}

/// Prints one definition at a level; as one JSON object with `--json`.
fn show_definition(
  program: List[Package],
  member: PackageModule,
  world: Dict[Key, String],
  definition: Definition,
  level: Int,
  settings: Settings,
  json, indented: Bool,
  cap console: Console,
) {
  name := definition_place(
    path: member.path,
    module: member.module,
    world,
    definition,
  )
  kind := kind_of(definition)
  text := if level <= 0 {
    ""
  } else if level == 1 {
    match definition.form {
      Test { .. } => "test " + name,
      _ => print_definition(
        module: member,
        program,
        settings,
        definition: interface_of(definition),
      ),
    }
  } else {
    print_definition(module: member, program, settings, definition)
  }
  if json {
    mut fields := "{\"module\": "
      + json_text(dotted(member.path))
      + ", \"name\": "
      + json_text(name)
      + ", \"kind\": "
      + json_text(kind)
      + ", \"public\": "
      + if definition.public {
        "true"
      } else {
        "false"
      }
    if level >= 1 {
      fields += ", \"text\": " + json_text(without_last_newline(text))
    }
    console.print(fields + "}")
  } else if level <= 0 {
    line := if kind == "impl" {
      name
    } else {
      kind + " " + name
    }
    console.print(if indented {
      "  " + line
    } else {
      line
    })
  } else {
    console.print(without_last_newline(text))
  }
}

/// A text without the newline it ends with.
fn without_last_newline(_text: String) -> String {
  if _text.ends_with("\n") {
    _text.slice(from: 0, to: _text.byte_len() - 1)
  } else {
    _text
  }
}

/// `next view FOLDER [SELECTOR] [-l LEVEL] [-k KINDS] [--json]` and the
/// reader's settings as flags.
pub fn command(
  options: Options,
  cap console: Console,
  cap disk: Files,
  cap process: Process,
) -> Int {
  loaded := load(options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  run_view(
    program: loaded.packages,
    selector: options.extras.get(0),
    level: level_of(options),
    kinds: kinds_of(options),
    settings: settings_of(options),
    json: options.flags.contains("--json"),
    cap console,
  )
}
