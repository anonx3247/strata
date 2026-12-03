// Calling Python from Strata: text helpers in text_utils.py, reached
// through the `TextTools` capability (module `text`), which `main` asks for.
// Values cross as JSON (records through `derive Json`); every failure,
// a Python exception included, is a `PythonError` value.

from text use TextTools, Post

from std.python use PythonError

fn main(tools: text.TextTools) -> Result[(), std.python.PythonError] {
  print(tools.slug("Hello, Wörld: Strata calls Python!")!)
  counts := tools.counts("the cat and the hat")!
  print(
    f"the: {get(counts, "the") ?? 0}, cat: {get(counts, "cat") ?? 0}",
  )
  card := tools.card(
    text.Post {
      title: "Typed JSON at the boundary",
      body: "Values cross as JSON through the derived Json trait, both ways.",
      tags: ["json", "python", "json"],
    },
  )!
  print(
    f"{card.slug}: {card.words} words, \"{card.teaser}\", tags {card.tags}",
  )
  print(tools.year("Dune was published in 1965."))
  match tools.year("no year here") {
    Ok(y) => print(f"a year: {y}"),
    Err(std.python.Raised { exception, message, .. }) => print(f"{exception}: {message}"),
    Err(e) => print(e),
  }
  Ok(())
}

test "a slug, from Python" (tools: text.TextTools) {
  assert tools.slug("A B  C") == Ok("a-b-c")
}
