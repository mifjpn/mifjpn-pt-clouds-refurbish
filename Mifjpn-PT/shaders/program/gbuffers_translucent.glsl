// Mifjpn-PT | Translucent G-Buffer & Water Surface Descriptor Pass
// SPDX-License-Identifier: MIT

#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/space.glsl"
#include "/lib/sky.glsl"
#include "/lib/wetness.glsl"
#include "/lib/water.glsl"
#include "/lib/shadow.glsl"
#include "/lib/lighting.glsl"
#include "/lib/pbr.glsl"

varying vec2  vTexCoord;
varying vec2  vLightMap;
varying vec4  vColor;
varying vec3  vNormal;
varying vec3  vRelPos;
varying float vMatID;
varying vec4  vTangent;

#ifdef VSH
attribute vec4 mc_Entity;
attribute vec4 at_tangent;

void main() {
    vTexCoord  = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLM = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vLightMap  = saturate((rawLM - 0.03125) * 1.06667);
    vColor     = gl_Color;
    vNormal    = normalize(gl_NormalMatrix * gl_Normal);
    vec3 tVec  = gl_NormalMatrix * at_tangent.xyz;
    float tLen = length(tVec);
    vTangent   = vec4(tLen > 1e-4 ? (tVec / tLen) : vec3(1.0, 0.0, 0.0), at_tangent.w < 0.0 ? -1.0 : 1.0);

#ifdef HAND
    vMatID = MAT_GLASS;
#else
    vMatID = mc_Entity.x > 9999.5 ? (mc_Entity.x - 10000.0) : 0.0;
#endif

    vec4 localVert = gl_Vertex;
#if defined MIFJPN_PHYSICS_OCEAN && !defined HAND
    if (mc_Entity.x < 9999.5) vMatID = MAT_WATER;
    if (abs(vMatID - MAT_WATER) < 0.5) {
        vec4 physics_position = physics_oceanVertex(gl_Vertex);
        localVert = physics_position;
        if (vLightMap.x < 0.01 && vLightMap.y < 0.01) vLightMap.y = 1.0;
        if (max(vColor.r, max(vColor.g, vColor.b)) < 0.05) vColor = vec4(WATER_DEFAULT_TINT, 1.0);
    }
#endif

    vec3 viewPos = (gl_ModelViewMatrix * localVert).xyz;
    vRelPos      = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    gl_Position  = gl_ProjectionMatrix * vec4(viewPos, 1.0);
}
#endif

#ifdef FSH
uniform sampler2D texture;
uniform sampler2D normals;
uniform sampler2D specular;

/* DRAWBUFFERS:1265 */
void main() {
    vec4  texCol  = texture2D(texture, vTexCoord) * vColor;
    float matCode = floor(vMatID + 0.5);
    vec3  viewN   = normalize(vNormal);

    if (matCode == MAT_WATER) {
        vec3 faceN = normalize(cross(dFdx(vRelPos), dFdy(vRelPos)));
        if (dot(faceN, mat3(gbufferModelViewInverse) * viewN) < 0.0) faceN = -faceN;

        vec3  worldN    = faceN;
        float waveCrest = 0.0, subRough = 0.02, foamMask = 0.0;

#if defined MIFJPN_PHYSICS_OCEAN && !defined HAND
        PhysicsOceanData ocean = physics_oceanFragment();
        worldN = ocean.normal;
        vec2  worldXZ   = cameraPosition.xz + vRelPos.xz;
        float foamBreak = noise2D(worldXZ * 2.3 + frameTimeCounter * vec2(0.20, -0.12)) * 0.6
                        + noise2D(worldXZ * 6.1 - frameTimeCounter * vec2(0.30,  0.25)) * 0.4;
        float distFade  = 1.0 - smoothstep(40.0, 160.0, length(vRelPos));
        foamMask  = smoothstep(0.45, 0.95, ocean.foam + (foamBreak - 0.5) * 0.45) * 0.75 * distFade;
        waveCrest = ocean.foam * 0.6 * distFade;
        subRough  = clamp(length(fwidth(worldN)) * 0.8, 0.02, 0.40);
#elif defined WATER_WAVES
        if (faceN.y > 0.5) {
            vec3 surfPos = cameraPosition + vRelPos;
    #ifdef WATER_PARALLAX
            vec3 waveHit = waterRayHit(cameraPosition, surfPos);
    #else
            vec3 waveHit = surfPos;
    #endif
            float openRain  = rainStrength * smoothstep(0.5, 0.95, vLightMap.y);
            float dist      = length(vRelPos);
            float footprint = pixelFootprint(dist) / sqrt(max(abs(vRelPos.y) / max(dist, 1e-3), 0.02));
            worldN = waterNormalWorld(waveHit.xz, footprint, openRain, waveCrest, subRough);
    #ifdef WATER_FOAM
            foamMask = smoothstep(0.55, 1.0, waveCrest) * (0.06 + 0.55 * rainStrength);
    #endif
        }
#endif

        viewN = normalize(mat3(gbufferModelView) * worldN);
        vec3 biomeTint = saturate(vColor.rgb);
#if defined MIFJPN_PHYSICS_OCEAN && !defined HAND
        biomeTint = biomeWaterColor();
#endif
        gl_FragData[0] = vec4(encodeNormal(viewN), vLightMap);
        gl_FragData[1] = vec4(biomeTint, waveCrest);
        gl_FragData[2] = vec4(subRough, matCode / 255.0, foamMask, 1.0);
        gl_FragData[3] = vec4(0.0);
        return;
    }

#ifdef HAND
    bool isWorldGlass = false;
#else
    bool isWorldGlass = (matCode == MAT_GLASS);
#endif
    if (!isWorldGlass && texCol.a < 0.004) discard;

    float smoothness = 0.93;
    float f0         = 0.04;
    float emission   = 0.0;
    float texAO      = 1.0;

#ifdef LABPBR
    vec4 rawNorm = texture2D(normals, vTexCoord);
    vec3 tsNorm;
    if (decodeNormalMap(rawNorm, tsNorm, texAO)) {
        vec3  orthoT   = vTangent.xyz - viewN * dot(vTangent.xyz, viewN);
        float orthoLen = length(orthoT);
        if (orthoLen > 1e-4) {
            vec3 T = orthoT / orthoLen;
            vec3 B = cross(viewN, T) * vTangent.w;
            viewN  = normalize(T * tsNorm.x + B * tsNorm.y + viewN * tsNorm.z);
        }
    }
    vec4 rawSpec = texture2D(specular, vTexCoord);
    if (dot(rawSpec, vec4(1.0)) > 0.002) {
        float porosity = 0.5, sss = 0.0;
        decodeSpecular(rawSpec, smoothness, f0, emission, porosity, sss);
        if (isWorldGlass) {
            smoothness = max(smoothness, 0.85);
            f0         = max(f0, 0.04);
        }
    }
#endif

    vec3  linCol   = toLinear(texCol.rgb) * texAO;
    float outAlpha = texCol.a;
    if (isWorldGlass || matCode < 0.5 || matCode == MAT_GLASS) {
        if (texCol.a < 0.004) {
            linCol   = vec3(0.90, 0.95, 1.00);
            outAlpha = 0.06;
        } else {
            float maxC      = max(texCol.r, max(texCol.g, texCol.b));
            float minC      = min(texCol.r, min(texCol.g, texCol.b));
            float chroma    = maxC - minC;
            float dark      = 1.0 - maxC;
            float minGlassA = mix(0.10, 0.30, saturate(max(chroma * 3.0, dark * 1.8)));
            outAlpha        = max(texCol.a, minGlassA);
        }
    }

    vec3  viewL   = normalize(shadowLightPosition);
    float rawNL   = dot(viewN, viewL);
    float nl      = isWorldGlass ? max(abs(rawNL), 0.30) : max(rawNL, 0.0);
    vec3  visShad = vec3(0.0);
    float wPath   = 0.0;

    if (nl > 0.0) {
        vec3 shadN = mat3(gbufferModelViewInverse) * ((isWorldGlass && rawNL < 0.0) ? -viewN : viewN);
#ifdef SHADOWS
        visShad = getShadow(vRelPos, shadN, ign(gl_FragCoord.xy, 0.0), vLightMap.y, wPath);
#else
        visShad = vec3(unshadowedLight(vLightMap.y));
#endif
    }

    vec3 irrad = getLightColor() * visShad * nl + getSkyAmbient() * skyOcclusion(vLightMap.y) + blockLight(vLightMap.x) + vec3(0.004 + nightVision * 0.25);
#ifdef EMISSION_STRENGTH
    vec3 emit  = linCol * (emission * EMISSION_STRENGTH);
#else
    vec3 emit  = linCol * emission;
#endif
    gl_FragData[0] = vec4(encodeNormal(viewN), vLightMap);
    gl_FragData[1] = vec4(smoothness, f0, 0.0, 1.0);
    gl_FragData[2] = vec4(1.0, MAT_GLASS / 255.0, 0.0, 1.0);
    gl_FragData[3] = vec4(finiteColor(linCol * irrad + emit), outAlpha);
}
#endif
