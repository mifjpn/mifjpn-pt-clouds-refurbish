// Mifjpn-PT-Clouds-Refurbish | Post-Deferred Particle & Snowflake-Protected Weather Pass
// SPDX-License-Identifier: MIT

#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/sky.glsl"
#include "/lib/lighting.glsl"

varying vec2  vPartUv;
varying vec2  vPartLm;
varying vec4  vPartCol;
varying float vPartDist;
varying float vRawSkyCoord;

#ifdef VSH
void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vPartDist    = length(viewPos.xyz);
    vPartUv      = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vRawSkyCoord = gl_MultiTexCoord1.y;
    vPartLm      = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vPartCol     = gl_Color;
    gl_Position  = gl_ProjectionMatrix * viewPos;
}
#endif

#ifdef FSH
uniform sampler2D texture;

/* RENDERTARGETS: 0,12,13 */
void main() {
#if SEASON_WEATHER_MODE == 1
    bool isRainSeason = true;
#elif SEASON_WEATHER_MODE == 2
    bool isRainSeason = false;
#else
    bool isRainSeason = (biome_precipitation != 2);
#endif

    vec4 rawTex = texture2D(texture, vPartUv);
    if (rawTex.a < 0.05 || vPartCol.a < 0.02) discard;

    vec4  tex    = rawTex * vPartCol;
    float rawMin = min(rawTex.r, min(rawTex.g, rawTex.b));
    float rawMax = max(rawTex.r, max(rawTex.g, rawTex.b));

    bool isBlueRainTex  = (rawTex.r < 0.62) && (rawTex.b > rawTex.r * 1.25 + 0.03) && (rawTex.b > rawTex.g * 1.04);
    bool isWhiteSnowTex = (rawMin > 0.50) && ((rawMax - rawMin) < 0.26) && !isBlueRainTex;

#ifdef WEATHER_SHEET_PASS
    #ifdef SIMULATED_RAIN
    if (rainStrength > 0.01 && (isBlueRainTex || (isRainSeason && !isWhiteSnowTex))) {
        discard;
    }
    #endif
    #if VANILLA_SNOW_SHEET == 0
    if (rainStrength > 0.01 && isWhiteSnowTex) discard;
    #endif
#else
    #ifdef SIMULATED_RAIN
    if (isRainSeason && rainStrength > 0.01 && isBlueRainTex) {
        discard;
    }
    #endif
#endif

    bool isSnowFlake = isWhiteSnowTex;
    if (isSnowFlake && vRawSkyCoord >= 16.0 && vPartLm.y < 0.52) {
        discard;
    }

    float distFade = 1.0 - smoothstep(64.0, 136.0, vPartDist);
    if (distFade < 0.02) discard;

#ifdef PARTICLE_OPAQUE_PASS
    if (tex.a < 0.18) discard;
#endif

    float heldLum = float(max(heldBlockLightValue, heldBlockLightValue2));
    float heldBlk = saturate((heldLum - vPartDist) * (1.0 / 14.0));

    float rawSky = (isSnowFlake || vRawSkyCoord < 16.0) ? 0.96875 : vPartLm.y;
    float skyLM  = saturate((rawSky - 0.03125) * 1.06667);
    float blkLM  = max(saturate((vPartLm.x - 0.03125) * 1.06667), heldBlk);

    float sElev    = sin(sunAngle * TAU);
    float dayFac   = smoothstep(-0.08, 0.22, sElev);
    float stormDim = mix(1.0, 0.72, thunderStrength);

    vec3 skyAmb = getSkyAmbient();
    vec3 sunRad = getLightColor();
    vec3 blkRad = blockLight(blkLM);

    if (isSnowFlake) {
        vec3 snowAlb    = pow(max(tex.rgb, vec3(0.92)), vec3(2.2));
        vec3 flakeIrrad = skyAmb * 1.85
                        + sunRad * 0.45
                        + mix(vec3(0.055, 0.075, 0.125), vec3(0.24, 0.28, 0.34), dayFac) * stormDim
                        + blkRad * 1.10;
        vec3 flakeHdr   = finiteColor(snowAlb * flakeIrrad);
    #ifdef WEATHER_SHEET_PASS
        float flakeAlpha = clamp(tex.a * 0.72 * distFade, 0.0, 0.90);
    #else
        float flakeAlpha = clamp(tex.a * 1.25 * distFade, 0.0, 0.96);
    #endif
        gl_FragData[0] = vec4(0.0);
        gl_FragData[1] = vec4(flakeHdr * flakeAlpha, flakeAlpha);
        gl_FragData[2] = vec4(flakeAlpha, 0.0, 0.0, 0.0);
        return;
    }

    vec3 partAlb     = toLinear(tex.rgb);
    bool isFireSpark = (tex.r > 0.72 && tex.r > tex.b + 0.35);
    vec3 partIrrad   = skyAmb * skyOcclusion(skyLM) + sunRad * (0.45 * pow(skyLM, 4.0)) + blkRad + vec3(0.008 + nightVision * 0.25);
    vec3 outHdr      = isFireSpark ? (partAlb * 1.85) : (partAlb * partIrrad);
    float outAlpha   = clamp(tex.a * distFade, 0.0, 0.96);

    gl_FragData[0] = vec4(finiteColor(outHdr), outAlpha);
    gl_FragData[1] = vec4(0.0);
    gl_FragData[2] = vec4(0.0);
}
#endif
