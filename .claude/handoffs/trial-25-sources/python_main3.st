//! The embedded Python interpreter, shared by every Python binding: objects as counted `PyObject` handles, reached by name. Made by strata: don't edit.

/// A Python reference, given back when its last holder lets go.
pub extern c type PyHandle

/// A Python object. Any task may hold one: each call takes the
/// interpreter's lock.
pub type PyObject = { handle: PyHandle }

/// Why a Python call failed: the exception's type and text
/// (`ValueError: …`), as Python gave it.
pub type PythonError = { message: String }

extern c fn foreign_python_release(o: PyHandle)

extern c fn foreign_python_live() -> I64

extern c fn foreign_python_import(name: String) -> Result[PyHandle, ForeignError]

extern c fn foreign_python_get(o: PyHandle, name: String) -> Result[PyHandle, ForeignError]

extern c fn foreign_python_set(o: PyHandle, name: String, v: PyHandle) -> Result[(), ForeignError]

extern c fn foreign_python_call_method(o: PyHandle, name: String, arguments: PyHandle) -> Result[PyHandle, ForeignError]

extern c fn foreign_python_tuple(n: I64) -> PyHandle

extern c fn foreign_python_tuple_set(t: PyHandle, i: I64, item: PyHandle)

extern c fn foreign_python_float(x: Float) -> PyHandle

extern c fn foreign_python_int(x: I64) -> PyHandle

extern c fn foreign_python_text(s: String) -> PyHandle

extern c fn foreign_python_floats(xs: Packed[Float], n: I64) -> PyHandle

extern c fn foreign_python_read_floats(o: PyHandle, mut out: Packed[Float], n: I64) -> Result[I64, ForeignError]

extern c fn foreign_python_as_float(o: PyHandle) -> Result[Float, ForeignError]

extern c fn foreign_python_as_int(o: PyHandle) -> Result[I64, ForeignError]

extern c fn foreign_python_str(o: PyHandle) -> Result[String, ForeignError]

extern c fn foreign_python_len(o: PyHandle) -> Result[I64, ForeignError]

extern c fn foreign_python_item(o: PyHandle, i: I64) -> Result[PyHandle, ForeignError]

extern c fn foreign_python_binary(op: I32, a: PyHandle, b: PyHandle) -> Result[PyHandle, ForeignError]

extern c fn foreign_python_compare(a: PyHandle, b: PyHandle, op: I32) -> Result[Bool, ForeignError]

extern c fn foreign_python_same(a: PyHandle, b: PyHandle) -> Bool

/// The reference given back to Python.
impl Release for PyHandle {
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

fn object(r: Result[PyHandle, ForeignError]) -> Result[PyObject, PythonError] {
  match r {
    Ok(handle) => Ok(PyObject { handle }),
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
    PyObject { handle: foreign_python_float(self) }
  }
}

impl ToPython for I64 {
  fn to_python(self) -> PyObject {
    PyObject { handle: foreign_python_int(self) }
  }
}

impl ToPython for String {
  fn to_python(self) -> PyObject {
    PyObject { handle: foreign_python_text(self) }
  }
}

/// A list of floats, copied into a Python list of `float`s (a function: an
/// `impl ToPython for List[Float]` sees its elements wrong in compiled code).
pub fn floats(xs: List[Float]) -> PyObject {
  PyObject { handle: foreign_python_floats(to_packed(xs), len(xs).to_i64()) }
}

/// Rows of floats, as a Python tuple of lists.
pub fn rows(xs: List[List[Float]]) -> PyObject {
  t := foreign_python_tuple(len(xs).to_i64())
  mut i := 0
  for row in xs {
    foreign_python_tuple_set(t, i.to_i64(), floats(row).handle)
    i = i + 1
  }
  PyObject { handle: t }
}

/// The module `name`, imported (once: Python keeps it).
pub fn imported(name: String) -> Result[PyObject, PythonError] {
  object(foreign_python_import(name))
}

/// Arguments for a call, as a tuple.
pub fn arguments(xs: List[PyObject]) -> PyObject {
  t := foreign_python_tuple(len(xs).to_i64())
  mut i := 0
  for x in xs {
    foreign_python_tuple_set(t, i.to_i64(), x.handle)
    i = i + 1
  }
  PyObject { handle: t }
}

/// The embedded interpreter, as a capability: modules imported by name.
pub capability Python {
  /// `import name`.
  fn import(name: String) -> Result[PyObject, PythonError] {
    object(foreign_python_import(name))
  }

  /// Python objects made and not yet released.
  fn live() -> I64 {
    foreign_python_live()
  }
}

impl PyObject {
  /// The attribute `name` (a property's getter can raise).
  fn get(self, name: String) -> Result[PyObject, PythonError] {
    object(foreign_python_get(self.handle, name))
  }

  /// Sets the attribute `name`.
  fn set(self, name: String, v: PyObject) -> Result[(), PythonError] {
    python_error(foreign_python_set(self.handle, name, v.handle))
  }

  /// The method `name` called with `xs`.
  fn call(self, name: String, xs: List[PyObject]) -> Result[PyObject, PythonError] {
    object(foreign_python_call_method(self.handle, name, arguments(xs).handle))
  }

  /// The object as a `float`.
  fn float(self) -> Result[Float, PythonError] {
    python_error(foreign_python_as_float(self.handle))
  }

  /// The object as an `int` that fits 64 bits.
  fn int(self) -> Result[I64, PythonError] {
    python_error(foreign_python_as_int(self.handle))
  }

  /// `len(o)`.
  fn size(self) -> Result[I64, PythonError] {
    python_error(foreign_python_len(self.handle))
  }

  /// `o[i]`.
  fn item(self, i: I64) -> Result[PyObject, PythonError] {
    object(foreign_python_item(self.handle, i))
  }

  /// The object's float64 numbers (a NumPy array's, through the buffer
  /// protocol), copied once.
  fn floats(self) -> Result[List[Float], PythonError] {
    n := python_error(foreign_python_len(self.handle))!
    mut out := packed(n.to_int(), 0.0)
    _ := python_error(foreign_python_read_floats(self.handle, mut out, n))!
    Ok(to_list(out))
  }

  /// Whether `a` and `b` are the same Python object (`a is b`).
  fn same(self, other: PyObject) -> Bool {
    foreign_python_same(self.handle, other.handle)
  }
}

extern c fn foreign_python_operated(op: I32, a: PyHandle, b: PyHandle) -> PyHandle

fn operated(op: I32, a: PyObject, b: PyObject) -> PyObject {
  PyObject { handle: foreign_python_operated(op, a.handle, b.handle) }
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
    operated(7, self, self)
  }
}

/// `__str__`.
impl Display for PyObject {
  fn to_string(self) -> String {
    match foreign_python_str(self.handle) {
      Ok(s) => s,
      Err(e) => "<" + e.message + ">",
    }
  }
}
