# The same N calls in Python itself: MODE=add (x + x of 1-element arrays) or numpy.mean.
import os, numpy as np
n = int(os.environ.get("N", "0")); adding = os.environ.get("MODE") == "add"
a = np.array([1.0, 2.0, 3.0]); x = np.array([1.5]); total = 0.0
for _ in range(n):
    total += float((x + x)[0]) if adding else float(np.mean(a))
print(total)
