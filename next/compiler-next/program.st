//! Packages of modules, written and stored, and the problems a pass reports.

use tree.{Module, ModulePath}

use written.{WrittenModule}

/// A package as read from text: each module at its path.
pub type WrittenPackage = { name: String, modules: List[WrittenPackageModule] }

pub type WrittenPackageModule = {
  path: ModulePath,
  text: String,
  module: WrittenModule,
}

/// A package of stored modules.
pub type Package = { name: String, modules: List[PackageModule] }

pub type PackageModule = { path: ModulePath, module: Module }

/// Something wrong at a byte offset of a module's text.
pub type Problem = { module: ModulePath, position: Int, message: String }
