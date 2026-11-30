// Made by strata for a Python binding: the embedded interpreter's entries.
// Each entry takes the GIL, so any thread may call; errors come back as
// (status, message), the message this thread's until its next failure.
#include <Python.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static pthread_once_t started = PTHREAD_ONCE_INIT;
static _Thread_local char *kept;
static atomic_long live;

static void start(void) {
  Py_InitializeEx(0);
  PyObject *path = PySys_GetObject("path");
  PyObject *site = PyUnicode_FromString(STRATA_SITE_PACKAGES);
  PyList_Insert(path, 0, site);
  Py_DECREF(site);
  PyEval_SaveThread();
}

#define ENTER pthread_once(&started, start); PyGILState_STATE gil = PyGILState_Ensure();
#define LEAVE PyGILState_Release(gil);

static int32_t failed(const char **message) {
  PyObject *e = PyErr_GetRaisedException();
  PyObject *s = e ? PyObject_Str(e) : NULL;
  const char *text = s ? PyUnicode_AsUTF8(s) : NULL;
  free(kept);
  if (asprintf(&kept, "%s: %s", e ? Py_TYPE(e)->tp_name : "Error", text ? text : "") < 0) kept = NULL;
  Py_XDECREF(s);
  Py_XDECREF(e);
  PyErr_Clear();
  *message = kept ? kept : "Error";
  return 1;
}

static int32_t made(PyObject *o, PyObject **value, const char **message) {
  if (!o) return failed(message);
  atomic_fetch_add(&live, 1);
  *value = o;
  return 0;
}

int64_t foreign_python_live(void) { return atomic_load(&live); }

void foreign_python_release(PyObject *o) {
  ENTER
  atomic_fetch_sub(&live, 1);
  Py_DECREF(o);
  LEAVE
}

int32_t foreign_python_import(const char *name, PyObject **value, const char **message) {
  ENTER
  int32_t r = made(PyImport_ImportModule(name), value, message);
  LEAVE
  return r;
}

int32_t foreign_python_get(PyObject *o, const char *name, PyObject **value, const char **message) {
  ENTER
  int32_t r = made(PyObject_GetAttrString(o, name), value, message);
  LEAVE
  return r;
}

int32_t foreign_python_set(PyObject *o, const char *name, PyObject *v, const char **message) {
  ENTER
  int32_t r = PyObject_SetAttrString(o, name, v) == 0 ? 0 : failed(message);
  LEAVE
  return r;
}

// `o.name(*arguments)`, the arguments a tuple (NULL: none).
int32_t foreign_python_call_method(PyObject *o, const char *name, PyObject *arguments, PyObject **value, const char **message) {
  ENTER
  PyObject *f = PyObject_GetAttrString(o, name);
  int32_t r;
  if (!f) {
    r = failed(message);
  } else {
    r = made(PyObject_Call(f, arguments ? arguments : PyTuple_New(0), NULL), value, message);
    Py_DECREF(f);
  }
  LEAVE
  return r;
}

int32_t foreign_python_call(PyObject *f, PyObject *arguments, PyObject **value, const char **message) {
  ENTER
  int32_t r = made(PyObject_Call(f, arguments, NULL), value, message);
  LEAVE
  return r;
}

PyObject *foreign_python_tuple(int64_t n) {
  ENTER
  PyObject *t = PyTuple_New(n);
  for (int64_t i = 0; i < n; i++) PyTuple_SET_ITEM(t, i, Py_NewRef(Py_None));
  atomic_fetch_add(&live, 1);
  LEAVE
  return t;
}

void foreign_python_tuple_set(PyObject *t, int64_t i, PyObject *item) {
  ENTER
  if (i >= 0 && i < PyTuple_GET_SIZE(t)) {
    PyObject *old = PyTuple_GET_ITEM(t, i);
    PyTuple_SET_ITEM(t, i, Py_NewRef(item));
    Py_DECREF(old);
  }
  LEAVE
}

PyObject *foreign_python_float(double x) {
  ENTER
  PyObject *o = PyFloat_FromDouble(x);
  atomic_fetch_add(&live, 1);
  LEAVE
  return o;
}

PyObject *foreign_python_int(int64_t x) {
  ENTER
  PyObject *o = PyLong_FromLongLong(x);
  atomic_fetch_add(&live, 1);
  LEAVE
  return o;
}

PyObject *foreign_python_text(const char *s) {
  ENTER
  PyObject *o = PyUnicode_FromString(s);
  atomic_fetch_add(&live, 1);
  LEAVE
  return o;
}

// A list of `n` floats, copied.
PyObject *foreign_python_floats(const double *xs, int64_t n) {
  ENTER
  PyObject *l = PyList_New(n);
  for (int64_t i = 0; i < n; i++) PyList_SET_ITEM(l, i, PyFloat_FromDouble(xs[i]));
  atomic_fetch_add(&live, 1);
  LEAVE
  return l;
}

// The object's numbers through the buffer protocol (a NumPy array of
// float64, C order), copied into `out`, which holds `n`; the count.
int32_t foreign_python_read_floats(PyObject *o, double *out, int64_t n, int64_t *value, const char **message) {
  ENTER
  Py_buffer view;
  int32_t r = 0;
  if (PyObject_GetBuffer(o, &view, PyBUF_C_CONTIGUOUS | PyBUF_FORMAT) != 0) {
    r = failed(message);
  } else {
    if (!view.format || strcmp(view.format, "d") != 0) {
      PyErr_SetString(PyExc_TypeError, "not a buffer of float64");
      r = failed(message);
    } else {
      int64_t count = view.len / 8;
      memcpy(out, view.buf, (size_t)(count < n ? count : n) * 8);
      *value = count;
    }
    PyBuffer_Release(&view);
  }
  LEAVE
  return r;
}

int32_t foreign_python_as_float(PyObject *o, double *value, const char **message) {
  ENTER
  double x = PyFloat_AsDouble(o);
  int32_t r = (x == -1.0 && PyErr_Occurred()) ? failed(message) : (*value = x, 0);
  LEAVE
  return r;
}

int32_t foreign_python_as_int(PyObject *o, int64_t *value, const char **message) {
  ENTER
  long long x = PyLong_AsLongLong(o);
  int32_t r = (x == -1 && PyErr_Occurred()) ? failed(message) : (*value = x, 0);
  LEAVE
  return r;
}

// str(o), copied by the caller at once.
int32_t foreign_python_str(PyObject *o, const char **value, const char **message) {
  ENTER
  PyObject *s = PyObject_Str(o);
  int32_t r;
  if (!s) {
    r = failed(message);
  } else {
    free(kept);
    kept = strdup(PyUnicode_AsUTF8(s));
    *value = kept;
    Py_DECREF(s);
    r = 0;
  }
  LEAVE
  return r;
}

int32_t foreign_python_len(PyObject *o, int64_t *value, const char **message) {
  ENTER
  Py_ssize_t n = PyObject_Length(o);
  int32_t r = n < 0 ? failed(message) : (*value = n, 0);
  LEAVE
  return r;
}

int32_t foreign_python_item(PyObject *o, int64_t i, PyObject **value, const char **message) {
  ENTER
  PyObject *k = PyLong_FromLongLong(i);
  int32_t r = made(PyObject_GetItem(o, k), value, message);
  Py_DECREF(k);
  LEAVE
  return r;
}

// a OP b: 0 +, 1 -, 2 *, 3 /, 4 %, 5 **, 6 @.
int32_t foreign_python_binary(int32_t op, PyObject *a, PyObject *b, PyObject **value, const char **message) {
  ENTER
  PyObject *o = NULL;
  switch (op) {
    case 0: o = PyNumber_Add(a, b); break;
    case 1: o = PyNumber_Subtract(a, b); break;
    case 2: o = PyNumber_Multiply(a, b); break;
    case 3: o = PyNumber_TrueDivide(a, b); break;
    case 4: o = PyNumber_Remainder(a, b); break;
    case 5: o = PyNumber_Power(a, b, Py_None); break;
    case 6: o = PyNumber_MatrixMultiply(a, b); break;
    default: PyErr_SetString(PyExc_ValueError, "no such operator");
  }
  int32_t r = made(o, value, message);
  LEAVE
  return r;
}

int32_t foreign_python_negative(PyObject *a, PyObject **value, const char **message) {
  ENTER
  int32_t r = made(PyNumber_Negative(a), value, message);
  LEAVE
  return r;
}

// a OP b compared, as Python's truth of the result: Py_LT 0 … Py_GE 5.
int32_t foreign_python_compare(PyObject *a, PyObject *b, int32_t op, bool *value, const char **message) {
  ENTER
  int t = PyObject_RichCompareBool(a, b, op);
  int32_t r = t < 0 ? failed(message) : (*value = t == 1, 0);
  LEAVE
  return r;
}

bool foreign_python_same(PyObject *a, PyObject *b) { return a == b; }

// a OP b, for core's operator traits, which give no Result: an exception
// raised ends the program with Python's message.
PyObject *foreign_python_operated(int32_t op, PyObject *a, PyObject *b) {
  PyObject *value = NULL;
  const char *message = NULL;
  if (op == 7 ? foreign_python_negative(a, &value, &message) : foreign_python_binary(op, a, b, &value, &message)) {
    fprintf(stderr, "a Python exception in an operator: %s\n", message);
    exit(1);
  }
  return value;
}
