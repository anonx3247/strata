//! The round-trip laws of SPEC.md section 2.11, stated on the code: a stored package printed, lexed, parsed and elaborated again is the same package, and prints the same text.

use program.{Package, WrittenPackage, WrittenPackageModule, Problem}
use tree.ModulePath
use print_scope.Settings
use print.print_module
use lex.lex
use parse.parse_module
use elaborate.elaborate_package

/// The text of each module of a stored package, in order.
pub fn printed_texts(
  package: Package,
  dependencies: List[Package],
  settings: Settings,
) -> List[String] {
  [print_module(
    module,
    program: dependencies + [package],
    settings,
  ) for module in package.modules]
}

/// The folder a module's file sits in, as the written package `folders` has it.
fn folder_of(folders: WrittenPackage, path: ModulePath) -> List[String] {
  for module in folders.modules {
    if module.path == path {
      return module.folder
    }
  }
  []
}

/// A stored package's modules printed, then read by the lexer and the parser, each in the folder `folders` has it in: the written package, or the problem of the first module whose printed text is refused.
pub fn printed_and_parsed(
  package: Package,
  folders: WrittenPackage,
  dependencies: List[Package],
  settings: Settings,
) -> Result[WrittenPackage, List[Problem]] {
  mut modules: List[WrittenPackageModule] = []
  for module in package.modules {
    text := print_module(module, program: dependencies + [package], settings)
    tokens := lex(text) except error {
      return Err(
        [
          Problem {
            module: module.path,
            position: error.position,
            message: error.message,
          },
        ],
      )
    }
    written := parse_module(tokens) except error {
      return Err(
        [
          Problem {
            module: module.path,
            position: error.position,
            message: error.message,
          },
        ],
      )
    }
    mut modules.push(
      WrittenPackageModule {
        path: module.path,
        folder: folder_of(folders, path: module.path),
        text,
        module: written,
      },
    )
  }
  WrittenPackage { name: package.name, modules }
}

/// A stored package printed, read and elaborated again, against the same dependencies, its files in the folders of `folders`.
pub fn read_back(
  package: Package,
  folders: WrittenPackage,
  dependencies: List[Package],
  settings: Settings,
) -> Result[Package, List[Problem]] {
  written := printed_and_parsed(package, folders, dependencies, settings)!
  elaborate_package(written, dependencies)
}

/// SPEC.md 1.11 `printed_text_lexes` and its step for the parser: the lexer and the parser accept what the printer writes for a stored package.
law printed_text_is_read(
  written: WrittenPackage,
  dependencies: List[Package],
  stored: Package,
  settings: Settings,
)
  requires elaborate_package(written, dependencies) == Ok(stored)
    && !settings.core
  holds printed_and_parsed(
    package: stored,
    folders: written,
    dependencies,
    settings,
  ) is Ok(_)

/// SPEC.md 2.11 `stored_round_trip`: printing a stored package and reading the text back gives the same stored package, under every setting but `core`.
law stored_round_trip(
  written: WrittenPackage,
  dependencies: List[Package],
  stored: Package,
  settings: Settings,
)
  requires elaborate_package(written, dependencies) == Ok(stored)
    && !settings.core
  holds read_back(package: stored, folders: written, dependencies, settings)
    == Ok(stored)

/// SPEC.md 2.11 `printing_is_stable`: the package read back from the printed text prints the same text.
law printing_is_stable(
  written: WrittenPackage,
  dependencies: List[Package],
  stored, again: Package,
  settings: Settings,
)
  requires elaborate_package(written, dependencies) == Ok(stored)
    && !settings.core
    && read_back(package: stored, folders: written, dependencies, settings)
      == Ok(again)
  holds printed_texts(package: again, dependencies, settings)
    == printed_texts(package: stored, dependencies, settings)

/// `printing_is_stable` follows from `stored_round_trip`: the package read back is the stored one.
law stable_from_round_trip(
  written: WrittenPackage,
  stored, again: Package,
  dependencies: List[Package],
  settings: Settings,
)
  requires read_back(package: stored, folders: written, dependencies, settings)
    == Ok(stored)
    && read_back(package: stored, folders: written, dependencies, settings)
      == Ok(again)
  holds printed_texts(package: again, dependencies, settings)
    == printed_texts(package: stored, dependencies, settings)
