# The same N calls in Python itself: MODE=add or numpy.mean.
import os, numpy as np
n = int(os.environ.get("N", "0")); adding = os.environ.get("MODE") == "add"
a = np.array([1.0, 2.0, 3.0]); x = 1.5; total = 0.0
for _ in range(n):
    total += (x + x) if adding else float(np.mean(a))
print(total)
