// wc: counts lines, words and characters, like the Unix tool.
//
//   strata run examples/wc -- README.md IDEAS.md
//   strata run examples/wc -- --only words README.md
//   cat README.md | strata run examples/wc
//
// `main` asks for exactly what it touches: its options, the console and the
// disk. It hands them to `wc`, which takes any `Files`. The tests below hand
// `wc` stand-ins instead.

from std.cli use CommandLine

from std.io use Console, recorder, printed

from std.fs use Disk, Files, FsError, NotFound, mem_files

from std.process use ExitCode

/// Count lines, words and characters in files, or in standard input.
derive CommandLine for
type Options = {
  /// Show only this count.
  only: Option[Count],
  /// The files to count (standard input if none).
  files: List[String],
}

/// What to count.
type Count =
  | Lines
  | Words
  | Chars

type Counts = { lines: Natural, words: Natural, chars: Natural }

fn main(
  opts: Options,
  mut console: Console,
  disk: Disk,
) -> Result[ExitCode, FsError] {
  wc(opts, mut console, disk)
}

/// What `main` does, with any console and any files.
fn wc(
  opts: Options,
  mut console: Console,
  files: Files,
) -> Result[ExitCode, FsError] {
  if len(opts.files) == 0 {
    text := read_all(mut console)
    mut console.print(row(count(text), opts.only, "-"))
    return Ok(0)
  }
  mut total := Counts { lines: 0, words: 0, chars: 0 }
  for path in opts.files {
    c := count(files.read(path)!)
    mut console.print(row(c, opts.only, path))
    total = add(total, c)
  }
  if len(opts.files) > 1 {
    mut console.print(row(total, opts.only, "total"))
  }
  Ok(0)
}

/// All of standard input, line by line.
fn read_all(mut console: Console) -> String {
  mut text := ""
  loop {
    match mut console.read_line() {
      Some(line) => {
        text = text + line + "\n"
      },
      None => {
        break
      },
    }
  }
  text
}

fn row(c: Counts, only: Option[Count], label: String) -> String {
  shown := match only {
    Some(Lines) => f"{c.lines}",
    Some(Words) => f"{c.words}",
    Some(Chars) => f"{c.chars}",
    None => f"{c.lines}\t{c.words}\t{c.chars}",
  }
  f"{shown}\t{label}"
}

fn count(text: String) -> Counts {
  ls := lines(text)
  Counts {
    lines: len(ls),
    words: sum(ls.map(words)),
    chars: len(text.code_points()),
  }
}

fn words(line: String) -> Natural {
  len(split(line, " ").filter(w -> trim(w) != ""))
}

fn add(a: Counts, b: Counts) -> Counts {
  Counts {
    lines: a.lines + b.lines,
    words: a.words + b.words,
    chars: a.chars + b.chars,
  }
}

test "counts each file and the total" {
  mut console := recorder([])
  files := mem_files([("a.txt", "one two\nthree\n"), ("b.txt", "four\n")])
  r := wc(
    Options { only: None, files: ["a.txt", "b.txt"] },
    mut console,
    files,
  )
  assert r == Ok(0)
  assert printed(console) == ["2\t3\t14\ta.txt", "1\t1\t5\tb.txt", "3\t4\t19\ttotal"]
}

test "shows only what was asked" {
  mut console := recorder([])
  files := mem_files([("a.txt", "one two\nthree\n")])
  r := wc(
    Options { only: Some(Words), files: ["a.txt"] },
    mut console,
    files,
  )
  assert r == Ok(0)
  assert printed(console) == ["3\ta.txt"]
}

test "reads standard input when no file is named" {
  mut console := recorder(["hello world", "bye"])
  r := wc(Options { only: None, files: [] }, mut console, mem_files([]))
  assert r == Ok(0)
  assert printed(console) == ["2\t3\t16\t-"]
}

test "a missing file is an error" {
  mut console := recorder([])
  r := wc(
    Options { only: None, files: ["nope.txt"] },
    mut console,
    mem_files([]),
  )
  assert r == Err(NotFound { path: "nope.txt" })
}
