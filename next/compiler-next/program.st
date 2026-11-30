//! Packages of modules, written and stored, and the problems a pass reports.

use tree.{Module, ModulePath}

use written.{WrittenModule}

/// A package as read from text: each module at its path.
pub type WrittenPackage = { pub name: String, pub modules: List[WrittenPackageModule] }

pub type WrittenPackageModule = {
  pub path: ModulePath,
  pub text: String,
  pub module: WrittenModule,
}

/// A package of stored modules.
pub type Package = { pub name: String, pub modules: List[PackageModule] }

pub type PackageModule = { pub path: ModulePath, pub module: Module }

/// Something wrong at a byte offset of a module's text.
pub type Problem = { pub module: ModulePath, pub position: Int, pub message: String }
