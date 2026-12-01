// Mifjpn-PT-Clouds-Refurbish | Final Display Pass: Bilateral Denoise, Edge AA, Night & 3D Storm Curtains
// SPDX-License-Identifier: MIT

#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/clouds.glsl"

varying vec2 texcoord;

#ifdef VSH
void main() {
    gl_Position = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
    texcoord    = gl_MultiTexCoord0.xy;
}
#endif

#ifdef FSH
uniform sampler2D colortex0;
uniform sampler2D colortex11;
uniform sampler2D colortex13;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D depthtex2;
#ifdef SHADOW_DEBUG
uniform sampler2D shadowtex0;
#endif

float fastLinearDepth(float rawD) {
    float zNdc  = rawD * 2.0 - 1.0;
    float fNear = max(near, 0.01);
    float fFar  = max(far, fNear + 1.0);
    return (2.0 * fNear * fFar) / max(fFar + fNear - zNdc * (fFar - fNear), 1e-4);
}

// Single-pass 9-tap edge-preserving bilateral + firefly/dropout filter (skips sky, hand, and POTATO preset)
vec4 denoiseDisplayFetch(sampler2D srcTex, vec2 uv) {
    vec4 c0 = texture2D(srcTex, uv);
    if (NOISE_REDUCTION <= 0.01) return c0;
    if (texture2D(colortex13, uv).r > 0.02) return c0;

    float d0 = texture2D(depthtex0, uv).r;
    float d1 = texture2D(depthtex1, uv).r;
    float d2 = texture2D(depthtex2, uv).r;
    if (d1 >= 0.99995) return c0;
    if ((d0 < d2 - 1e-6) && (d0 < 0.56)) return c0;

    float linC  = fastLinearDepth(d1);
    float lumaC = luma(c0.rgb);

    vec2  pxStep    = vec2(1.0 / max(viewWidth, 1.0), 1.0 / max(viewHeight, 1.0));
    float radMul    = mix(1.0, 1.55, smoothstep(8.0, 26.0, linC));
    vec2  stepUv    = pxStep * radMul;
    float invDepTol = 1.0 / max(0.32, linC * 0.055);

    vec2 uvL = clamp(uv + vec2(-stepUv.x, 0.0), vec2(0.001), vec2(0.999));
    vec2 uvR = clamp(uv + vec2( stepUv.x, 0.0), vec2(0.001), vec2(0.999));
    vec2 uvD = clamp(uv + vec2(0.0, -stepUv.y), vec2(0.001), vec2(0.999));
    vec2 uvU = clamp(uv + vec2(0.0,  stepUv.y), vec2(0.001), vec2(0.999));

    float dL = texture2D(depthtex1, uvL).r;
    float dR = texture2D(depthtex1, uvR).r;
    float dD = texture2D(depthtex1, uvD).r;
    float dU = texture2D(depthtex1, uvU).r;

    float ddL = (dL < 0.99995) ? abs(fastLinearDepth(dL) - linC) * invDepTol : 10.0;
    float ddR = (dR < 0.99995) ? abs(fastLinearDepth(dR) - linC) * invDepTol : 10.0;
    float ddD = (dD < 0.99995) ? abs(fastLinearDepth(dD) - linC) * invDepTol : 10.0;
    float ddU = (dU < 0.99995) ? abs(fastLinearDepth(dU) - linC) * invDepTol : 10.0;

    float wDL = (dL < 0.99995) ? exp(-ddL * ddL) : 0.0;
    float wDR = (dR < 0.99995) ? exp(-ddR * ddR) : 0.0;
    float wDD = (dD < 0.99995) ? exp(-ddD * ddD) : 0.0;
    float wDU = (dU < 0.99995) ? exp(-ddU * ddU) : 0.0;

    float nbW = wDL + wDR + wDD + wDU;
    if (nbW < 0.35) return c0;

    vec3 cL = texture2D(srcTex, uvL).rgb;
    vec3 cR = texture2D(srcTex, uvR).rgb;
    vec3 cD = texture2D(srcTex, uvD).rgb;
    vec3 cU = texture2D(srcTex, uvU).rgb;

    float lL = luma(cL);
    float lR = luma(cR);
    float lD = luma(cD);
    float lU = luma(cU);

    vec3  nbMean = (cL * wDL + cR * wDR + cD * wDD + cU * wDU) / nbW;
    float nbLuma = luma(nbMean);

    float nbMaxL = 0.0;
    float nbMinL = 1e6;
    if (wDL > 0.15) { nbMaxL = max(nbMaxL, lL); nbMinL = min(nbMinL, lL); }
    if (wDR > 0.15) { nbMaxL = max(nbMaxL, lR); nbMinL = min(nbMinL, lR); }
    if (wDD > 0.15) { nbMaxL = max(nbMaxL, lD); nbMinL = min(nbMinL, lD); }
    if (wDU > 0.15) { nbMaxL = max(nbMaxL, lU); nbMinL = min(nbMinL, lU); }

    vec3 safeC = c0.rgb;
    if (nbMaxL > 0.0) {
        float hiLimit = nbMaxL * 1.18 + 0.025;
        float loLimit = nbMinL * 0.82;
        if (lumaC > hiLimit && lumaC > 1e-4) {
            safeC *= (hiLimit / lumaC);
        } else if (lumaC < loLimit && nbMinL > 0.008) {
            safeC = mix(safeC, nbMean, 0.75);
        }
    }

    float safeLuma = luma(safeC);
    float safeLog  = log(safeLuma + 0.04);
    vec3  safeCh   = safeC / max(safeLuma, 0.02);
    float darkZone = 1.0 - smoothstep(0.03, 0.48, nbLuma);
    float distZone = smoothstep(5.0, 20.0, linC);
    float sigmaLog = mix(0.20, 0.46, max(darkZone, distZone)) * clamp(NOISE_REDUCTION, 0.5, 1.6);
    float invSig2  = 1.0 / max(sigmaLog * sigmaLog, 1e-3);

    vec3  accCol = safeC;
    float accW   = 1.0;

    if (wDL > 0.08) {
        float dLog = log(lL + 0.04) - safeLog;
        vec3  dCh  = (cL / max(lL, 0.02)) - safeCh;
        float w    = wDL * exp(-(dLog * dLog) * invSig2 - dot(dCh, dCh) * 1.35);
        accCol += cL * w; accW += w;
    }
    if (wDR > 0.08) {
        float dLog = log(lR + 0.04) - safeLog;
        vec3  dCh  = (cR / max(lR, 0.02)) - safeCh;
        float w    = wDR * exp(-(dLog * dLog) * invSig2 - dot(dCh, dCh) * 1.35);
        accCol += cR * w; accW += w;
    }
    if (wDD > 0.08) {
        float dLog = log(lD + 0.04) - safeLog;
        vec3  dCh  = (cD / max(lD, 0.02)) - safeCh;
        float w    = wDD * exp(-(dLog * dLog) * invSig2 - dot(dCh, dCh) * 1.35);
        accCol += cD * w; accW += w;
    }
    if (wDU > 0.08) {
        float dLog = log(lU + 0.04) - safeLog;
        vec3  dCh  = (cU / max(lU, 0.02)) - safeCh;
        float w    = wDU * exp(-(dLog * dLog) * invSig2 - dot(dCh, dCh) * 1.35);
        accCol += cU * w; accW += w;
    }

    for (int k = 0; k < 4; ++k) {
        vec2 diag = vec2(-1.0, -1.0);
        if (k == 1)      diag = vec2( 1.0, -1.0);
        else if (k == 2) diag = vec2(-1.0,  1.0);
        else if (k == 3) diag = vec2( 1.0,  1.0);

        vec2  suv = clamp(uv + diag * stepUv, vec2(0.001), vec2(0.999));
        float sd1 = texture2D(depthtex1, suv).r;
        if (sd1 >= 0.99995) continue;

        float dd = abs(fastLinearDepth(sd1) - linC) * invDepTol;
        float wD = exp(-dd * dd);
        if (wD < 0.08) continue;

        vec3  sc   = texture2D(srcTex, suv).rgb;
        float sl   = luma(sc);
        float dLog = log(sl + 0.04) - safeLog;
        vec3  dCh  = (sc / max(sl, 0.02)) - safeCh;
        float w    = wD * exp(-(dLog * dLog) * invSig2 - dot(dCh, dCh) * 1.35) * 0.68;
        accCol += sc * w; accW += w;
    }

    vec3  filtered     = accCol / accW;
    float adaptiveGain = clamp((0.36 + 0.46 * max(darkZone, distZone)) * NOISE_REDUCTION, 0.0, 0.88);
    return vec4(mix(safeC, filtered, adaptiveGain), c0.a);
}

vec3  sampleDisplay(vec2 uv)   { return denoiseDisplayFetch(colortex0, uv).rgb; }
float perceptualLuma(vec3 sdr) { return dot(sdr, vec3(0.299, 0.587, 0.114)); }

#if defined VOLUMETRIC_CLOUDS && defined CLOUD_INTERACTION && !defined NETHER && !defined END
vec2 applyCloudImpulseUV(vec2 baseUV) {
    vec2  imp     = texture2D(colortex11, vec2(0.5)).rg;
    float elapsed = frameTimeCounter - imp.x;
    if (elapsed < 0.0) elapsed += 3600.0;

    float kick   = elapsed < 3.0 ? imp.y * exp(-elapsed * 1.818) : 0.0;
    float nowT   = frameTimeCounter;
    float inBank = smoothstep(0.05, 0.35, cloudDensity(cameraPosition, 1.0));
    float roll   = (0.045 * kick * sin(elapsed * 8.0 + 0.6) + 0.006 * inBank * sin(nowT * 1.3) * sin(nowT * 0.47 + 1.0)) * CLOUD_JOLT;
    vec2  jitter = (vec2(noise2D(vec2(nowT * 23.0, 1.0)), noise2D(vec2(3.0, nowT * 21.0))) - 0.5) * (0.006 * abs(kick) * CLOUD_JOLT);

    float aspect = viewWidth / max(viewHeight, 1.0);
    float margin = 1.0 + abs(roll) * (aspect + 1.0) * 0.55 + length(jitter) * 2.0;
    vec2  p      = (baseUV - 0.5) * vec2(aspect, 1.0) / margin;
    float s = sin(roll), c = cos(roll);
    vec2  rot    = vec2(p.x * c - p.y * s, p.x * s + p.y * c);
    return clamp(rot / vec2(aspect, 1.0) + 0.5 + jitter, 0.001, 0.999);
}
#endif

#if defined SIMULATED_RAIN && !defined NETHER && !defined END
vec3 hash33Weather(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

vec2 evalRefractiveRainCurtain(
    vec3 camPos, vec3 worldDir, float wxTMin, float wxTMax,
    float cellW, float layerStart, float layerMax, int steps,
    float baseRadius, float periodY, float fallSpeed, float keepProb,
    vec2 wind
) {
    vec2  oS    = camPos.xz - wind * camPos.y;
    vec2  dS    = worldDir.xz - wind * worldDir.y;
    float dLen2 = dot(dS, dS);
    if (dLen2 < 0.003) return vec2(0.0);

    float tStart = max(layerStart, wxTMin);
    float tEnd   = min(layerMax, wxTMax);
    if (tEnd <= tStart) return vec2(0.0);

    float invW    = 1.0 / cellW;
    vec2  cell    = floor((oS + dS * tStart) * invW);
    vec2  stepDir = vec2(dS.x >= 0.0 ? 1.0 : -1.0, dS.y >= 0.0 ? 1.0 : -1.0);
    vec2  safeDs  = vec2(
        abs(dS.x) > 1e-5 ? dS.x : (dS.x >= 0.0 ? 1e-5 : -1e-5),
        abs(dS.y) > 1e-5 ? dS.y : (dS.y >= 0.0 ? 1e-5 : -1e-5)
    );
    vec2 invDs     = 1.0 / safeDs;
    vec2 nextBound = (cell + vec2(dS.x >= 0.0 ? 1.0 : 0.0, dS.y >= 0.0 ? 1.0 : 0.0)) * cellW;
    vec2 tMaxAxis  = (nextBound - oS) * invDs;
    vec2 tDelta    = abs(cellW * invDs);

    float accumBody  = 0.0;
    float accumGlint = 0.0;

    for (int i = 0; i < 14; ++i) {
        if (i >= steps) break;
        vec2 rnd = hash22(cell);
        if (rnd.x < keepProb) {
            vec2  dropC = (cell + 0.14 + 0.72 * hash22(cell + vec2(17.3, 31.9))) * cellW;
            float tHit  = dot(dropC - oS, dS) / dLen2;
            if (tHit > tStart && tHit < tEnd) {
                float perp = length((oS + dS * tHit) - dropC);
                float rad  = (baseRadius + 0.0020 * tHit) * RAIN_THICKNESS;
                if (perp < rad) {
                    float hitY   = camPos.y + worldDir.y * tHit;
                    float vCoord = (hitY + frameTimeCounter * fallSpeed * (0.88 + 0.24 * rnd.y)) / periodY + rnd.x * 19.3;
                    float segId  = floor(vCoord);
                    float f      = vCoord - segId;
                    float segOn  = step(0.12, hash12(cell + segId * vec2(5.7, 11.3)));
                    float vShape = smoothstep(0.01, 0.08, f) * pow(1.0 - smoothstep(0.12, 0.65, f), 1.15);
                    if (segOn > 0.5 && vShape > 0.02) {
                        float hSoft = pow(saturate(1.0 - perp / rad), 1.25);
                        float dFade = (1.0 - smoothstep(layerMax * 0.52, layerMax, tHit)) * smoothstep(0.55, 1.45, tHit);
                        float w     = hSoft * vShape * dFade;
                        float glint = hSoft * hSoft * (1.0 - smoothstep(0.0, 0.12, abs(f - 0.08))) * dFade;
                        accumBody   = 1.0 - (1.0 - accumBody) * (1.0 - w * 0.85);
                        accumGlint += glint * 0.78;
                    }
                }
            }
        }
        if (tMaxAxis.x < tMaxAxis.y) {
            if (tMaxAxis.x > tEnd) break;
            tMaxAxis.x += tDelta.x; cell.x += stepDir.x;
        } else {
            if (tMaxAxis.y > tEnd) break;
            tMaxAxis.y += tDelta.y; cell.y += stepDir.y;
        }
    }
    return vec2(accumBody, saturate(accumGlint));
}

float evalVoxelSnowfall(
    vec3 camPos, vec3 worldDir, float wxTMin, float wxTMax,
    float cubeSize, float layerStart, float layerMax, int steps,
    float flakeRadius, float fallSpeed, float keepProb,
    vec2 driftXZ
) {
    float tStart = max(layerStart, wxTMin);
    float tEnd   = min(layerMax, wxTMax);
    if (tEnd <= tStart) return 0.0;

    vec3 drift = vec3(frameTimeCounter * driftXZ.x, frameTimeCounter * fallSpeed, frameTimeCounter * driftXZ.y);
    vec3 oS    = camPos + drift;
    vec3 invC  = vec3(1.0 / cubeSize);
    vec3 cell  = floor((oS + worldDir * tStart) * invC);
    vec3 stepD = vec3(worldDir.x >= 0.0 ? 1.0 : -1.0, worldDir.y >= 0.0 ? 1.0 : -1.0, worldDir.z >= 0.0 ? 1.0 : -1.0);
    vec3 safeD = vec3(
        abs(worldDir.x) > 1e-5 ? worldDir.x : (worldDir.x >= 0.0 ? 1e-5 : -1e-5),
        abs(worldDir.y) > 1e-5 ? worldDir.y : (worldDir.y >= 0.0 ? 1e-5 : -1e-5),
        abs(worldDir.z) > 1e-5 ? worldDir.z : (worldDir.z >= 0.0 ? 1e-5 : -1e-5)
    );
    vec3 invD      = 1.0 / safeD;
    vec3 nextBound = (cell + vec3(worldDir.x >= 0.0 ? 1.0 : 0.0, worldDir.y >= 0.0 ? 1.0 : 0.0, worldDir.z >= 0.0 ? 1.0 : 0.0)) * cubeSize;
    vec3 tMaxAxis  = (nextBound - oS) * invD;
    vec3 tDelta    = abs(cubeSize * invD);

    float accum = 0.0;
    for (int i = 0; i < 14; ++i) {
        if (i >= steps) break;
        vec3 rnd = hash33Weather(cell);
        if (rnd.x < keepProb) {
            float sw   = frameTimeCounter * 1.65 + rnd.y * TAU;
            vec3  sway = vec3(sin(sw), 0.0, cos(sw * 0.85)) * (flakeRadius * 2.2);
            vec3  fPos = (cell + 0.18 + 0.64 * vec3(rnd.y, rnd.z, fract(rnd.x * 13.1 + rnd.y))) * cubeSize + sway;
            float tRay = dot(fPos - oS, worldDir);
            if (tRay > tStart && tRay < tEnd) {
                float rad  = flakeRadius * (0.78 + 0.44 * rnd.z);
                float dist = length((oS + worldDir * tRay) - fPos);
                if (dist < rad) {
                    float crisp = 1.0 - smoothstep(rad * 0.35, rad, dist);
                    float dFade = (1.0 - smoothstep(layerMax * 0.62, layerMax, tRay)) * smoothstep(tStart, tStart + 2.4, tRay);
                    accum = 1.0 - (1.0 - accum) * (1.0 - crisp * dFade * 0.92);
                }
            }
        }
        if (tMaxAxis.x < tMaxAxis.y && tMaxAxis.x < tMaxAxis.z) {
            if (tMaxAxis.x > tEnd) break;
            tMaxAxis.x += tDelta.x; cell.x += stepD.x;
        } else if (tMaxAxis.y < tMaxAxis.z) {
            if (tMaxAxis.y > tEnd) break;
            tMaxAxis.y += tDelta.y; cell.y += stepD.y;
        } else {
            if (tMaxAxis.z > tEnd) break;
            tMaxAxis.z += tDelta.z; cell.z += stepD.z;
        }
    }
    return accum;
}
#endif

void main() {
    vec2 uv = texcoord;
#if defined VOLUMETRIC_CLOUDS && defined CLOUD_INTERACTION && !defined NETHER && !defined END
    uv = applyCloudImpulseUV(texcoord);
#endif

    vec2 texel = 1.0 / vec2(viewWidth, viewHeight);
    vec3 colC  = sampleDisplay(uv);

#ifdef FXAA
    vec3 colN = sampleDisplay(uv + vec2(0.0, texel.y));
    vec3 colS = sampleDisplay(uv - vec2(0.0, texel.y));
    vec3 colE = sampleDisplay(uv + vec2(texel.x, 0.0));
    vec3 colW = sampleDisplay(uv - vec2(texel.x, 0.0));

    float yC = perceptualLuma(colC), yN = perceptualLuma(colN), yS = perceptualLuma(colS), yE = perceptualLuma(colE), yW = perceptualLuma(colW);
    float yMin   = min(yC, min(min(yN, yS), min(yE, yW)));
    float yMax   = max(yC, max(max(yN, yS), max(yE, yW)));
    float yRange = yMax - yMin;

    if (yRange > max(0.045, yMax * 0.125)) {
        float yNE = perceptualLuma(sampleDisplay(uv + texel));
        float yNW = perceptualLuma(sampleDisplay(uv + vec2(-texel.x,  texel.y)));
        float ySE = perceptualLuma(sampleDisplay(uv + vec2( texel.x, -texel.y)));
        float ySW = perceptualLuma(sampleDisplay(uv - texel));

        float gradH   = abs(yNW + yNE - 2.0 * yN) + 2.0 * abs(yW + yE - 2.0 * yC) + abs(ySW + ySE - 2.0 * yS);
        float gradV   = abs(yNW + ySW - 2.0 * yW) + 2.0 * abs(yN + yS - 2.0 * yC) + abs(yNE + ySE - 2.0 * yE);
        bool  isHoriz = (gradH >= gradV);

        float sideNeg = isHoriz ? yS : yW;
        float sidePos = isHoriz ? yN : yE;
        bool  useNeg  = abs(sideNeg - yC) >= abs(sidePos - yC);

        vec2 normalStep  = (isHoriz ? vec2(0.0, texel.y) : vec2(texel.x, 0.0)) * (useNeg ? -1.0 : 1.0);
        vec2 tangentStep = isHoriz ? vec2(texel.x, 0.0) : vec2(0.0, texel.y);

        float yMean  = (2.0 * (yN + yS + yE + yW) + yNE + yNW + ySE + ySW) * (1.0 / 12.0);
        float subPix = smoothstep(0.0, 1.0, saturate(abs(yMean - yC) / yRange));
        subPix       = subPix * subPix * 0.75;

        float yPair     = 0.5 * (yC + (useNeg ? sideNeg : sidePos));
        float edgeThres = 0.25 * abs((useNeg ? sideNeg : sidePos) - yC);
        vec2  midUV     = uv + normalStep * 0.5;

        float distP = 0.0, distN = 0.0;
        for (int s = 1; s <= 6; ++s) {
            float fs = float(s);
            if (distP == 0.0 && abs(perceptualLuma(sampleDisplay(midUV + tangentStep * fs)) - yPair) >= edgeThres) distP = fs;
            if (distN == 0.0 && abs(perceptualLuma(sampleDisplay(midUV - tangentStep * fs)) - yPair) >= edgeThres) distN = fs;
        }
        if (distP == 0.0) distP = 7.0;
        if (distN == 0.0) distN = 7.0;

        float minSpan   = min(distP, distN);
        float endY      = (distP < distN) ? perceptualLuma(sampleDisplay(midUV + tangentStep * distP)) : perceptualLuma(sampleDisplay(midUV - tangentStep * distN));
        float spanShift = (((yC - yPair) < 0.0) != ((endY - yPair) < 0.0)) ? (0.5 - minSpan / (distP + distN)) : 0.0;
        colC = sampleDisplay(uv + normalStep * max(spanShift, subPix));
    }
#endif

    if (SHARPEN > 0.0) {
        vec3 sN = sampleDisplay(uv + vec2(0.0, texel.y));
        vec3 sS = sampleDisplay(uv - vec2(0.0, texel.y));
        vec3 sE = sampleDisplay(uv + vec2(texel.x, 0.0));
        vec3 sW = sampleDisplay(uv - vec2(texel.x, 0.0));
        vec3 crossAvg = (sN + sS + sE + sW) * 0.25;
        vec3 nMin = min(colC, min(min(sN, sS), min(sE, sW))) - 0.03;
        vec3 nMax = max(colC, max(max(sN, sS), max(sE, sW))) + 0.03;
        colC = saturate(clamp(colC + (colC - crossAvg) * (SHARPEN * 2.0), nMin, nMax));
    }

    if (FILM_GRAIN > 0.0) {
        float grain = hash12(gl_FragCoord.xy + mod(float(frameCounter), 61.0) * 17.3) - 0.5;
        colC += grain * FILM_GRAIN * (1.0 - perceptualLuma(colC) * 0.6);
    }

    colC += (ign(gl_FragCoord.xy, 0.0) - 0.5) * (1.0 / 255.0);

#ifdef SHADOW_DEBUG
    if (texcoord.x < 0.28 && texcoord.y > 0.72) {
        vec2  dbgUV = vec2(texcoord.x / 0.28, (texcoord.y - 0.72) / 0.28);
        float shD   = texture2D(shadowtex0, dbgUV).r;
        vec3  vis   = shD < 0.9999 ? vec3(fract(shD * 16.0), shD, 1.0 - shD) : vec3(0.12, 0.02, 0.02);
        gl_FragData[0] = vec4(vis, 1.0);
        return;
    }
#endif

    vec3  outSdr   = saturate(colC);
    vec2  screenUv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    float depth0   = texture2D(depthtex0, screenUv).r;
    float depth1   = texture2D(depthtex1, screenUv).r;
    float depth2   = texture2D(depthtex2, screenUv).r;
    bool  isHandPx = (depth0 < depth2 - 1e-6) && (depth0 < 0.56);

    vec4  viewH1    = gbufferProjectionInverse * vec4(vec3(screenUv, depth1) * 2.0 - 1.0, 1.0);
    vec3  viewRay   = viewH1.xyz / max(viewH1.w, 1e-6);
    float solidDist = (depth1 >= 0.99995) ? 512.0 : length(viewRay);

    vec4  viewH0    = gbufferProjectionInverse * vec4(vec3(screenUv, depth0) * 2.0 - 1.0, 1.0);
    float firstDist = (depth0 >= 0.99995) ? 512.0 : length(viewH0.xyz / max(viewH0.w, 1e-6));
    vec3  worldRel1 = mat3(gbufferModelViewInverse) * viewRay;

    float sunElev  = sin(sunAngle * TAU);
    float dayFac   = smoothstep(-0.08, 0.20, sunElev);
    float nightFac = 1.0 - dayFac;

    float flakeProtect = 1.0 - saturate(texture2D(colortex13, screenUv).r * 2.5);
    if (!isHandPx && flakeProtect > 0.01) {
        if (NOISE_REDUCTION > 0.01 && depth1 < 0.99995) {
            float qSx = (mod(floor(gl_FragCoord.x), 2.0) < 0.5) ? 1.0 : -1.0;
            float qSy = (mod(floor(gl_FragCoord.y), 2.0) < 0.5) ? 1.0 : -1.0;
            float dX  = abs(dFdx(solidDist));
            float dY  = abs(dFdy(solidDist));
            float tol = 0.16 * max(1.0, solidDist * 0.12);

            vec3  cH = saturate(outSdr + qSx * dFdx(outSdr));
            vec3  cV = saturate(outSdr + qSy * dFdy(outSdr));
            float l0 = luma(outSdr);
            float wH = (dX < tol ? 1.0 : 0.0) * (1.0 - smoothstep(0.04, 0.14, abs(luma(cH) - l0)));
            float wV = (dY < tol ? 1.0 : 0.0) * (1.0 - smoothstep(0.04, 0.14, abs(luma(cV) - l0)));

            float darkOrDist = max(1.0 - smoothstep(0.05, 0.42, l0), smoothstep(7.0, 22.0, solidDist));
            float gain       = clamp((0.18 + 0.24 * darkOrDist) * NOISE_REDUCTION, 0.0, 0.62) * flakeProtect;
            outSdr           = (outSdr + cH * (wH * gain) + cV * (wV * gain)) / (1.0 + (wH + wV) * gain);
        }

    #if !defined NETHER && !defined END
        if (nightFac * flakeProtect > 0.02 && depth1 < 0.99995) {
            float nLuma     = luma(outSdr);
            float torchWarm = smoothstep(0.04, 0.26, outSdr.r - outSdr.b);
            float dimZone   = 1.0 - smoothstep(0.25, 0.85, nLuma * (0.65 + 0.55 * torchWarm));
            float darkPow   = 1.0 + 0.55 * nightFac * NIGHT_DARKNESS * (1.0 - 0.55 * torchWarm);
            float darkScale = mix(1.0, 0.72, nightFac * clamp(NIGHT_DARKNESS, 0.5, 1.5) * dimZone * (1.0 - 0.65 * torchWarm));
            outSdr          = saturate(pow(max(outSdr, vec3(0.0)), vec3(darkPow)) * darkScale);
        }
    #endif

        float postLuma = luma(outSdr);
        float postMax  = max(outSdr.r, max(outSdr.g, outSdr.b));
        float warmSpan = max(outSdr.r - outSdr.b, 0.0);
        float baseSat  = clamp(0.88 + (ENTITY_SATURATION - 0.75) * 0.45, 0.70, 1.05);
        outSdr         = saturate(mix(vec3(postLuma), outSdr, baseSat));

        float clearSunFac = dayFac * (1.0 - 0.80 * max(rainStrength, thunderStrength));
        if (clearSunFac > 0.05 && postMax > 0.56 && warmSpan > 0.28) {
            float woodDesat = smoothstep(0.28, 0.75, warmSpan) * smoothstep(0.56, 0.95, postMax) * 0.38 * clearSunFac;
            outSdr = saturate(mix(outSdr, vec3(luma(outSdr)), woodDesat));
        }
    }

#if defined SIMULATED_RAIN && !defined NETHER && !defined END
    #if SEASON_WEATHER_MODE == 1
    bool isRainSeason = true;
    #elif SEASON_WEATHER_MODE == 2
    bool isRainSeason = false;
    #else
    bool isRainSeason = (biome_precipitation != 2);
    #endif

    if (!isHandPx && rainStrength > 0.01) {
        vec3 worldDir = normalize(worldRel1);
        bool hasGlass = (solidDist - firstDist > 0.25) && (firstDist > 0.25);
        bool indoor   = (eyeBrightnessSmooth.y < 230);

        if (isRainSeason) {
            float wxTMin = 0.0;
            float wxTMax = solidDist;
            if (indoor) {
                if (hasGlass && (depth1 >= 0.99995 || solidDist > 10.0)) {
                    wxTMin = firstDist + 0.75;
                } else {
                    wxTMax = 0.0;
                }
            } else if (hasGlass) {
                wxTMax = firstDist;
            }

            if (wxTMax > wxTMin + 0.25) {
                float blkRatio  = saturate(float(eyeBrightnessSmooth.x) * (1.0 / 240.0));
                vec2  stormWind = vec2(0.055, 0.032) * (1.0 + 1.85 * thunderStrength);
                float spdBoost  = 1.0 + 0.35 * thunderStrength;
                float rKeep     = clamp((0.80 + 0.18 * thunderStrength) * RAIN_DENSITY * rainStrength, 0.0, 0.99);

                vec2 r0 = evalRefractiveRainCurtain(cameraPosition,                        worldDir, wxTMin, wxTMax, 0.56,  0.8,  8.2, 13, 0.0115, 2.35, 21.5 * spdBoost, rKeep, stormWind);
                vec2 r1 = evalRefractiveRainCurtain(cameraPosition + vec3(3.7, 0.0, 5.3),  worldDir, wxTMin, wxTMax, 1.12,  3.8, 19.0, 13, 0.0195, 2.85, 20.0 * spdBoost, rKeep, stormWind);
                vec2 r2 = evalRefractiveRainCurtain(cameraPosition + vec3(11.1, 0.0, 8.9), worldDir, wxTMin, wxTMax, 2.20, 11.5, 36.0, 12, 0.0340, 3.45, 18.5 * spdBoost, rKeep, stormWind);

                float rBody  = 1.0 - (1.0 - r0.x) * (1.0 - r1.x * 0.88) * (1.0 - r2.x * 0.74);
                float rGlint = saturate(r0.y + r1.y * 0.78 + r2.y * 0.52);
                float rAlpha = clamp(rBody * (0.40 + 0.10 * thunderStrength) * RAIN_OPACITY * rainStrength, 0.0, 0.64);

                if (rAlpha > 0.003) {
                    vec3 stormDay   = mix(vec3(0.85, 0.91, 0.98), vec3(0.56, 0.63, 0.74), thunderStrength * 0.65);
                    vec3 glassSky   = mix(vec3(0.24, 0.31, 0.44), stormDay, dayFac) + vec3(1.0, 0.72, 0.38) * (blkRatio * blkRatio * 0.42);
                    vec3 refractCol = saturate(mix(outSdr * 1.08, glassSky, 0.54) + vec3(0.16, 0.19, 0.24) * rGlint);
                    outSdr          = saturate(mix(outSdr, refractCol, rAlpha));
                }
            }
        } else if (SNOW_DENSITY > 0.01) {
            float snowTMin = 4.0;
            float snowTMax = (depth1 >= 0.99995) ? 46.0 : max(0.0, solidDist - 1.2);
            if (indoor) {
                if (hasGlass && (depth1 >= 0.99995 || solidDist > 10.0)) {
                    snowTMin = max(snowTMin, firstDist + 0.90);
                } else {
                    snowTMax = 0.0;
                }
            } else if (hasGlass) {
                snowTMax = max(0.0, firstDist - 1.2);
            }

            if (snowTMax > snowTMin + 0.5) {
                float snowBgMask = smoothstep(4.0, 8.0, solidDist);
                if (snowBgMask > 0.005) {
                    float blkRatio   = saturate(float(eyeBrightnessSmooth.x) * (1.0 / 240.0));
                    vec2  blizzDrift = vec2(0.32, 0.20) * (1.0 + 1.6 * thunderStrength);
                    float blizzSpd   = 1.0 + 0.40 * thunderStrength;
                    float sKeep      = clamp((0.68 + 0.16 * thunderStrength) * SNOW_DENSITY * rainStrength, 0.0, 0.99);

                    float s1 = evalVoxelSnowfall(cameraPosition + vec3(4.3, 1.1, 6.7),  worldDir, snowTMin, snowTMax, 1.45,  4.0, 25.0, 13, 0.028, 1.40 * blizzSpd, sKeep, blizzDrift);
                    float s2 = evalVoxelSnowfall(cameraPosition + vec3(11.9, 2.3, 3.1), worldDir, snowTMin, snowTMax, 2.75, 14.5, 46.0, 11, 0.052, 1.20 * blizzSpd, sKeep, blizzDrift);

                    float sAlpha = clamp((1.0 - (1.0 - s1 * 0.82) * (1.0 - s2 * 0.64)) * rainStrength * snowBgMask, 0.0, 0.90);
                    if (sAlpha > 0.004) {
                        vec3 blizzDay = mix(vec3(0.94, 0.96, 0.99), vec3(0.76, 0.82, 0.90), thunderStrength * 0.55);
                        vec3 snowSrgb = clamp(mix(vec3(0.34, 0.41, 0.54), blizzDay, dayFac) + vec3(1.0, 0.76, 0.44) * (blkRatio * blkRatio * 0.38), 0.0, 0.98);
                        outSdr        = saturate(mix(outSdr, snowSrgb, sAlpha));
                    }
                }
            }
        }
    }
#endif

    gl_FragData[0] = vec4(outSdr, 1.0);
}
#endif
