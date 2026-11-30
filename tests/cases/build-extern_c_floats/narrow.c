float scale32(float x, float k) { return x * k; }
_Float16 add16(_Float16 a, _Float16 b) { return a + b; }
__bf16 widen_round(__bf16 x) { return (__bf16)((float)x * 2.0f); }
