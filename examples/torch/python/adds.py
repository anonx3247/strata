# `n` additions of two one-element tensors, as examples/torch/bindings/libtorch
# makes them from Strata (TORCH_ADDS=n).
import sys
import torch

n = int(sys.argv[1])
a = torch.tensor([1.0], dtype=torch.float64)
b = torch.tensor([2.0], dtype=torch.float64)
for _ in range(n):
    torch.add(a, b)
print(torch.add(a, b).tolist())
