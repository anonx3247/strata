// A small C++ library that throws, and its C wrapper: each entry catches
// every exception and returns a status (0 for success), the value through
// `value` and the exception's text through `message`. The text is owned
// here, one per thread, until that thread's next failing call.
#include <cmath>
#include <cstdint>
#include <new>
#include <stdexcept>
#include <string>
#include <vector>

namespace lab {

struct Vector {
  std::vector<double> items;
};

long live_vectors = 0;

double root(double x) {
  if (x < 0) throw std::domain_error("root of a negative number: " + std::to_string(x));
  return std::sqrt(x);
}

int64_t parse(const std::string &text) {
  size_t used = 0;
  long long n = std::stoll(text, &used);
  if (used != text.size()) throw std::invalid_argument("not a whole number: " + text);
  return n;
}

Vector *make(int64_t n) {
  if (n < 0) throw std::length_error("a vector of negative length");
  if (n > (int64_t(1) << 40)) throw std::bad_alloc();
  auto *v = new Vector{std::vector<double>(size_t(n), 0.0)};
  live_vectors++;
  return v;
}

}  // namespace lab

namespace {

thread_local std::string last_message;

int32_t failed(int32_t code, const char *what, const char **message) {
  last_message = what;
  *message = last_message.c_str();
  return code;
}

template <class Body>
int32_t guarded(const char **message, Body body) {
  try {
    body();
    return 0;
  } catch (const std::invalid_argument &e) {
    return failed(2, e.what(), message);
  } catch (const std::out_of_range &e) {
    return failed(3, e.what(), message);
  } catch (const std::bad_alloc &e) {
    return failed(4, e.what(), message);
  } catch (const std::exception &e) {
    return failed(1, e.what(), message);
  } catch (...) {
    return failed(1, "an exception that isn't a std::exception", message);
  }
}

}  // namespace

extern "C" {

int32_t lab_root(double x, double *value, const char **message) {
  return guarded(message, [&] { *value = lab::root(x); });
}

int32_t lab_parse(const char *text, int64_t *value, const char **message) {
  return guarded(message, [&] { *value = lab::parse(text); });
}

int32_t lab_vector(int64_t n, lab::Vector **value, const char **message) {
  return guarded(message, [&] { *value = lab::make(n); });
}

int32_t lab_vector_at(lab::Vector *v, int64_t i, double *value, const char **message) {
  return guarded(message, [&] { *value = v->items.at(size_t(i)); });
}

int32_t lab_vector_set(lab::Vector *v, int64_t i, double x, const char **message) {
  return guarded(message, [&] { v->items.at(size_t(i)) = x; });
}

int32_t lab_throw_anything(const char **message) {
  return guarded(message, [&] { throw 42; });
}

void lab_vector_free(lab::Vector *v) {
  delete v;
  lab::live_vectors--;
}

int64_t lab_live_vectors(void) { return lab::live_vectors; }

}
