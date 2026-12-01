//! `rename-parameters` (temporary): converts a package's names to the naming rules (`convert_names`) and prints every module back to its text file. It leaves with `convert_names` once the sources are converted.

use std.io.{Console}

use std.fs.{Files}

use std.process.{Process}

use program.{Package}

use loading.{load_package}

use command_line.{Options, load_around, failed}

use convert_names.{converted}

use print.{print_module_beside}

use print_scope.{default_settings, module_scope}

/// `next rename-parameters FOLDER [-o OUT]`: the package is read against
/// core and std as they are; they are converted too, in memory, so calls of
/// their functions are printed by the names they will have. Each module's
/// text goes to its file, or with `-o` to `OUT/MODULE.st`.
pub fn command(_options: Options, cap console: Console, cap disk: Files, cap process: Process) -> Int {
  around := load_around(_options, cap disk, cap process) except messages {
    return failed(messages, cap console)
  }
  loaded := load_package(_options.folder, around.name, around.packages, cap disk) except messages {
    return failed(messages, cap console)
  }
  mut renamed: List[Package] = []
  mut before: List[Package] = []
  for dependency in around.packages {
    mut renamed.push(converted(dependency, before).package)
    mut before.push(dependency)
  }
  result := converted(loaded.package, around.packages)
  program := renamed + [result.package]
  first := get(result.package.modules, 0) or {
    return failed([_options.folder + ": no module"], cap console)
  }
  site := module_scope(first, program, default_settings())
  mut written := 0
  for module in result.package.modules {
    text := print_module_beside(site, module)
    for file in loaded.source.modules {
      if file.path == module.path {
        target := match _options.output {
          Some(folder) => folder + "/" + join(module.path.path, "__") + ".st",
          None => file.file,
        }
        if text != file.text || _options.output is Some(_) {
          match disk.write(target, text) {
            Ok(_) => (),
            Err(_) => return failed([target + ": could not be written"], cap console),
          }
          written += 1
        }
      }
    }
  }
  for clash in result.clashes {
    console.print("renamed: " + clash)
  }
  console.print(
    _options.folder
      + ": "
      + Display.text(result.parameters)
      + " parameters and "
      + Display.text(result.fields)
      + " fields renamed, "
      + Display.text(written)
      + " of "
      + Display.text(len(result.package.modules))
      + " files written",
  )
  0
}
