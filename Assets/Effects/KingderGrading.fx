sampler uImage0 : register(s0);
float uTime;

// Parameter palet & color grading (dikirim dari KingderShaderSystem.cs)
float3 uShadowTint;
float3 uHighlightTint;
float3 uFogColor;
float uGradingStrength;
float uSaturation;
float uContrast;
float uNightLift;
float uFogStrength;
float uVignetteStrength;
float uTorchWarmth;

// Parameter khusus FullPass
float uBloomStrength;
float uHeatHazeStrength;
float uRippleStrength;
float uCausticsStrength;
float2 uTexelStep;

// Gelombang segitiga hemat GPU (pengganti sin() yang lebih berat di ps_2_0)
float TriWave(float x)
{
    return abs(frac(x) * 2.0 - 1.0);
}

// Fungsi inti satu pass: angkat bayangan gelap, split-tone, kontras,
// anti-overbright tone map, kehangatan obor, kabut, dan vignette.
float3 ApplyGrading(float3 col, float2 coords)
{
    float luma = dot(col, float3(0.299, 0.587, 0.114));

    // Jaga detail gelap di malam/goa tanpa memutihkan siang hari
    float darkLift = saturate(1.0 - luma * 2.5) * uNightLift;
    float3 lifted = col + darkLift;

    // Saturasi relatif terhadap luminance
    float3 satCol = lerp(luma.xxx, lifted, uSaturation);

    // Split-toning lembut: highlight terang + shadow dingin/hangat tanpa merusak warna proyektil
    float3 tinted = satCol * lerp(1.0, uHighlightTint, luma * 0.35);
    float invLuma = 1.0 - luma;
    tinted = lerp(tinted, uShadowTint, invLuma * invLuma * 0.22);

    // Kontras di sekitar titik tengah 0.5
    float3 contrasted = (tinted - 0.5) * uContrast + 0.5;

    // Anti-overbright soft roll-off berbasis channel tertinggi agar warna tetap bersih
    float peak = max(contrasted.r, max(contrasted.g, contrasted.b));
    float scale = 1.0 / (1.0 + max(peak - 0.82, 0.0) * 0.45);
    float3 mapped = saturate(contrasted * scale);

    // Campur hasil color grading sesuai slider intensitas
    float3 graded = lerp(lifted, mapped, uGradingStrength);

    // Nuansa hangat tipis di area sangat terang (obor, lava, bijih glowing)
    float warmMask = saturate((luma - 0.45) * 2.0) * uTorchWarmth;
    graded += float3(0.18, 0.09, 0.01) * warmMask;

    // Kabut bergeser tipis, lebih pekat di area bawah agar langit/bos tetap jernih
    float fogWave = TriWave(coords.x * 1.15 + uTime * 0.03 + coords.y * 0.25);
    float fogAmt = saturate(coords.y * 1.15) * (0.55 + 0.45 * fogWave) * uFogStrength;
    graded = lerp(graded, uFogColor, saturate(fogAmt));

    // Vignette hemat GPU (memakai jarak kuadrat tanpa sqrt)
    float2 centered = coords - 0.5;
    float vig = saturate(dot(centered, centered) * 2.2) * uVignetteStrength;
    graded *= (1.0 - vig);

    return saturate(graded);
}

// Pass Ringan: 1 texture fetch (kompatibel luas & hemat baterai)
float4 LitePixelShader(float4 sampleColor : COLOR0, float2 coords : TEXCOORD0) : COLOR0
{
    float4 baseCol = tex2D(uImage0, coords);
    float3 result = ApplyGrading(baseCol.rgb, coords);
    return float4(result, baseCol.a);
}

// Pass Lengkap: + 4-tap Fake Bloom, Heat Haze, Riak & Caustics bawah air
float4 FullPixelShader(float4 sampleColor : COLOR0, float2 coords : TEXCOORD0) : COLOR0
{
    float2 uv = coords;

    // Distorsi panas (Gurun siang / Underworld) — otomatis 0 saat Safe Mode
    if (uHeatHazeStrength > 0.001)
    {
        float haze = TriWave(uv.y * 9.0 - uTime * 1.35) - 0.5;
        uv.x += haze * uHeatHazeStrength * 0.0045;
    }

    // Riak halus saat pemain menyelam di air — otomatis 0 saat Safe Mode
    if (uRippleStrength > 0.001)
    {
        float rx = TriWave(uv.y * 11.0 + uTime * 0.90) - 0.5;
        float ry = TriWave(uv.x * 8.0 - uTime * 0.70) - 0.5;
        uv.x += rx * uRippleStrength * 0.0035;
        uv.y += ry * uRippleStrength * 0.0020;
    }

    // Pastikan koordinat tidak keluar tepi layar
    uv = saturate(uv);

    float4 baseCol = tex2D(uImage0, uv);
    float3 col = baseCol.rgb;

    // 4-tap diamond Fake Bloom tanpa alokasi RenderTarget tambahan
    if (uBloomStrength > 0.001)
    {
        float3 b1 = tex2D(uImage0, saturate(uv + float2( uTexelStep.x, 0.0))).rgb;
        float3 b2 = tex2D(uImage0, saturate(uv + float2(-uTexelStep.x, 0.0))).rgb;
        float3 b3 = tex2D(uImage0, saturate(uv + float2(0.0,  uTexelStep.y))).rgb;
        float3 b4 = tex2D(uImage0, saturate(uv + float2(0.0, -uTexelStep.y))).rgb;

        float3 bloomAvg = (b1 + b2 + b3 + b4) * 0.25;
        float bloomLuma = dot(bloomAvg, float3(0.299, 0.587, 0.114));
        float bloomMask = saturate((bloomLuma - 0.62) * 2.6);

        col += bloomAvg * (bloomMask * uBloomStrength * 0.65);
    }

    // Pantulan cahaya bawah air tanpa tekstur ekstra
    if (uCausticsStrength > 0.001)
    {
        float c1 = TriWave(uv.x * 16.0 + uv.y * 8.0 + uTime * 0.55);
        float c2 = TriWave(uv.x * 11.0 - uv.y * 13.0 - uTime * 0.42);
        float caustics = saturate((c1 * c2 - 0.35) * 2.2) * uCausticsStrength * 0.18;
        col += float3(0.55, 0.88, 1.0) * caustics;
    }

    float3 result = ApplyGrading(col, uv);
    return float4(result, baseCol.a);
}

technique Technique1
{
    pass LitePass
    {
        PixelShader = compile ps_2_0 LitePixelShader();
    }

    pass FullPass
    {
        PixelShader = compile ps_3_0 FullPixelShader();
    }
}
