#include <stdint.h>

// Bytes that aren't UTF-8, as C may hand back: spaces then continuation
// bytes, a four-byte lead cut at the end, a lone four-byte lead.
const char *not_utf8(int64_t which) { return which == 0 ? " \x80\x80" : which == 1 ? "ab\xF0" : "\xF0"; }
