// mini: a small C++ tensor library with the shape of ATen's API (Tensor,
// Scalar, IntArrayRef, OptionalIntArrayRef, ScalarType), which throws on
// bad shapes. tools/bindings binds it from mini.yaml.
#pragma once
#include <cstdint>
#include <optional>
#include <stdexcept>
#include <string>
#include <vector>

namespace mini {

struct Tensor {
  std::vector<int64_t> shape;
  std::vector<double> data;
};

struct Scalar {
  double value;
  Scalar(double v) : value(v) {}
};

struct IntArrayRef {
  const int64_t *items;
  size_t count;
  IntArrayRef(const int64_t *p, size_t n) : items(p), count(n) {}
  std::vector<int64_t> vector() const { return std::vector<int64_t>(items, items + count); }
};

struct OptionalIntArrayRef {
  std::optional<IntArrayRef> value;
  OptionalIntArrayRef() {}
  OptionalIntArrayRef(IntArrayRef v) : value(v) {}
};

enum class ScalarType : int8_t { Long = 4, Float = 6, Double = 7 };

inline int64_t numel(const std::vector<int64_t> &shape) {
  int64_t n = 1;
  for (int64_t d : shape) {
    if (d < 0) throw std::invalid_argument("negative dimension " + std::to_string(d));
    n *= d;
  }
  return n;
}

inline std::string shown(const std::vector<int64_t> &shape) {
  std::string s = "[";
  for (size_t i = 0; i < shape.size(); i++) s += (i ? ", " : "") + std::to_string(shape[i]);
  return s + "]";
}

inline Tensor full(IntArrayRef size, Scalar fill_value) {
  auto shape = size.vector();
  return Tensor{shape, std::vector<double>(size_t(numel(shape)), fill_value.value)};
}

inline Tensor add(const Tensor &a, const Tensor &b, Scalar alpha) {
  if (a.shape != b.shape)
    throw std::invalid_argument("add: shapes " + shown(a.shape) + " and " + shown(b.shape) + " differ");
  Tensor r = a;
  for (size_t i = 0; i < r.data.size(); i++) r.data[i] += alpha.value * b.data[i];
  return r;
}

inline Tensor relu(const Tensor &a) {
  Tensor r = a;
  for (double &x : r.data) x = x < 0 ? 0 : x;
  return r;
}

inline Tensor sum(const Tensor &a, std::optional<ScalarType> dtype) {
  double s = 0;
  for (double x : a.data) s += x;
  if (dtype && *dtype == ScalarType::Long) s = double(int64_t(s));
  return Tensor{{}, {s}};
}

inline Tensor sum(const Tensor &a, OptionalIntArrayRef dim, bool keepdim, std::optional<ScalarType> dtype) {
  if (!dim.value) return sum(a, dtype);
  if (dim.value->count != 1 || a.shape.size() != 2 || dim.value->items[0] != 1)
    throw std::out_of_range("mini's sum over dimensions sums only dimension 1 of a matrix");
  int64_t rows = a.shape[0], columns = a.shape[1];
  Tensor r{keepdim ? std::vector<int64_t>{rows, 1} : std::vector<int64_t>{rows}, std::vector<double>(size_t(rows), 0)};
  for (int64_t i = 0; i < rows; i++)
    for (int64_t j = 0; j < columns; j++) r.data[size_t(i)] += a.data[size_t(i * columns + j)];
  return r;
}

inline Tensor reshape(const Tensor &a, IntArrayRef shape) {
  auto s = shape.vector();
  if (numel(s) != int64_t(a.data.size()))
    throw std::invalid_argument("reshape: shape " + shown(s) + " is invalid for " + std::to_string(a.data.size()) + " elements");
  return Tensor{s, a.data};
}

inline Tensor scaled(const Tensor &a, std::optional<Tensor> weight, double factor) {
  Tensor r = a;
  if (weight && weight->shape != a.shape) throw std::invalid_argument("scaled: the weight's shape differs");
  for (size_t i = 0; i < r.data.size(); i++) r.data[i] *= factor * (weight ? weight->data[i] : 1.0);
  return r;
}

}  // namespace mini
