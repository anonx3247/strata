// page: an HTML page built from data with markup, served with `std.http`.
//
//   strata run examples/page > page.html    # write the page
//   strata test examples/page               # or check it, requests included
//
// Markup (`<td class="num">{l.year}</td>`) is Strata code: the parser reads
// it as calls to `std.web`, and `view` shows those calls as markup again.
// A component is a function (`row`, `sort_link`), called in braces. Text and
// values in braces are escaped when rendered, so a name like `<script>`
// shows as written. `handle` answers each request through a `Router`: the
// page (sorted as `?sort=` says), the data as JSON, one language by name, or
// a 404.

from std.web use Html, render, document, style_sheet, raw_html

from std.http use Request, Response, Router, get_request, ok_html, ok_json,
  not_found

from std.json use Json, Null, stringify

derive Json for
type Language = {
  name: String,
  year: Int where 1940 <= it && it <= 2100,
  typed: Bool,
}

/// How the table is sorted: `?sort=name` or `?sort=year`.
type Order =
  | ByName
  | ByYear

fn main() {
  print(page(languages(), None))
}

fn page(ls: List[Language], order: Option[Order]) -> String {
  css := join(
    [
      "body { font-family: system-ui, sans-serif; max-width: 42rem; margin: 3rem auto; padding: 0 1rem; color: #1f2328; }",
      "h1 { font-size: 1.6rem; margin-bottom: 0.25rem; }",
      "p { color: #59636e; margin-top: 0; }",
      "nav a { margin-right: 1rem; color: #0969da; text-decoration: none; }",
      "nav a.current { font-weight: 600; color: #1f2328; }",
      "table { width: 100%; border-collapse: collapse; margin: 1.5rem 0; }",
      "th, td { padding: 0.55rem 0.75rem; border-bottom: 1px solid #d1d9e0; text-align: left; }",
      "th { font-size: 0.8rem; text-transform: uppercase; letter-spacing: 0.04em; color: #59636e; }",
      "tbody tr:hover { background: #f6f8fa; }",
      "th.num, td.num { text-align: right; font-variant-numeric: tabular-nums; }",
    ],
    "\n",
  )
  let note: Html[()] = if len(ls) == 0 {
    <p class="empty">No languages yet.</p>
  } else {
    <p>{len(ls)} languages</p>
  }
  shown := match order {
    Some(o) => sorted(ls, o),
    None => ls,
  }
  document("Languages", [style_sheet(css)], [
    <h1>Languages</h1>,
    note,
    <nav>
      {sort_link("As listed", "/", order == None)}
      {sort_link("By name", "/?sort=name", order == Some(ByName))}
      {sort_link("By year", "/?sort=year", order == Some(ByYear))}
      <a href="/languages.json">JSON</a>
    </nav>,
    languages_table(shown),
  ])
}

fn sorted(ls: List[Language], order: Order) -> List[Language] {
  match order {
    ByName => ls.sorted_by(l -> to_lower(l.name)),
    ByYear => ls.sorted_by(l -> l.year),
  }
}

/// A link to the page sorted by `query`, marked when it is the current one.
fn sort_link(label: String, query: String, current: Bool) -> Html[()] {
  if current {
    <a href={std.web.AttrValue(query)} class="current">{label}</a>
  } else {
    <a href={std.web.AttrValue(query)}>{label}</a>
  }
}

fn languages_table(ls: List[Language]) -> Html[()] {
  <table>
    <thead>
      <tr>
        <th>Name</th><th class="num">Year</th><th>Static types</th>
      </tr>
    </thead>
    <tbody>{ls.map(l -> row(l))}</tbody>
  </table>
}

fn row(l: Language) -> Html[()] {
  <tr>
    <td>{l.name}</td><td class="num">{l.year}</td>
    <td>
      {if l.typed {
        "yes"
      } else {
        "no"
      }}
    </td>
  </tr>
}

fn languages() -> List[Language] {
  [
    Language { name: "ML", year: 1973, typed: true },
    Language { name: "Lisp", year: 1958, typed: false },
    Language { name: "Haskell", year: 1990, typed: true },
    Language {
      name: "<script>alert(1)</script>",
      year: 2026,
      typed: true,
    },
  ]
}

fn handle(req: Request) -> Response {
  app().handle(req)
}

fn app() -> Router {
  mut app := Router.new()
  mut app.get("/", req -> ok_html(page(languages(), order_of(req))))
  mut app.get("/languages.json", req -> ok_json(languages()))
  mut app.get("/languages/:name", language)
  app
}

/// What `?sort=` asks for.
fn order_of(req: Request) -> Option[Order] {
  match get(req.query, "sort") {
    Some("name") => Some(ByName),
    Some("year") => Some(ByYear),
    _ => None,
  }
}

/// One language, by name, as JSON.
fn language(req: Request) -> Response {
  name := req.param("name") or { return not_found() }
  match find(languages(), l -> to_lower(l.name) == to_lower(name)) {
    Some(l) => ok_json(l),
    None => not_found(),
  }
}

test "text is escaped" {
  let h: Html[()] = <p>a {"<"} b &amp; {"\"c\""}</p>
  assert render(h) == "<p>a &lt; b &amp;amp; \"c\"</p>"
}

test "void elements have no closing tag" {
  let h: Html[()] = <br />
  assert render(h) == "<br>"
}

test "style sheets are not escaped but can't close their element" {
  let h: Html[()] = style_sheet("a > b {} </style><script>")
  assert render(h) == "<style>a > b {} <\/style><script></style>"
}

test "a page" {
  html := page([], None)
  assert starts_with(
    html,
    "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\">",
  )
  assert contains(html, "<title>Languages</title>")
  assert contains(html, "<p class=\"empty\">No languages yet.</p>")
}

test "requests" {
  home := handle(get_request("/"))
  assert home.status == 200 && contains(home.body, "<td>Lisp</td>")
  mut sort := get_request("/")
  sort.query = Dict { "sort": "year" }
  by_year := handle(sort)
  assert index_of(by_year.body, "Lisp") ?? -1 < index_of(by_year.body, "ML") ?? -1
  assert handle(get_request("/languages.json")).body == stringify(languages().to_json() !! Null)
  assert handle(get_request("/languages/haskell")).body == "{\"type\":\"Language\",\"name\":\"Haskell\",\"year\":1990,\"typed\":true}"
  assert handle(get_request("/languages/cobol")).status == 404
  assert handle(get_request("/nope")).status == 404
  mut post := get_request("/")
  post.method = "POST"
  assert handle(post).status == 405
}

test "attributes are escaped and events carry only their handler's number" {
  let h: Html[Option[Int]] = <button
    class="x&quot;y"
    data-q={std.web.AttrValue("x\"y")}
    on_click={Some(3)}
  >
    go
  </button>
  assert render(h) == "<button class=\"x&amp;quot;y\" data-q=\"x&quot;y\" data-handle-click=\"0\">go</button>"
  assert std.web.dispatch(h, 0, "", Dict {}) == Some(Some(3))
}

test "values in braces are escaped too, attributes included" {
  evil := "<script>alert(1)</script>"
  let h: Html[()] = <p title={std.web.AttrValue(evil)}>{evil}</p>
  assert render(h) == "<p title=\"&lt;script&gt;alert(1)&lt;/script&gt;\">&lt;script&gt;alert(1)&lt;/script&gt;</p>"
}

test "only raw_html is written as it is" {
  let h: Html[()] = <div>{raw_html("<hr>")}</div>
  assert render(h) == "<div><hr></div>"
}

test "numbers, flags and lists in braces" {
  let h: Html[()] = <ul
    data-n={std.web.AttrValue(2)}
    hidden={std.web.AttrValue(false)}
    open={std.web.AttrValue(true)}
  >
    {[1, 2].map(n -> <li>{n}</li>)}
  </ul>
  assert render(h) == "<ul data-n=\"2\" open><li>1</li><li>2</li></ul>"
}
