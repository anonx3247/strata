// Calling Rust from Strata: text helpers in the crate text_tools/, reached
// through the `TextTools` capability (module `text`), which `main` asks for.
// Values cross as JSON (records through `derive Json`); every failure,
// an `Err` the Rust function returned included, is a `RustError` value.

from text use TextTools, Post

from std.rust use RustError

fn main(tools: text.TextTools) -> Result[(), std.rust.RustError] {
  print(tools.slug("Hello, Wörld: Strata calls Rust!")!)
  counts := tools.counts("the cat and the hat")!
  print(
    f"the: {get(counts, "the") ?? 0}, cat: {get(counts, "cat") ?? 0}",
  )
  card := tools.card(
    text.Post {
      title: "Typed JSON at the boundary",
      body: "Values cross as JSON through the derived Json trait, both ways.",
      tags: ["json", "rust", "json"],
    },
  )!
  print(
    f"{card.slug}: {card.words} words, \"{card.teaser}\", tags {card.tags}",
  )
  print(tools.year("Dune was published in 1965."))
  match tools.year("no year here") {
    Ok(y) => print(f"a year: {y}"),
    Err(std.rust.Failed { message }) => print(message),
    Err(e) => print(e),
  }
  Ok(())
}

test "a slug, from Rust" (tools: text.TextTools) {
  assert tools.slug("A B  C") == Ok("a-b-c")
}
