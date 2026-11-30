import time, statistics, numpy as np
import torch
def median_time(f, repeats):
    ts = []
    for _ in range(repeats):
        t = time.perf_counter(); f(); ts.append(time.perf_counter() - t)
    return statistics.median(ts)
for n in [64, 512, 2048]:
    a = (np.arange(n * n) % 7 - 3.0).reshape(n, n)
    b = a.copy()
    r = 21 if n < 2048 else 5
    t = median_time(lambda: a @ b, r)
    print(f"numpy float64 {n}: {t*1e6:.0f} us")
    ta = torch.from_numpy(a).float().to("mps"); tb = ta.clone()
    torch.mps.synchronize()
    def run():
        c = ta @ tb
        torch.mps.synchronize()
    run()
    t = median_time(run, r)
    print(f"torch mps float32 {n}: {t*1e6:.0f} us")
    ca = torch.from_numpy(a); cb = ca.clone()
    t = median_time(lambda: ca @ cb, r)
    print(f"torch cpu float64 {n}: {t*1e6:.0f} us")
print(np.__version__, torch.__version__)
np.show_config() if False else None
