// CosmicFilter.fx — tModLoader 1.4.4 Screen/Filter Shader
// Efek: Cosmic / Galaxy Rainbow + Holographic Scanlines + Chromatic Aberration + Twinkling Stars
// Kompatibel dengan HLSL Shader Model 2.0 (ps_2_0) & 3.0 (ps_3_0) serta FNA/MojoShader.
//
// Compile dengan DirectX FXC (Windows SDK):
//   fxc.exe /T fx_2_0 /Fo CosmicFilter.fxc CosmicFilter.fx
// Atau gunakan EasyXnb / fxcompiler (Reach) untuk menghasilkan CosmicFilter.xnb.

sampler uImage0 : register(s0); // Layar game Terraria saat ini
sampler uImage1 : register(s1);
sampler uImage2 : register(s2);
sampler uImage3 : register(s3);

float3 uColor;                  // Warna tint cosmic utama (default diset dari C#)
float3 uSecondaryColor;         // Warna tint cosmic sekunder
float2 uScreenResolution;       // Resolusi layar (mis. 1920 x 1080)
float2 uScreenPosition;         // Posisi kamera dunia
float2 uTargetPosition;         // Posisi target (biasanya pemain/boss)
float2 uDirection;              // Arah (float2 pada ScreenShaderData)
float uOpacity;                 // Opasitas filter (0..1)
float uTime;                    // Waktu berjalan (otomatis bertambah)
float uIntensity;               // Intensitas efek (mis. distorsi chromatic)
float uProgress;                // Progres kustom (0..1)
float2 uImageSize1;
float2 uImageSize2;
float2 uImageSize3;
float2 uImageOffset;
float uSaturation;
float4 uSourceRect;
float2 uZoom;

// Fungsi utama Pixel Shader
float4 CosmicHologram(float4 sampleColor : COLOR0, float2 coords : TEXCOORD0) : COLOR0
{
    // 1. Koordinat relatif ke tengah layar + koreksi rasio aspek
    float2 centered = coords - 0.5;
    float aspect = uScreenResolution.x / max(uScreenResolution.y, 1.0);
    float2 p = float2(centered.x * aspect, centered.y);
    float dist2 = dot(p, p);

    // Mask vignette halus agar pinggir layar lebih terasa kosmik & tengah tetap jelas dibaca
    float vignette = saturate(dist2 * 1.45);
    float edgeAlpha = vignette * uOpacity;

    // 2. Chromatic Aberration (RGB split) halus di tepi layar
    float aberr = (0.0018 + 0.0032 * uIntensity) * edgeAlpha;
    float2 shift = centered * aberr;
    float4 base = tex2D(uImage0, coords);
    float r = tex2D(uImage0, coords + shift).r;
    float b = tex2D(uImage0, coords - shift).b;
    float3 scene = float3(r, base.g, b);

    // 3. Palet Pelangi / Nebula Kosmik Dinamis (tanpa sin/cos berat agar aman di ps_2_0)
    float wave = dot(p, float2(0.75, 0.55)) + dist2 * 0.85 - uTime * 0.14;
    float3 hue = frac(wave + float3(0.0, 0.333333, 0.666667));
    float3 rainbow = saturate(abs(hue * 6.0 - 3.0) - 1.0);
    rainbow = rainbow * rainbow * (3.0 - 2.0 * rainbow); // kurva halus (smoothstep-like)

    // Padukan pelangi dengan warna kustom uColor -> uSecondaryColor dari C#
    float3 tint = lerp(uColor, uSecondaryColor, saturate(coords.y));
    float3 cosmic = lerp(rainbow, tint, 0.38);

    // 4. Holographic Scanlines bergerak halus
    float scanWave = abs(frac(coords.y * (uScreenResolution.y * 0.25) - uTime * 1.25) * 2.0 - 1.0);
    float scanLine = saturate(scanWave * 2.2 - 1.2) * 0.08;

    // 5. Bintang berkedip prosedural (memakai p yang sudah koreksi aspek, hemat instruksi)
    float2 starUv = p * 22.0 + uTime * float2(0.05, -0.025);
    float2 cellId = floor(starUv);
    float2 cellLocal = starUv - cellId - 0.5;
    float rnd = frac(dot(cellId, float2(0.2247, 1.3534)));
    rnd = frac(rnd * (rnd + 33.33));
    float twinkle = abs(frac(uTime * 0.45 + rnd * 9.0) * 2.0 - 1.0);
    float starMask = saturate(rnd * 10.0 - 8.6) * saturate(1.0 - dot(cellLocal, cellLocal) * 32.0) * twinkle;

    // 6. Gabungkan semua lapisan dengan tetap menjaga keterbacaan gameplay Terraria
    float edgeFade = 0.32 + vignette;
    float blendStrength = (0.14 + vignette * 0.46) * uOpacity;
    float3 graded = lerp(scene, scene * (0.76 + cosmic * 0.58) + cosmic * 0.16, blendStrength);
    float3 holoAdd = (cosmic * scanLine + starMask * (cosmic + 0.35)) * (edgeFade * uOpacity);

    return float4(graded + holoAdd, base.a);
}

technique Technique1
{
    pass CosmicHologramPass
    {
        // Gunakan ps_2_0 agar kompatibel luas (EasyXnb/fxcompiler/fxc).
        // Jika butuh efek lebih kompleks dengan loop/noise tambahan, bisa diganti ke ps_3_0.
        PixelShader = compile ps_2_0 CosmicHologram();
    }
}
