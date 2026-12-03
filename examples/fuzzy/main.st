// fuzzy: `strata run examples/fuzzy -- --word recieve` gives the words
// closest to a misspelt one, by an edit distance computed in C (module `text`).

from std.cli use CommandLine

use text

/// Suggest the words closest to a misspelt one.
derive CommandLine for
type Options = {
  /// The word to correct.
  word: String = "recieve",
  /// How many suggestions to give.
  count: Int where 1 <= it && it <= 10 = 3,
}

fn main(opts: Options) {
  print(
    f"suggestions for {opts.word} (crc32 {text.checksum(opts.word)}):",
  )
  for (w, d) in closest(opts.word, dictionary(), opts.count) {
    print(f"  {w}  (distance {d})")
  }
  print(f"cube root of 2: {text.cube_root(2.0)}")
}

/// The `n` words of `words` closest to `word`, closest first.
fn closest(
  word: String,
  words: List[String],
  n: Natural,
) -> List[(String, Natural)] {
  scored := [(w, text.distance(word, w)) for w in words]
  scored.sorted_by(p -> p.1)[..n]
}

/// The dictionary to suggest from.
fn dictionary() -> List[String] {
  [
    "receive",
    "recipe",
    "relieve",
    "deceive",
    "believe",
    "achieve",
    "retrieve",
    "recite",
  ]
}
