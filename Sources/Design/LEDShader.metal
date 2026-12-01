#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Pannello di LED quadrati disegnato tutto dalla scheda grafica.
// Ogni pixel dello schermo capisce a quale LED appartiene e se cade nella luce o nella fessura;
// il colore del LED segue le stesse onde di prima (somme di seni), con i colori della copertina.
// I calcoli sono identici per tutti i pixel dello stesso LED: i quadratini restano netti.

[[ stitchable ]] half4 ledField(float2 position, half4 currentColor,
                                float scale, float pitch, float square,
                                float time, float level,
                                half4 c0, half4 c1, half4 c2, half4 c3,
                                float2 size, float2 glint, float glintOn) {
    // Pixel reali dello schermo (es. 3 per punto su iPhone Pro).
    float2 px = floor(position * scale);
    float2 cell = floor(px / pitch);
    float2 inside = px - cell * pitch;
    half4 panel = half4(13.0h / 255.0h, 10.0h / 255.0h, 16.0h / 255.0h, 1.0h);
    if (inside.x >= square || inside.y >= square) {
        return panel;
    }

    // Onde: un'unità ogni 9 LED circa.
    float x = cell.x / 9.0;
    float y = cell.y / 9.0;
    float t = time * 0.7;
    float a = sin(x * 1.3 + t);
    float b = sin(y * 1.1 - t * 0.8);
    float diagonal = sin(x * 0.7 + t * 0.6 + y * 0.7);
    float2 d = float2(x - 3.0, y - 5.0);
    float radial = sin(length(d) * 1.2 - t);
    float n = a + b + diagonal + radial;

    float q = (n + 4.0) * 0.125;
    float boost = (0.6 + 0.7 * level) * 1.3;
    float v = min(q * q * (0.55 + 0.45 * q) * boost, 1.0);

    float p = fmod(n * 0.55 + t * 0.2, 4.0);
    if (p < 0.0) { p += 4.0; }
    int i = int(p);
    float f = p - float(i);
    float smooth = f * f * (3.0 - 2.0 * f);
    half4 colors[4] = { c0, c1, c2, c3 };
    half3 from = colors[i & 3].rgb;
    half3 to = colors[(i + 1) & 3].rgb;
    half3 lit = mix(from, to, half(smooth));

    half3 off = half3(28.0h / 255.0h, 23.0h / 255.0h, 32.0h / 255.0h);
    half3 color = off + (lit - off) * half(v);

    // Riflesso: una luce morbida che scivola sul pannello quando inclini il telefono.
    if (glintOn > 0.0) {
        float2 center = float2(0.5 + glint.x * 0.45, 0.3 + glint.y * 0.35) * size;
        float2 ledCenter = (cell * pitch + square * 0.5) / scale;
        float r = max(size.x, 1.0) * 0.55;
        float g = exp(-dot(ledCenter - center, ledCenter - center) / (r * r)) * glintOn;
        color += half3(half(g * 0.16)) * (half(0.35) + half(0.65) * half(v));
    }
    return half4(min(color, half3(1.0h)), 1.0h);
}
