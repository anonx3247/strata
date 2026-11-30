// The entries every generated module declares, for mini: tensors made from
// and read into C arrays, moved between devices (mini has only the CPU),
// counted and freed.
#pragma once
#include <atomic>
#include <cstring>
#include "guarded.h"
#include "mini.h"

namespace mini {
inline std::atomic<int64_t> live_tensors{0};
}

extern "C" {

inline mini::Tensor *st_tensor_made(mini::Tensor t) {
  mini::live_tensors++;
  return new mini::Tensor(std::move(t));
}

void st_tensor_free(mini::Tensor *t) {
  delete t;
  mini::live_tensors--;
}

int64_t st_tensor_live(void) { return mini::live_tensors; }

int32_t st_tensor_from_floats(const double *data, int64_t n, const int64_t *shape, int64_t rank, int32_t device, mini::Tensor **value, const char **message) {
  return guarded(message, [&] {
    if (device != 0) throw std::invalid_argument("mini has only the CPU");
    std::vector<int64_t> s(shape, shape + rank);
    if (mini::numel(s) != n) throw std::invalid_argument("shape " + mini::shown(s) + " is invalid for " + std::to_string(n) + " elements");
    *value = st_tensor_made(mini::Tensor{s, std::vector<double>(data, data + n)});
  });
}

int32_t st_tensor_read(mini::Tensor *t, double *out, int64_t n, const char **message) {
  return guarded(message, [&] {
    if (int64_t(t->data.size()) > n) throw std::out_of_range("no room for the elements");
    std::memcpy(out, t->data.data(), t->data.size() * sizeof(double));
  });
}

int64_t st_tensor_numel(mini::Tensor *t) { return int64_t(t->data.size()); }

int32_t st_tensor_to(mini::Tensor *t, int32_t device, mini::Tensor **value, const char **message) {
  return guarded(message, [&] {
    if (device != 0) throw std::invalid_argument("mini has only the CPU");
    *value = st_tensor_made(*t);
  });
}
}
