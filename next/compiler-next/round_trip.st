//! The round-trip laws of SPEC.md section 2.11, stated on the code: a stored package printed, lexed, parsed and elaborated again is the same package, and prints the same text.

use program.{Package, WrittenPackage, WrittenPackageModule, Problem}

use tree.{ModulePath}

use print_scope.{Settings}

use print.{print_module}

use lex.{lex}

use parse.{parse_module}

use elaborate.{elaborate_package}

/// The text of each module of a stored package, in order.
pub fn printed_texts(_package: Package, _dependencies: List[Package], _settings: Settings) -> List[String] {
  _package.modules.map(module -> print_module(module, _dependencies + [_package], _settings))
}

/// The folder a module's file sits in, as the written package `folders` has it.
fn folder_of(_folders: WrittenPackage, _path: ModulePath) -> List[String] {
  for module in _folders.modules {
    if module.path == _path {
      return module.folder
    }
  }
  []
}

/// A stored package's modules printed, then read by the lexer and the parser, each in the folder `folders` has it in: the written package, or the problem of the first module whose printed text is refused.
pub fn printed_and_parsed(_package: Package, _folders: WrittenPackage, _dependencies: List[Package], _settings: Settings) -> Result[WrittenPackage, List[Problem]] {
  mut modules: List[WrittenPackageModule] = []
  for module in _package.modules {
    text := print_module(module, _dependencies + [_package], _settings)
    tokens := lex(text) except error {
      return Err([Problem { module: module.path, position: error.position, message: error.message }])
    }
    written := parse_module(tokens) except error {
      return Err([Problem { module: module.path, position: error.position, message: error.message }])
    }
    mut modules.push(WrittenPackageModule { path: module.path, folder: folder_of(_folders, module.path), text, module: written })
  }
  Ok(WrittenPackage { name: _package.name, modules })
}

/// A stored package printed, read and elaborated again, against the same dependencies, its files in the folders of `folders`.
pub fn read_back(_package: Package, _folders: WrittenPackage, _dependencies: List[Package], _settings: Settings) -> Result[Package, List[Problem]] {
  written := printed_and_parsed(_package, _folders, _dependencies, _settings)!
  elaborate_package(written, _dependencies)
}

/// SPEC.md 1.11 `printed_text_lexes` and its step for the parser: the lexer and the parser accept what the printer writes for a stored package.
law printed_text_is_read(_written: WrittenPackage, _dependencies: List[Package], _stored: Package, _settings: Settings)
  requires elaborate_package(_written, _dependencies) == Ok(_stored) && !_settings.core
  holds printed_and_parsed(_stored, _written, _dependencies, _settings) is Ok(_)

/// SPEC.md 2.11 `stored_round_trip`: printing a stored package and reading the text back gives the same stored package, under every setting but `core`.
law stored_round_trip(_written: WrittenPackage, _dependencies: List[Package], _stored: Package, _settings: Settings)
  requires elaborate_package(_written, _dependencies) == Ok(_stored) && !_settings.core
  holds read_back(_stored, _written, _dependencies, _settings) == Ok(_stored)

/// SPEC.md 2.11 `printing_is_stable`: the package read back from the printed text prints the same text.
law printing_is_stable(_written: WrittenPackage, _dependencies: List[Package], _stored: Package, _again: Package, _settings: Settings)
  requires elaborate_package(_written, _dependencies) == Ok(_stored) && !_settings.core && read_back(_stored, _written, _dependencies, _settings) == Ok(_again)
  holds printed_texts(_again, _dependencies, _settings) == printed_texts(_stored, _dependencies, _settings)

/// `printing_is_stable` follows from `stored_round_trip`: the package read back is the stored one.
law stable_from_round_trip(_written: WrittenPackage, _stored: Package, _again: Package, _dependencies: List[Package], _settings: Settings)
  requires read_back(_stored, _written, _dependencies, _settings) == Ok(_stored) && read_back(_stored, _written, _dependencies, _settings) == Ok(_again)
  holds printed_texts(_again, _dependencies, _settings) == printed_texts(_stored, _dependencies, _settings)
