//! The embedded Python interpreter, shared by every Python binding: objects as counted `PyObject` handles, reached by name. Made by strata: don't edit.

/// A Python object. Its reference is released when its last holder lets go.
/// Any task may hold one: each call takes the interpreter's lock.
pub extern c type PyObject

/// Why a Python call failed: the exception's type and text
/// (`ValueError: …`), as Python gave it.
pub type PythonError = { message: String }

extern c fn foreign_python_release(o: PyObject)

extern c fn foreign_python_live() -> I64

extern c fn foreign_python_import(name: String) -> Result[PyObject, ForeignError]

extern c fn foreign_python_get(o: PyObject, name: String) -> Result[PyObject, ForeignError]

extern c fn foreign_python_set(o: PyObject, name: String, v: PyObject) -> Result[(), ForeignError]

extern c fn foreign_python_call_method(o: PyObject, name: String, arguments: PyObject) -> Result[PyObject, ForeignError]

extern c fn foreign_python_tuple(n: I64) -> PyObject

extern c fn foreign_python_tuple_set(t: PyObject, i: I64, item: PyObject)

extern c fn foreign_python_float(x: Float) -> PyObject

extern c fn foreign_python_int(x: I64) -> PyObject

extern c fn foreign_python_text(s: String) -> PyObject

extern c fn foreign_python_floats(xs: Packed[Float], n: I64) -> PyObject

extern c fn foreign_python_read_floats(o: PyObject, mut out: Packed[Float], n: I64) -> Result[I64, ForeignError]

extern c fn foreign_python_as_float(o: PyObject) -> Result[Float, ForeignError]

extern c fn foreign_python_as_int(o: PyObject) -> Result[I64, ForeignError]

extern c fn foreign_python_str(o: PyObject) -> Result[String, ForeignError]

extern c fn foreign_python_len(o: PyObject) -> Result[I64, ForeignError]

extern c fn foreign_python_item(o: PyObject, i: I64) -> Result[PyObject, ForeignError]

extern c fn foreign_python_binary(op: I32, a: PyObject, b: PyObject) -> Result[PyObject, ForeignError]

extern c fn foreign_python_compare(a: PyObject, b: PyObject, op: I32) -> Result[Bool, ForeignError]

extern c fn foreign_python_same(a: PyObject, b: PyObject) -> Bool

/// The reference given back to Python.
impl Release for PyObject {
  fn release(self) {
    foreign_python_release(self)
  }
}

fn python_error[T](r: Result[T, ForeignError]) -> Result[T, PythonError] {
  match r {
    Ok(x) => Ok(x),
    Err(e) => Err(PythonError { message: e.message }),
  }
}

/// A value Python can be given: converted, or the object itself.
pub trait ToPython {
  fn to_python(self) -> PyObject
}

impl ToPython for PyObject {
  fn to_python(self) -> PyObject {
    self
  }
}

impl ToPython for Float {
  fn to_python(self) -> PyObject {
    foreign_python_float(self)
  }
}

impl ToPython for I64 {
  fn to_python(self) -> PyObject {
    foreign_python_int(self)
  }
}

impl ToPython for String {
  fn to_python(self) -> PyObject {
    foreign_python_text(self)
  }
}

/// A list of floats, copied into a Python list of `float`s.
impl ToPython for List[Float] {
  fn to_python(self) -> PyObject {
    foreign_python_floats(to_packed(self), len(self).to_i64())
  }
}

/// Rows of floats, as a Python tuple of lists.
pub fn rows(xs: List[List[Float]]) -> PyObject {
  t := foreign_python_tuple(len(xs).to_i64())
  mut i := 0
  for row in xs {
    foreign_python_tuple_set(t, i.to_i64(), row.to_python())
    i = i + 1
  }
  t
}

/// The module `name`, imported (once: Python keeps it).
pub fn imported(name: String) -> Result[PyObject, PythonError] {
  python_error(foreign_python_import(name))
}

/// Arguments for a call, as a tuple.
pub fn arguments(xs: List[PyObject]) -> PyObject {
  t := foreign_python_tuple(len(xs).to_i64())
  mut i := 0
  for x in xs {
    foreign_python_tuple_set(t, i.to_i64(), x)
    i = i + 1
  }
  t
}

/// The embedded interpreter, as a capability: modules imported by name.
pub capability Python {
  /// `import name`.
  fn import(name: String) -> Result[PyObject, PythonError] {
    python_error(foreign_python_import(name))
  }

  /// Python objects made and not yet released.
  fn live() -> I64 {
    foreign_python_live()
  }
}

impl PyObject {
  /// The attribute `name` (a property's getter can raise).
  fn get(self, name: String) -> Result[PyObject, PythonError] {
    python_error(foreign_python_get(self, name))
  }

  /// Sets the attribute `name`.
  fn set(self, name: String, v: PyObject) -> Result[(), PythonError] {
    python_error(foreign_python_set(self, name, v))
  }

  /// The method `name` called with `xs`.
  fn call(self, name: String, xs: List[PyObject]) -> Result[PyObject, PythonError] {
    python_error(foreign_python_call_method(self, name, arguments(xs)))
  }

  /// The object as a `float`.
  fn float(self) -> Result[Float, PythonError] {
    python_error(foreign_python_as_float(self))
  }

  /// The object as an `int` that fits 64 bits.
  fn int(self) -> Result[I64, PythonError] {
    python_error(foreign_python_as_int(self))
  }

  /// `len(o)`.
  fn size(self) -> Result[I64, PythonError] {
    python_error(foreign_python_len(self))
  }

  /// `o[i]`.
  fn item(self, i: I64) -> Result[PyObject, PythonError] {
    python_error(foreign_python_item(self, i))
  }

  /// The object's float64 numbers (a NumPy array's, through the buffer
  /// protocol), copied once.
  fn floats(self) -> Result[List[Float], PythonError] {
    n := python_error(foreign_python_len(self))!
    mut out := packed(n.to_int(), 0.0)
    _ := python_error(foreign_python_read_floats(self, mut out, n))!
    Ok(to_list(out))
  }

  /// Whether `a` and `b` are the same Python object (`a is b`).
  fn same(self, other: PyObject) -> Bool {
    foreign_python_same(self, other)
  }
}

extern c fn foreign_python_operated(op: I32, a: PyObject, b: PyObject) -> PyObject

fn operated(op: I32, a: PyObject, b: PyObject) -> PyObject {
  foreign_python_operated(op, a, b)
}

/// `__add__`: an exception raised ends the program, as core's `Add` gives no
/// `Result` (the C side exits with Python's message).
impl Add for PyObject {
  fn add(self, other: PyObject) -> PyObject {
    operated(0, self, other)
  }
}

/// `__sub__`.
impl Sub for PyObject {
  fn sub(self, other: PyObject) -> PyObject {
    operated(1, self, other)
  }
}

/// `__mul__`.
impl Mul for PyObject {
  fn mul(self, other: PyObject) -> PyObject {
    operated(2, self, other)
  }
}

/// `__truediv__`.
impl Div for PyObject {
  fn div(self, other: PyObject) -> PyObject {
    operated(3, self, other)
  }
}

/// `__neg__`.
impl Neg for PyObject {
  fn neg(self) -> PyObject {
    foreign_python_operated(7, self, self)
  }
}

/// `__str__`.
impl Display for PyObject {
  fn to_string(self) -> String {
    match foreign_python_str(self) {
      Ok(s) => s,
      Err(e) => "<" + e.message + ">",
    }
  }
}
