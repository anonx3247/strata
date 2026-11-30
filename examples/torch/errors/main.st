/// A vector of floats that C++ owns.
extern c type Vector

extern c fn lab_root(x: Float) -> Result[Float, ForeignError]

extern c fn lab_parse(text: String) -> Result[I64, ForeignError]

extern c fn lab_vector(n: I64) -> Result[Vector, ForeignError]

extern c fn lab_vector_at(v: Vector, i: I64) -> Result[Float, ForeignError]

extern c fn lab_vector_set(v: Vector, i: I64, x: Float) -> Result[(), ForeignError]

extern c fn lab_throw_anything() -> Result[(), ForeignError]

extern c fn lab_vector_free(v: Vector)

extern c fn lab_live_vectors() -> I64

impl Release for Vector {
  fn release(self) {
    lab_vector_free(self)
  }
}

fn shown[T](r: Result[T, ForeignError]) -> String {
  match r {
    Ok(x) => "ok " + to_string(x),
    Err(e) => "error " + to_string(e.code) + ": " + e.message,
  }
}

fn filled(n: I64) -> Result[Float, ForeignError] {
  v := lab_vector(n)!
  lab_vector_set(v, 0, 2.5)!
  lab_vector_set(v, n - 1, 4.0)!
  a := lab_vector_at(v, 0)!
  b := lab_vector_at(v, n - 1)!
  Ok(a + b)
}

fn main() {
  print(shown(lab_root(2.25)))
  print(shown(lab_root(-1.0)))
  print(shown(lab_parse("1234")))
  print(shown(lab_parse("12x")))
  print(shown(lab_parse("99999999999999999999")))
  print(made(-1))
  print(shown(filled(3)))
  print(shown(filled(0)))
  print(shown(lab_throw_anything()))
  mut failures := 0
  mut i := 0
  while i < 1000 {
    match filled(4) {
      Ok(_) => (),
      Err(_) => {
        failures += 1
      },
    }
    if outside(2) {
      failures += 1
    }
    i += 1
  }
  print(failures)
  print(lab_live_vectors())
}

fn made(n: I64) -> String {
  match lab_vector(n) {
    Ok(_) => "a vector",
    Err(e) => "error " + to_string(e.code) + ": " + e.message,
  }
}

/// Whether reading past the end of a new vector of `n` fails.
fn outside(n: I64) -> Bool {
  match lab_vector(n) {
    Ok(v) => lab_vector_at(v, n + 3) is Err,
    Err(_) => false,
  }
}
