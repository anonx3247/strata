// text: text helpers written in TypeScript (text_utils.ts, beside strata.toml),
// as the `TextTools` capability. Code that takes one can reach TypeScript, and
// its signature says so.

from std.json use Json

from std.ts use TsError

/// Text tools, in TypeScript.
pub capability TextTools {
  /// `title` as a URL slug.
  fn slug(title: String) -> Result[String, std.ts.TsError] {
    slugify(title)
  }

  /// How many times each word of `text` appears.
  fn counts(text: String) -> Result[Dict[String, Int], std.ts.TsError] {
    wordCounts(text)
  }

  /// `post` summed up.
  fn card(post: Post) -> Result[Card, std.ts.TsError] {
    summary(post)
  }

  /// The year in `text`.
  fn year(text: String) -> Result[Int where it >= 1000, std.ts.TsError] {
    parseYear(text)
  }
}

/// A post to sum up.
derive Json for
pub type Post = { title: String, body: String, tags: List[String] = [] }

/// A post summed up by TypeScript: its slug, how many words it has, its first
/// five words, and its tags sorted without repeats.
derive Json for
pub type Card = { slug: String, words: Natural, teaser: String, tags: List[String] }

/// A title as a URL slug.
extern ts "text_utils" fn slugify(title: String) -> Result[String, std.ts.TsError]

/// How many times each word appears.
extern ts "text_utils" fn wordCounts(text: String) -> Result[Dict[String, Int], std.ts.TsError]

/// A post summed up (TypeScript builds the `Card` as a dict).
extern ts "text_utils" fn summary(post: Post) -> Result[Card, std.ts.TsError]

/// The year in a text: a `RangeError` in TypeScript when there is none.
extern ts "text_utils" fn parseYear(text: String) -> Result[Int where it >= 1000, std.ts.TsError]
