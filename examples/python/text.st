// text: text helpers written in Python (text_utils.py, beside strata.toml),
// as the `TextTools` capability. Code that takes one can reach Python, and
// its signature says so.

from std.json use Json

from std.python use PythonError

/// Text tools, in Python.
pub capability TextTools {
  /// `title` as a URL slug.
  fn slug(title: String) -> Result[String, std.python.PythonError] {
    slugify(title)
  }

  /// How many times each word of `text` appears.
  fn counts(text: String) -> Result[Dict[String, Int], std.python.PythonError] {
    word_counts(text)
  }

  /// `post` summed up.
  fn card(post: Post) -> Result[Card, std.python.PythonError] {
    summary(post)
  }

  /// The year in `text`.
  fn year(text: String) -> Result[Int where it >= 1000, std.python.PythonError] {
    parse_year(text)
  }
}

/// A post to sum up.
derive Json for
pub type Post = { title: String, body: String, tags: List[String] = [] }

/// A post summed up by Python: its slug, how many words it has, its first
/// five words, and its tags sorted without repeats.
derive Json for
pub type Card = { slug: String, words: Natural, teaser: String, tags: List[String] }

/// A title as a URL slug.
extern python "text_utils" fn slugify(title: String) -> Result[String, std.python.PythonError]

/// How many times each word appears.
extern python "text_utils" fn word_counts(
  text: String,
) -> Result[Dict[String, Int], std.python.PythonError]

/// A post summed up (Python builds the `Card` as a dict).
extern python "text_utils" fn summary(post: Post) -> Result[Card, std.python.PythonError]

/// The year in a text: a `ValueError` in Python when there is none.
extern python "text_utils" fn parse_year(
  text: String,
) -> Result[Int where it >= 1000, std.python.PythonError]
