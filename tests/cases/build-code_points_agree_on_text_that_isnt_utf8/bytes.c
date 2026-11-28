// Text that isn't UTF-8, as C may hand back: a continuation byte first, an
// overlong form, a cut three-byte form, a lead byte past U+10FFFF, then "a"
// with a stray continuation byte.
const char *not_utf8(void) { return "\x80" "b" "\xC0\x80" "\xE2\x82" "\xF8\x88\x80\x80" "a\x80"; }
