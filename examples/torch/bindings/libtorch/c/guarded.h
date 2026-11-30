// What every generated wrapper uses: `guarded` runs a body, catching every
// C++ exception, and returns 0, or a code with the exception's text in
// `message` (owned here, one per thread, until the thread's next failure).
#pragma once
#include <cstdint>
#include <exception>
#include <new>
#include <stdexcept>
#include <string>

namespace bindings {
inline thread_local std::string last_message;
inline int32_t failed(int32_t code, const char *what, const char **message) {
  last_message = what;
  *message = last_message.c_str();
  return code;
}
}  // namespace bindings

template <class Body>
int32_t guarded(const char **message, Body body) {
  try {
    body();
    return 0;
  } catch (const std::invalid_argument &e) {
    return bindings::failed(2, e.what(), message);
  } catch (const std::out_of_range &e) {
    return bindings::failed(3, e.what(), message);
  } catch (const std::bad_alloc &e) {
    return bindings::failed(4, e.what(), message);
  } catch (const std::exception &e) {
    return bindings::failed(1, e.what(), message);
  } catch (...) {
    return bindings::failed(1, "an exception that isn't a std::exception", message);
  }
}
