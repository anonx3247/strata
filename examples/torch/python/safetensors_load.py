# Loads a safetensors file into memory with Python's loader, as
# examples/torch/safetensors's `main load FILE` does: numpy arrays or torch
# tensors, every byte read (not left mapped).
import sys

kind, path = sys.argv[1], sys.argv[2]
if kind == "numpy":
    from safetensors.numpy import load_file
    tensors = load_file(path)
    total = sum(int(t.nbytes) for t in tensors.values())
else:
    from safetensors.torch import load_file
    tensors = load_file(path)
    total = sum(t.numel() * t.element_size() for t in tensors.values())
    # load_file maps the file; touch every page so the bytes are in memory
    s = sum(float(t.view(-1)[:: 1024].sum()) for t in tensors.values())
print(len(tensors), "tensors", total, "bytes")
