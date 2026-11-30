// NumPy arrays and a scikit-learn model as foreign objects, in the embedded
// interpreter: methods, attributes read as methods, operators through core's
// traits, and every Python object released when its last holder lets go.

from numpy use Numpy

from sklearn use Sklearn

from python use PythonError, Python, rows, floats

fn main(np: Numpy, sk: Sklearn, py: Python) {
  match arrays(np) {
    Ok(_) => (),
    Err(e) => print(f"error: {e.message}"),
  }
  match fitted(sk) {
    Ok(_) => (),
    Err(e) => print(f"error: {e.message}"),
  }
  print(f"Python objects held: {py.live()}")
}

fn arrays(np: Numpy) -> Result[(), PythonError] {
  a := np.array(floats([1.0, 2.0, 3.0]))!
  b := np.array(floats([10.0, 20.0, 30.0]))!
  c := a + b * a
  print(f"a + b * a = {c}")
  print(f"mean {np.mean(c)!}, std {np.std(c)!.float()!}")
  print(f"as Strata floats: {(c - a).floats()!}")
  print(f"a @ b = {np.dot(a, b)!}")
  match np.reshape(a, floats([2.0, 2.0])) {
    Ok(r) => print(f"reshaped? {r}"),
    Err(e) => print(f"np.reshape raised {first_line(e.message)}"),
  }
  Ok(())
}

fn fitted(sk: Sklearn) -> Result[(), PythonError] {
  model := sk.linear_regression()!
  _ := model.fit(rows([[1.0], [2.0], [3.0], [4.0]]), floats([3.0, 5.0, 7.0, 9.0]))!
  print(f"slope {model.coef_()!}, intercept {model.intercept_()!.float()!}")
  print(f"predicted at 10: {model.predict(rows([[10.0]]))!.floats()!}")
  match model.predict("not rows") {
    Ok(p) => print(f"predicted {p}"),
    Err(e) => print(f"predict raised {first_line(e.message)}"),
  }
  Ok(())
}

fn first_line(s: String) -> String {
  match lines(s) {
    [first, ..] => first,
    [] => s,
  }
}
