const char *good(void) { return "caf\xc3\xa9"; }
const char *bad(void) { return "caf\xe9"; }
