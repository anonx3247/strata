// N Python calls through the bindings: `a + b` of two floats (MODE=add, an
// operator through core's `Add`), or `numpy.mean` of a 3-element array.

from std.process use Process

from numpy use Numpy

from python use Python, PythonError, ToPython, floats

fn main(process: Process, np: Numpy, py: Python) {
  n := parse_int(process.var("N") ?? "0") ?? 0
  adding := (process.var("MODE") ?? "") == "add"
  match run(np, n, adding) {
    Ok(x) => print(x),
    Err(e) => print(e.message),
  }
  print(f"held {py.live()}")
}

fn run(np: Numpy, n: Int, adding: Bool) -> Result[Float, PythonError] {
  a := np.array(floats([1.0, 2.0, 3.0]))!
  x := 1.5.to_python()
  mut total := 0.0
  for _ in 0..n {
    total = total + if adding {
      (x + x).float()!
    } else {
      np.mean(a)!.float()!
    }
  }
  Ok(total)
}
