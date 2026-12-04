// Calling TypeScript from Strata: text helpers in text_utils.ts, reached
// through the `TextTools` capability (module `text`), which `main` asks for.
// Values cross as JSON (records through `derive Json`); every failure,
// an error thrown in TypeScript included, is a `TsError` value.

from text use TextTools, Post

from std.ts use TsError

fn main(tools: text.TextTools) -> Result[(), std.ts.TsError] {
  print(tools.slug("Hello, Wörld: Strata calls TypeScript!")!)
  counts := tools.counts("the cat and the hat")!
  print(
    f"the: {get(counts, "the") ?? 0}, cat: {get(counts, "cat") ?? 0}",
  )
  card := tools.card(
    text.Post {
      title: "Typed JSON at the boundary",
      body: "Values cross as JSON through the derived Json trait, both ways.",
      tags: ["json", "typescript", "json"],
    },
  )!
  print(
    f"{card.slug}: {card.words} words, \"{card.teaser}\", tags {card.tags}",
  )
  print(tools.year("Dune was published in 1965."))
  match tools.year("no year here") {
    Ok(y) => print(f"a year: {y}"),
    Err(std.ts.Thrown { name, message, .. }) => print(f"{name}: {message}"),
    Err(e) => print(e),
  }
  Ok(())
}

test "a slug, from TypeScript" (tools: text.TextTools) {
  assert tools.slug("A B  C") == Ok("a-b-c")
}
