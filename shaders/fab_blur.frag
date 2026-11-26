#include <flutter/runtime_effect.glsl>

// Flutter 3.44/3.45 store GLES render-to-texture content bottom-up and need a
// manual Y flip. 3.46+ store it top-down on every backend. The engine defines
// IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED once the flip is gone.
#if defined(IMPELLER_TARGET_OPENGLES) && \
    !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
#define FAB_BLUR_FLIP_SAMPLE_Y 1
#endif

// One axis of a separable gaussian blur whose sigma follows a vertical
// gradient. The shader is used as an ImageFilter on a BackdropFilter, so the
// engine binds the captured backdrop to uTexture and sets uSize.
//
// The gradient is normalised over the widget's own rectangle because the bound
// texture is the whole screen, not the widget.

uniform vec2 uSize;           // 0,1  bound texture size, device px (engine-set)
uniform float uMaxSigma;      // 2    sigma at the strong edge, device px
uniform float uFalloff;       // 3    gradient gamma
uniform float uDirection;     // 4    strong edge: 0 top, 1 bottom
uniform float uAxis;          // 5    blur axis: 0 horizontal, 1 vertical
uniform vec2 uRegionOrigin;   // 6,7  region top-left, device px
uniform vec2 uRegionSize;     // 8,9  region size, device px
uniform sampler2D uTexture;   //      backdrop (pass 1) or pass-1 output

out vec4 fragColor;

// Taps per side. The stride grows with sigma so the kernel always covers
// about three standard deviations, and bilinear sampling fills the gaps.
const int kHalf = 20;

void main() {
  vec2 rn = clamp(
      (FlutterFragCoord().xy - uRegionOrigin) / max(uRegionSize, vec2(1.0)),
      0.0,
      1.0);
  float g = (uDirection < 0.5) ? (1.0 - rn.y) : rn.y;
  float sigma = uMaxSigma * pow(g, uFalloff);

  vec2 uv = FlutterFragCoord().xy / uSize;
#ifdef FAB_BLUR_FLIP_SAMPLE_Y
  uv.y = 1.0 - uv.y;
#endif

  vec4 centerTap = texture(uTexture, uv);

  if (sigma < 0.5) {
    fragColor = centerTap;
  } else {
    vec2 axis = (uAxis < 0.5)
        ? vec2(1.0 / uSize.x, 0.0)
        : vec2(0.0, 1.0 / uSize.y);
    float stride = max(1.0, 3.0 * sigma / float(kHalf));
    float inv2s2 = 1.0 / (2.0 * sigma * sigma);
    float g1 = exp(-stride * stride * inv2s2);
    float g2 = g1 * g1;

    vec4 acc = centerTap;
    float wsum = 1.0;
    float w = 1.0;
    for (int i = 1; i <= kHalf; i++) {
      float d = float(i) * stride;
      if (d > 3.0 * sigma) break;
      w *= g1;
      g1 *= g2;
      vec2 off = axis * d;
      vec2 sp = uv + off;
      vec2 sm = uv - off;
      float ip =
          step(0.0, sp.x) * step(sp.x, 1.0) * step(0.0, sp.y) * step(sp.y, 1.0);
      float im =
          step(0.0, sm.x) * step(sm.x, 1.0) * step(0.0, sm.y) * step(sm.y, 1.0);
      acc += texture(uTexture, clamp(sp, 0.0, 1.0)) * (w * ip);
      acc += texture(uTexture, clamp(sm, 0.0, 1.0)) * (w * im);
      wsum += w * ip + w * im;
    }

    fragColor = acc / wsum;
  }
}
