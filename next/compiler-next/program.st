//! Packages of modules, written and stored, and the problems a pass reports.

use tree.{Module, ModulePath}

use written.{WrittenModule}

/// A package as read from text: each module at its path.
pub type WrittenPackage = { pub name: String, pub modules: List[WrittenPackageModule] }

pub type WrittenPackageModule = {
  pub path: ModulePath,
  // the folder its file sits in, from the package's folder
  pub folder: List[String],
  pub text: String,
  pub module: WrittenModule,
}

/// A package of stored modules.
pub type Package = { pub name: String, pub modules: List[PackageModule] }

pub type PackageModule = { pub path: ModulePath, pub module: Module }

/// Something wrong at a byte offset of a module's text.
pub type Problem = { pub module: ModulePath, pub position: Int, pub message: String }


/// Where a file is among its package's modules (SPEC.md 5.1): its module's path and its folder. `module` is a folder's own module, whose path is the folder's.
pub type ModulePlace = { pub path: List[String], pub folder: List[String] }

/// The place of the file with these folder names and file name, the file's without its ending.
pub fn module_place(_parts: List[String]) -> ModulePlace {
  folder := take(_parts, max(len(_parts) - 1, 0))
  match get(_parts, len(_parts) - 1) {
    Some(last) => if last == "module" {
      ModulePlace { path: folder, folder }
    } else {
      ModulePlace { path: _parts, folder }
    },
    None => ModulePlace { path: [], folder: [] },
  }
}
