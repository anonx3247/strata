// text: text helpers written in Rust (the crate text_tools/, beside strata.toml),
// as the `TextTools` capability. Code that takes one can reach Rust, and
// its signature says so.

from std.json use Json

from std.rust use RustError

/// Text tools, in Rust.
pub capability TextTools {
  /// `title` as a URL slug.
  fn slug(title: String) -> Result[String, std.rust.RustError] {
    slugify(title)
  }

  /// How many times each word of `text` appears.
  fn counts(text: String) -> Result[Dict[String, Int], std.rust.RustError] {
    word_counts(text)
  }

  /// `post` summed up.
  fn card(post: Post) -> Result[Card, std.rust.RustError] {
    summary(post)
  }

  /// The year in `text`.
  fn year(text: String) -> Result[Int where it >= 1000, std.rust.RustError] {
    parse_year(text)
  }
}

/// A post to sum up.
derive Json for
pub type Post = { title: String, body: String, tags: List[String] = [] }

/// A post summed up by Rust: its slug, how many words it has, its first
/// five words, and its tags sorted without repeats.
derive Json for
pub type Card = { slug: String, words: Natural, teaser: String, tags: List[String] }

/// A title as a URL slug.
extern rust "text_tools" fn slugify(title: String) -> Result[String, std.rust.RustError]

/// How many times each word appears.
extern rust "text_tools" fn word_counts(text: String) -> Result[Dict[String, Int], std.rust.RustError]

/// A post summed up (Rust builds a `Card` struct).
extern rust "text_tools" fn summary(post: Post) -> Result[Card, std.rust.RustError]

/// The year in a text: an `Err` from Rust when there is none.
extern rust "text_tools" fn parse_year(
  text: String,
) -> Result[Int where it >= 1000, std.rust.RustError]
