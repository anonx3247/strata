// hello: `strata run examples/hello -- Ada --loud`, or `-- --help`.

from std.cli use CommandLine

/// Greet people by name.
derive CommandLine for
type Options = {
  /// Shout the greeting.
  loud: Bool = false,
  /// Say it this many times.
  times: Int where 1 <= it && it <= 10 = 1,
  /// Who to greet. The world if nobody.
  names: List[String] = [],
}

fn main(opts: Options) {
  for _ in 0..opts.times {
    print(greeting(opts))
  }
}

fn greeting(opts: Options) -> String {
  who := if len(opts.names) == 0 {
    "world"
  } else {
    join(opts.names, " and ")
  }
  text := f"hello, {who}!"
  if opts.loud {
    to_upper(text)
  } else {
    text
  }
}

test "greets the world by default" {
  assert greeting(Options {}) == "hello, world!"
}
