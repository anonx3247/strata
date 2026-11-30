# Files for examples/torch/safetensors, and their checks.
#   write DIR: DIR/small.safetensors (every dtype Strata reads) and
#     DIR/large.safetensors (about 100 MB of float32, as a model's weights)
#   check-roundtrip DIR: DIR/small-back.safetensors, which Strata wrote
#     from small.safetensors, holds the same tensors
#   check-made FILE: the tensors Strata made (`main make FILE`)
import sys
import numpy as np
import torch
from safetensors.numpy import save_file, load_file


def small():
    return {
        "weight": np.arange(12, dtype=np.float32).reshape(3, 4) * np.float32(0.5) - np.float32(1.25),
        "double": np.array([[1.5, -2.25], [1e300, 5e-324]], dtype=np.float64),
        "half": np.array([1.0, -2.0, 0.5], dtype=np.float16),
        "steps": np.array([-(2**62), -1, 0, 7], dtype=np.int64),
        "labels": np.array([3, -4, 5], dtype=np.int32),
        "mask": np.array([[0, 255], [1, 128]], dtype=np.uint8),
        "empty": np.zeros((0, 3), dtype=np.float32),
    }


def large():
    rng = np.random.default_rng(7)
    # 26 layers of 1024x1024 float32: 109 MB
    return {f"layer{i}.weight": rng.standard_normal((1024, 1024), dtype=np.float32) for i in range(26)}


def main():
    command, path = sys.argv[1], sys.argv[2]
    if command == "write":
        save_file(small(), f"{path}/small.safetensors", metadata={"by": "numpy"})
        bf = {"brain": torch.tensor([1.0, -3.0, 0.25], dtype=torch.bfloat16)}
        from safetensors.torch import save_file as save_torch
        save_torch(bf, f"{path}/bf16.safetensors")
        save_file(large(), f"{path}/large.safetensors")
    elif command == "check-roundtrip":
        a = load_file(f"{path}/small.safetensors")
        b = load_file(f"{path}/small-back.safetensors")
        assert list(a) == list(b) or set(a) == set(b), (list(a), list(b))
        for k in a:
            assert a[k].dtype == b[k].dtype and a[k].shape == b[k].shape, k
            assert a[k].tobytes() == b[k].tobytes(), k
        print(f"same {len(a)} tensors")
    elif command == "check-made":
        t = load_file(path)
        for k in sorted(t):
            print(k, t[k].dtype, t[k].shape, t[k].ravel()[:4].tolist())
        assert np.array_equal(t["ramp"], (np.arange(12, dtype=np.float32) * 0.25 - 1).reshape(3, 4))
        assert t["counts"].tolist() == [-2, -1, 0, 1, 9000000000]
        print("as made")


main()
