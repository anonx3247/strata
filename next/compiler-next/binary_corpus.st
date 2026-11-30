//! The laws of SPEC.md section 4.11 over elaborated modules: the interim
//! core (`next/core`) and the accepted samples of `next/elaborate_samples`.

use core.interim.{print_line}

use tree.{Key, ModulePath, Module, Id}

use program.{Package, PackageModule}

use elaborate_tests.{stored_core, sources_in, elaborate_sources}

use file_layout.{
  StoredModule,
  Check,
  ReferenceName,
  EncodeError,
  id_table,
  references,
}

use hashes.{stamp_of, module_hashes}

use encode.{encode_module}

use decode.{decode_file, read_header, stored_hashes}

/// What stops a module from being written and read back the same; empty
/// when nothing does.
pub fn round_trip_failure(
  _packages: List[Package],
  _member: PackageModule,
) -> String {
  match stored_module(_packages, _member) {
    Err(problem) => problem.message,
    Ok(stored) => match encode_module(stored) {
      Err(problem) => problem.message,
      Ok(bytes) => match decode_file(bytes, _member.path) {
        Err(problem) => f"byte {problem.position}: {problem.message}",
        Ok(read) => if read != stored {
          "the module read is not the module written"
        } else if stored_hashes(bytes, _member.path) != module_hashes(_member.path, _member.module.definitions) {
          "the entries do not hold the definitions' hashes"
        } else {
          match read_header(bytes) {
            Ok(header) => if len(header.entries) == len(_member.module.definitions) {
              ""
            } else {
              "the header's entries are not one per definition"
            },
            Err(problem) => f"header, byte {problem.position}: {problem.message}",
          }
        },
      },
    },
  }
}

/// A package's module as its file holds it: the names of the other
/// modules' keys read from the packages, and for each definition a check
/// with no dependency. `elaborate` also names, in the module's own table,
/// ids that no node of the module declares (the name hashes of structural
/// fields and parameters); a file names an id only where it is declared or
/// referred to, so those names go to the keys that refer to them.
pub fn stored_module(
  _packages: List[Package],
  _member: PackageModule,
) -> Result[StoredModule, EncodeError] {
  table := id_table(_member.module.definitions)
  mut declared_names: Dict[Id, String] = Dict {}
  for (id, name) in items(_member.module.names) {
    if table.positions.contains(id) {
      mut declared_names.insert(id, name)
    }
  }
  module := Module { ..._member.module, names: declared_names }
  used := references(_member.path, module, [], table.positions)!
  mut names: List[ReferenceName] = []
  for key in used.keys {
    mut names.push(
      ReferenceName {
        key,
        name: name_of(_packages, _member.module.names, key),
      },
    )
  }
  mut checks: List[Check] = []
  for _ in module.definitions {
    mut checks.push(Check { dependencies: [], stamp: stamp_of([]) })
  }
  StoredModule {
    path: _member.path,
    module,
    references: names,
    checks,
  }
}

/// The name a key's module gives its id among these packages, else the
/// name `names` has for the id; a name made from the id when none does.
fn name_of(
  _packages: List[Package],
  _names: Dict[Id, String],
  _key: Key,
) -> String {
  for package in _packages {
    for member in package.modules {
      if member.path == _key.module {
        match member.module.names.get(_key.id) {
          Some(name) => return name,
          None => (),
        }
      }
    }
  }
  _names.get(_key.id) or f"id_{_key.id}"
}

/// The module's path as text.
fn path_text(_path: ModulePath) -> String {
  mut text := _path.package
  for part in _path.path {
    text += "." + part
  }
  text
}

/// core's modules are written and read back the same
test cores_modules_are_written_and_read_back_the_same {
  match stored_core() {
    Err(_) => {
      assert false
    },
    Ok(core) => {
      assert len(core.modules) >= 6
      for member in core.modules {
        failure := round_trip_failure([core], member)
        if failure != "" {
          print_line(f"{path_text(member.path)}: {failure}")
        }
        assert failure == ""
      }
    },
  }
}

/// the accepted samples are written and read back the same
test the_accepted_samples_are_written_and_read_back_the_same {
  match stored_core() {
    Err(_) => {
      assert false
    },
    Ok(core) => {
      mut seen := 0
      for source in sources_in("../elaborate_samples/accepted") {
        match elaborate_sources("sample", [source], [core]) {
          Ok(stored) => {
            for member in stored.modules {
              failure := round_trip_failure([core, stored], member)
              if failure != "" {
                print_line(f"{path_text(member.path)}: {failure}")
              }
              assert failure == ""
              seen += 1
            }
          },
          Err(_) => (),
        }
      }
      assert seen >= 5
    },
  }
}

/// the examples that elaborate are written and read back the same
test the_examples_that_elaborate_are_written_and_read_back_the_same {
  match stored_core() {
    Err(_) => {
      assert false
    },
    Ok(core) => {
      mut seen := 0
      mut sources := 0
      for source in sources_in("../examples") {
        sources += 1
        match elaborate_sources("example", [source], [core]) {
          Ok(stored) => {
            for member in stored.modules {
              failure := round_trip_failure([core, stored], member)
              if failure != "" {
                print_line(f"{path_text(member.path)}: {failure}")
              }
              assert failure == ""
              seen += 1
            }
          },
          Err(_) => (),
        }
      }
      assert sources >= 12
      assert seen <= sources
    },
  }
}
