// The entries every generated module declares, for libtorch: tensors made
// from and read into C arrays of doubles, moved to the CPU or the Mac's GPU
// (MPS, in float32: it has no float64), counted and freed.
#pragma once
#include <ATen/ATen.h>
#include <atomic>
#include <cstring>
#include "guarded.h"

inline std::atomic<int64_t> live_tensors{0};

inline at::Tensor *st_tensor_made(at::Tensor t) {
  live_tensors++;
  return new at::Tensor(std::move(t));
}

inline at::Tensor on_device(const at::Tensor &t, int32_t device) {
  if (device == 0) return t.to(at::kCPU);
  if (device == 1) return t.to(at::kFloat).to(at::kMPS);
  throw std::invalid_argument("no device " + std::to_string(device));
}

extern "C" {

void st_tensor_free(at::Tensor *t) {
  delete t;
  live_tensors--;
}

int64_t st_tensor_live(void) { return live_tensors; }

int32_t st_tensor_from_floats(const double *data, int64_t n, const int64_t *shape, int64_t rank, int32_t device, at::Tensor **value, const char **message) {
  return guarded(message, [&] {
    at::Tensor flat = at::from_blob(const_cast<double *>(data), {n}, at::kDouble).clone();
    *value = st_tensor_made(on_device(flat.reshape(at::IntArrayRef(shape, size_t(rank))), device));
  });
}

int32_t st_tensor_read(at::Tensor *t, double *out, int64_t n, const char **message) {
  return guarded(message, [&] {
    at::Tensor c = t->to(at::kCPU).to(at::kDouble).contiguous();
    if (c.numel() > n) throw std::out_of_range("no room for the elements");
    std::memcpy(out, c.data_ptr<double>(), size_t(c.numel()) * sizeof(double));
  });
}

int64_t st_tensor_numel(at::Tensor *t) { return t->numel(); }

int32_t st_tensor_to(at::Tensor *t, int32_t device, at::Tensor **value, const char **message) {
  return guarded(message, [&] { *value = st_tensor_made(on_device(*t, device)); });
}
}
