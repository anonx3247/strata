// std.collections at work: the shortest routes on a map (Dijkstra's
// algorithm, with a `Heap` of the places to visit next) and a timetable
// (a `SortedDict` of departures, asked for the next one after a time).
// `strata --file examples/routes.strata run` prints both; `test` checks
// them.

from std.collections use Heap, SortedDict, sorted_dict

/// A road from one place to another, and its length.
type Road = { from: String, to: String, km: Natural }

fn main() {
  for (place, km) in distances(roads(), "Ash") {
    print(f"{place}: {km} km")
  }
  t := timetable()
  for minute in [0, 7 * 60 + 40, 10 * 60, 18 * 60] {
    print(f"after {clock(minute)}: {next_departure(t, minute)}")
  }
  print(
    f"between 7:00 and 12:00: {t.between(7 * 60, 12 * 60).map(e -> clock(e.0))}",
  )
}

/// The length of the shortest route from `start` to each place it reaches,
/// in the places' order. Each place is taken from the heap once, nearest
/// first, so a place's first distance is its shortest: O((p + r) log r)
/// for p places and r roads.
fn distances(roads: List[Road], start: String) -> List[(String, Int)] {
  mut next := Heap.by((p: (String, Int)) -> p.1)
  mut next.push((start, 0))
  mut done: SortedDict[String, Int] = SortedDict {}
  for _ in 0..=len(roads) {
    match mut next.pop() {
      Some((place, km)) => if !done.contains(place) {
        mut done.insert(place, km)
        for r in roads {
          if r.from == place && !done.contains(r.to) {
            mut next.push((r.to, km + r.km))
          }
        }
      },
      None => {
        break
      },
    }
  }
  done.items()
}

/// The roads of a small map, both ways.
fn roads() -> List[Road] {
  one_way := [
    Road { from: "Ash", to: "Birch", km: 7 },
    Road { from: "Ash", to: "Cedar", km: 9 },
    Road { from: "Ash", to: "Fir", km: 14 },
    Road { from: "Birch", to: "Cedar", km: 10 },
    Road { from: "Birch", to: "Dogwood", km: 15 },
    Road { from: "Cedar", to: "Dogwood", km: 11 },
    Road { from: "Cedar", to: "Fir", km: 2 },
    Road { from: "Dogwood", to: "Elm", km: 6 },
    Road { from: "Elm", to: "Fir", km: 9 },
  ]
  one_way + one_way.map(r -> Road { ..r, from: r.to, to: r.from })
}

/// Departures by minute of the day.
fn timetable() -> SortedDict[Int, String] {
  sorted_dict([
    (6 * 60 + 15, "Ash"),
    (7 * 60 + 40, "Cedar"),
    (9 * 60, "Ash"),
    (12 * 60 + 30, "Elm"),
    (17 * 60 + 5, "Fir"),
  ])
}

/// `h:mm`.
fn clock(minute: Int) -> String {
  m := minute % 60
  f"{minute / 60}:{if m < 10 {
  "0"
} else {
  ""
}}{m}"
}

/// The first departure at or after `minute`, if there is one today.
fn next_departure(t: SortedDict[Int, String], minute: Int) -> String {
  match t.ceiling(minute) {
    Some((at, to)) => f"{clock(at)} to {to}",
    None => "none today",
  }
}

test "the shortest routes from Ash" {
  assert distances(roads(), "Ash") == [
    ("Ash", 0),
    ("Birch", 7),
    ("Cedar", 9),
    ("Dogwood", 20),
    ("Elm", 20),
    ("Fir", 11),
  ]
}

test "the next departure" {
  t := timetable()
  assert next_departure(t, 0) == "6:15 to Ash"
  assert next_departure(t, 7 * 60 + 40) == "7:40 to Cedar"
  assert next_departure(t, 18 * 60) == "none today"
}
