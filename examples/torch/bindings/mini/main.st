use torch

fn shown(r: Result[List[Float], ForeignError]) -> String {
  match r {
    Ok(xs) => to_string(xs),
    Err(e) => "error " + to_string(e.code) + ": " + e.message,
  }
}

fn computed() -> Result[List[Float], ForeignError] {
  a := torch.tensor([1.0, -2.0, 3.0, -4.0, 5.0, -6.0], [2, 3], torch.Cpu)!
  b := torch.full([2, 3], 0.5)!
  c := torch.add_with(a, b, 2.0)!
  r := torch.relu(c)!
  rows := torch.sum_dim_int_list(r, Some([1]))!
  torch.elements(rows)
}

fn mismatched() -> Result[List[Float], ForeignError] {
  a := torch.full([2, 3], 1.0)!
  b := torch.full([3, 2], 1.0)!
  torch.elements(torch.add(a, b)!)
}

fn reshaped() -> Result[List[Float], ForeignError] {
  a := torch.full([2, 3], 1.0)!
  torch.elements(torch.reshape(a, [4, 2])!)
}

fn weighted() -> Result[List[Float], ForeignError] {
  a := torch.tensor([1.0, 2.0, 3.0], [3], torch.Cpu)!
  w := torch.tensor([10.0, 20.0, 30.0], [3], torch.Cpu)!
  once := torch.scaled_with(a, Some(w), 0.5)!
  twice := torch.scaled_with(once, None, 2.0)!
  torch.elements(torch.sum(twice)!)
}

fn main() {
  print(shown(computed()))
  print(shown(mismatched()))
  print(shown(reshaped()))
  print(shown(weighted()))
  print(torch.live_tensors())
}
