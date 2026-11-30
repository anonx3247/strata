use torch

from std.process use Process

fn shown(r: Result[List[Float], ForeignError]) -> String {
  match r {
    Ok(xs) => to_string(xs),
    Err(e) => "error " + to_string(e.code) + ": " + first_line(e.message),
  }
}

fn first_line(s: String) -> String {
  match lines(s) {
    [x, ..] => x,
    [] => s,
  }
}

/// relu(a @ b + c), summed by rows, on `device`.
fn computed(device: torch.Device) -> Result[List[Float], ForeignError] {
  a := torch.tensor([1.0, 2.0, 3.0, 4.0, 5.0, 6.0], [2, 3], device)!
  b := torch.tensor([1.0, 0.0, -1.0, 1.0, 0.5, -2.0], [3, 2], device)!
  c := torch.tensor([-1.0, 1.0, -1.0, 1.0], [2, 2], device)!
  product := torch.matmul(a, b)!
  r := torch.relu(torch.add(product, c)!)!
  torch.elements(torch.sum_dim_int_list(r, Some([1]))!)
}

/// A linear layer, with and without its bias.
fn layer(device: torch.Device) -> Result[List[Float], ForeignError] {
  x := torch.tensor([1.0, 2.0], [1, 2], device)!
  w := torch.tensor([1.0, 1.0, 2.0, -1.0, 0.0, 3.0], [3, 2], device)!
  bias := torch.tensor([10.0, 20.0, 30.0], [3], device)!
  with_bias := torch.linear_with(x, w, Some(bias))!
  without := torch.linear(x, w)!
  torch.elements(torch.add(with_bias, without)!)
}

fn mismatched(device: torch.Device) -> Result[List[Float], ForeignError] {
  a := torch.tensor([1.0, 2.0, 3.0, 4.0, 5.0, 6.0], [2, 3], device)!
  torch.elements(torch.matmul(a, a)!)
}

fn reshaped() -> Result[List[Float], ForeignError] {
  a := torch.tensor([1.0, 2.0, 3.0, 4.0, 5.0, 6.0], [2, 3], torch.Cpu)!
  ok := torch.reshape(a, [3, 2])!
  torch.elements(torch.reshape(ok, [4, 2])!)
}

/// `n` additions of two one-element tensors, each result dropped at once.
fn added(n: Int) -> Result[List[Float], ForeignError] {
  a := torch.tensor([1.0], [1], torch.Cpu)!
  b := torch.tensor([2.0], [1], torch.Cpu)!
  mut i := 0
  while i < n {
    _ := torch.add(a, b)!
    i += 1
  }
  torch.elements(torch.add(a, b)!)
}

fn main(process: Process) {
  match process.var("TORCH_ADDS") {
    Some(text) => {
      n := parse_int(text) or 0
      print(shown(added(n)))
      print(torch.live_tensors())
      return
    },
    None => (),
  }
  print(shown(computed(torch.Cpu)))
  print(shown(computed(torch.Mps)))
  print(shown(layer(torch.Cpu)))
  print(shown(layer(torch.Mps)))
  print(shown(mismatched(torch.Cpu)))
  print(shown(mismatched(torch.Mps)))
  print(shown(reshaped()))
  print(torch.live_tensors())
}
