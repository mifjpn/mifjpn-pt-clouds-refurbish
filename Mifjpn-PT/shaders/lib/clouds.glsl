// Mifjpn-PT-Clouds-Refurbish | 32km Spherical Convective Cumulus & 4-Tap 3D Cloud Shadows
// SPDX-License-Identifier: MIT
#ifndef MIFJPN_PT_CLOUDS_GLSL
#define MIFJPN_PT_CLOUDS_GLSL
#if !defined NETHER && !defined END

const float CLOUD_SIGMA_EXT    = 0.076;
const float CLOUD_MAX_DIST     = 32000.0;
const float CLOUD_SHELL_RADIUS = 96000.0;

vec2 cloudEntry = vec2(-100.0, 0.0);

float cloudPhaseHG(float cosTheta, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (12.5663706 * pow(max(1.0 + g2 - 2.0 * g * cosTheta, 1e-4), 1.5));
}

float dualLobeCloudPhase(float cosTheta, float lobeScale) {
    return cloudPhaseHG(cosTheta, 0.82 * lobeScale) * 0.74 + cloudPhaseHG(cosTheta, -0.30 * lobeScale) * 0.26;
}

float cloudPostRainMist() { return saturate(wetness - rainStrength); }

float cloudBase() {
    float drop = 160.0 * rainStrength + 55.0 * thunderStrength + 48.0 * cloudPostRainMist();
    return max(float(CLOUD_ALTITUDE) - drop, 160.0);
}

float cloudSpan() {
    return float(CLOUD_THICKNESS) * (1.0 + 0.25 * rainStrength + 0.48 * thunderStrength);
}

float cloudTop() { return cloudBase() + cloudSpan(); }

vec2 cloudWind() {
    return vec2(0.851, 0.525) * (frameTimeCounter * 7.2 * CLOUD_SPEED);
}

float cloudMorphClock() {
    return frameTimeCounter * CLOUD_MORPH;
}

float cloudCoverAmount() {
    float bioShift = (clamp(rainfall, 0.0, 1.0) - 0.5) * 0.12;
    float fairCov  = clamp(CLOUD_COVERAGE + bioShift + 0.13 * cloudPostRainMist(), 0.08, 0.97);
    float stormCov = mix(0.88, 0.96, thunderStrength);
    return mix(fairCov, stormCov, smoothstep(0.0, 1.0, rainStrength));
}

float smaxCloud(float a, float b, float k) {
    float h = saturate(0.5 + 0.5 * (b - a) / k);
    return mix(a, b, h) + k * h * (1.0 - h);
}

float valueNoise3D(vec3 p) {
    vec3 cell = floor(p);
    vec3 frac = p - cell;
    vec3 w    = frac * frac * (3.0 - 2.0 * frac);
    float c000 = hash13(cell);
    float c100 = hash13(cell + vec3(1.0, 0.0, 0.0));
    float c010 = hash13(cell + vec3(0.0, 1.0, 0.0));
    float c110 = hash13(cell + vec3(1.0, 1.0, 0.0));
    float c001 = hash13(cell + vec3(0.0, 0.0, 1.0));
    float c101 = hash13(cell + vec3(1.0, 0.0, 1.0));
    float c011 = hash13(cell + vec3(0.0, 1.0, 1.0));
    float c111 = hash13(cell + vec3(1.0, 1.0, 1.0));
    float z0 = mix(mix(c000, c100, w.x), mix(c010, c110, w.x), w.y);
    float z1 = mix(mix(c001, c101, w.x), mix(c011, c111, w.x), w.y);
    return mix(z0, z1, w.z);
}

float worleyBillow3D(vec3 p) {
    vec3  base  = floor(p - 0.5);
    float minD2 = 4.0;
    for (int dz = 0; dz <= 1; ++dz) {
        for (int dy = 0; dy <= 1; ++dy) {
            for (int dx = 0; dx <= 1; ++dx) {
                vec3 cell = base + vec3(float(dx), float(dy), float(dz));
                vec3 jit  = vec3(
                    hash13(cell),
                    hash13(cell + vec3(19.1, 7.7, 3.3)),
                    hash13(cell + vec3(5.3, 29.9, 13.7))
                ) - 0.5;
                vec3 d = (cell + 0.5 + jit * 0.72) - p;
                minD2  = min(minD2, dot(d, d));
            }
        }
    }
    return 1.0 - saturate(sqrt(minD2) * 1.04);
}

// Broad convective parcels: smoother blending (mergeK) keeps cloud bodies cohesive
vec3 worleyConvectiveCell2D(vec2 p, float mClock, float sheetMode) {
    vec2  base        = floor(p);
    float bestVal     = 0.0;
    float weightH     = 0.5;
    float weightDecay = 0.0;
    float sumW        = 1e-4;
    float mergeK      = mix(0.20, 0.32, sheetMode);

    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            vec2  cell  = base + vec2(float(dx), float(dy));
            vec2  seed0 = hash22(cell);
            float rate  = 0.011 + 0.006 * seed0.x;
            float rawC  = mClock * rate + seed0.y * 11.3;
            float cycId = floor(rawC);
            float phase = rawC - cycId;

            float sprout = smoothstep(0.02, 0.25, phase);
            float vanish = 1.0 - smoothstep(0.62, 0.97, phase);
            float rawEnv = sprout * vanish;
            float env    = mix(rawEnv, 0.78 + 0.22 * rawEnv, sheetMode);
            float decay  = smoothstep(0.46, 0.94, phase) * (1.0 - sheetMode * 0.85);

            vec2  cRnd  = hash22(cell + cycId * vec2(17.3, 29.7));
            float hSeed = hash12(cell + cycId * 7.1 + 31.7);

            vec2  shearDrift = vec2(0.851, 0.525) * (phase * 0.20);
            vec2  center     = cell + 0.5 + (cRnd - 0.5) * 0.50 + shearDrift;
            float invRad     = mix(1.06, 0.72, sheetMode) * mix(1.02, 0.90, decay);
            float puff       = saturate(1.0 - length(center - p) * invRad) * env;

            bestVal      = smaxCloud(bestVal, puff, mergeK);
            float w      = puff * puff + 1e-5 * env;
            float wNorm  = w / (sumW + w);
            weightH     += (hSeed * mix(0.80, 1.05, sprout) - weightH) * wNorm;
            weightDecay += (decay - weightDecay) * wNorm;
            sumW        += w;
        }
    }
    return vec3(bestVal, saturate(weightH), saturate(weightDecay));
}

// Returns vec3(cover, towerHeight, crumbleDecay)
vec3 cloudWeatherField(vec2 worldXZ) {
    float invScale  = 1.0 / max(CLOUD_SCALE, 0.1);
    vec2  wind      = cloudWind();
    float mClock    = cloudMorphClock();
    float cv        = cloudCoverAmount();
    float sheetMode = smoothstep(0.44, 0.88, cv);
    vec2  shifted   = (worldXZ + wind) * invScale;

    // Wider mesoscale warp (1280m) prevents pinching clouds into thin stringy shreds
    vec2 mDrift = vec2(-0.525, 0.851) * (mClock * 10.0);
    vec2 warp   = vec2(
        noise2D((shifted + mDrift) * (1.0 / 1280.0) + vec2(3.7, 9.1)),
        noise2D((shifted - mDrift) * (1.0 / 1280.0) + vec2(14.3, 2.8))
    ) - 0.5;
    vec2 pWarped = shifted + warp * mix(220.0, 360.0, saturate(rainStrength * 0.7 + thunderStrength * 0.6));

    float synoptic = noise2D((pWarped + mDrift * 1.2) * (1.0 / 3200.0)) * 0.58
                   + noise2D((pWarped - mDrift * 1.5) * (1.0 / 1550.0) + 7.3) * 0.42;

    // Larger 840m / 440m convective cells for chunky, substantial cumulus masses
    vec3  convA    = worleyConvectiveCell2D(pWarped * (1.0 / 840.0), mClock, sheetMode);
    vec3  convB    = worleyConvectiveCell2D((pWarped + mDrift * 1.6) * (1.0 / 440.0) + 11.4, mClock * 1.22, sheetMode);

    float rawP   = convA.x * 0.74 + convB.x * 0.26;
    float parcel = smoothstep(0.10, 0.64, rawP);
    float decay  = saturate(mix(convA.z, convB.z, 0.28) * (1.0 - rainStrength * 0.85));

    float fairField  = synoptic * 0.36 + parcel * (0.48 + 0.36 * synoptic);
    float sheetField = synoptic * 0.52 + parcel * 0.44 + 0.12;
    float field      = mix(fairField, sheetField, max(sheetMode, rainStrength * 0.85));

    float lo    = 0.76 - cv * 0.74;
    float cover = smoothstep(lo, lo + 0.25, field);

    float fairTop = mix(0.34, 0.92, smoothstep(0.06, 0.72, cover) * (0.40 + 0.60 * convA.y));
    float tower   = saturate(fairTop * (1.0 - 0.14 * decay) + rainStrength * 0.20 + thunderStrength * 0.30);
    return vec3(cover, tower, decay);
}

float cloudCoverageMap(vec2 worldXZ) { return cloudWeatherField(worldXZ).x; }

float evalCumulusDensityAtHeight(vec3 worldPos, float normH, float mipLod) {
    if (normH <= 0.0 || normH >= 1.0) return 0.0;
    vec3  weather = cloudWeatherField(worldPos.xz);
    float cover   = weather.x;
    if (cover <= 0.002) return 0.0;

    float topH  = weather.y;
    float decay = weather.z;

    float baseLift = 0.14 * smoothstep(0.45, 0.95, decay) * (1.0 - cover * 0.50);
    float baseRamp = smoothstep(baseLift, baseLift + mix(0.11, 0.06, rainStrength), normH);
    float topRamp  = 1.0 - smoothstep(topH * 0.48, topH, normH);
    float profile  = cover * baseRamp * topRamp;
    if (profile <= 0.002) return 0.0;

    float invScale = 1.0 / max(CLOUD_SCALE, 0.1);
    vec2  drift    = cloudWind();
    float mClock   = cloudMorphClock();

    float shearAmt = mix(24.0, 56.0, saturate(decay * 0.60 + rainStrength * 0.55 + thunderStrength * 0.70));
    vec2  shear    = vec2(0.851, 0.525) * (normH * shearAmt);

    vec3 shpA = vec3(
        worldPos.x + drift.x * 1.03 - shear.x,
        worldPos.y - mClock * 5.2,
        worldPos.z + drift.y * 1.03 - shear.y
    ) * invScale;

    vec3 shpB = vec3(
        shpA.x - mClock * 2.6,
        worldPos.y * invScale - mClock * 7.8,
        shpA.z + mClock * 2.2
    );

    // Broad 148m & 68m 3D billows so clouds form big, cohesive cauliflower domes
    float macroBillow = worleyBillow3D(shpA * (1.0 / 148.0));
    float midBillow   = worleyBillow3D(shpB * (1.0 / 68.0) + 2.3);
    float worlMain    = macroBillow * 0.68 + midBillow * 0.32;
    float fbmMain     = valueNoise3D(shpA * (1.0 / 172.0)) * 0.68 + valueNoise3D(shpB * (1.0 / 78.0) + 5.7) * 0.32;

    float pwShape = smoothstep(0.23, 0.79, mix(fbmMain, worlMain, 0.66));

    // Break apart along 148m macro-lobes only (splits into large puffs, never fine crumbs)
    float fringeMask   = saturate(1.10 - cover * 0.80);
    float crumbleBreak = (1.0 - macroBillow) * (0.19 * decay * fringeMask);
    float thresh       = (1.0 - profile * mix(0.93, 0.97, rainStrength)) * 0.79 + crumbleBreak;
    float baseCloud    = saturate((pwShape - thresh) / max(1.0 - thresh, 0.15));
    if (baseCloud <= 0.001) return 0.0;

    // Coarser 48m/26m edge sculpting with restrained warp keeps detached puffs round and plump
    if (mipLod < 0.5 && baseCloud < 0.80) {
        vec3 curlAnim = vec3(mClock * 2.0, -mClock * 3.4, mClock * 1.6) * invScale;
        vec3 warp = vec3(
            valueNoise3D((shpA + curlAnim) * (1.0 / 68.0) + vec3(0.0, 4.1, 8.3)),
            valueNoise3D((shpA - curlAnim) * (1.0 / 68.0) + vec3(9.2, 1.7, 3.4)),
            valueNoise3D((shpB + curlAnim) * (1.0 / 68.0) + vec3(4.5, 8.8, 1.9))
        ) - 0.5;
        vec3  detP     = (shpB + curlAnim * 0.6) * (1.0 / 48.0) + warp * mix(0.36, 0.56, saturate(decay * 0.65 + cloudPostRainMist() * 0.6));
        float wDet     = worleyBillow3D(detP) * 0.72 + worleyBillow3D(detP * 1.85 + 6.1) * 0.28;
        float erode    = mix(wDet * 0.85, 1.0 - wDet, saturate(normH * 1.25));
        float erodeAmt = mix(0.18, 0.31, decay) * (1.0 - 0.30 * rainStrength);
        baseCloud      = saturate((baseCloud - erode * erodeAmt * (1.0 - baseCloud * 0.78)) / 0.84);
    }

    float lwc = mix(0.78, 1.35, saturate(normH * 1.6)) * mix(1.0, 0.85, decay) * mix(0.90, 1.24, rainStrength);
    return saturate(baseCloud * lwc * 1.92);
}

float cloudDensity(vec3 worldPos, float mipLod) {
    return evalCumulusDensityAtHeight(worldPos, (worldPos.y - cloudBase()) / max(cloudSpan(), 1.0), mipLod);
}

#ifdef CLOUD_INTERACTION
bool isCameraNearCloudDeck() {
    return (cameraPosition.y > cloudBase() - 24.0) && (cameraPosition.y < cloudTop() + 24.0);
}

float evalCloudWake(vec3 worldPos, out vec3 vortexShift) {
    vortexShift = vec3(0.0);
    vec3  rel   = worldPos - cameraPosition;
    float dist  = length(rel);
    if (dist > 40.0) return 1.0;

    float t     = frameTimeCounter;
    vec3  vel   = (cameraPosition - previousCameraPosition) / max(frameTime, 1e-3);
    float speed = length(vel);
    if (speed > 120.0) { vel = vec3(0.0); speed = 0.0; }

    float flutter  = valueNoise3D(rel * 0.35 + vec3(t * 0.7, t * 1.1, t * 0.5));
    float cavityR  = (2.6 + 0.08 * speed) * (0.75 + 0.50 * flutter);
    float maskKeep = smoothstep(cavityR * 0.55, cavityR * 1.45, dist);

    if (speed > 1.5) {
        vec3  trailDir = -vel / speed;
        float trailPos = dot(rel, trailDir);
        float trailLen = min(speed * 1.2, 30.0);
        if (trailPos > 0.0 && trailPos < trailLen) {
            float radialOff = length(rel - trailDir * trailPos);
            float coneR     = cavityR * (1.0 - 0.75 * (trailPos / trailLen));
            maskKeep       *= smoothstep(coneR * 0.40, coneR * 1.30, radialOff);
        }
    }

    float nearFalloff = exp(-dist * (1.0 / 7.0));
    vec3  turb = vec3(
        valueNoise3D(rel * 0.20 + t * 0.9),
        valueNoise3D(rel * 0.20 + 7.0 - t * 0.8),
        valueNoise3D(rel * 0.20 + 13.0 + t * 0.7)
    ) - 0.5;
    vortexShift = turb * (12.0 * nearFalloff * (0.6 + 0.02 * speed));

    float elapsed = t - cloudEntry.x;
    if (elapsed < 0.0) elapsed += 3600.0;
    float impact = abs(cloudEntry.y);
    if (impact > 0.01 && elapsed < 4.0) {
        float ringR = 2.0 + 7.0 * sqrt(elapsed);
        float dRing = (dist - ringR) * (1.0 / 2.2);
        maskKeep   += exp(-dRing * dRing) * impact * exp(-elapsed * 0.769) * 1.4;
    }
    return maskKeep;
}
#endif

float evalSphericalCloudHeight(vec3 rayOrigin, vec3 worldPos) {
    vec2  dXZ = worldPos.xz - rayOrigin.xz;
    float rY  = worldPos.y + CLOUD_SHELL_RADIUS;
    return sqrt(dot(dXZ, dXZ) + rY * rY) - CLOUD_SHELL_RADIUS;
}

float cloudShellDensityAt(vec3 rayOrigin, vec3 worldPos, float mipLod) {
    float shellY = evalSphericalCloudHeight(rayOrigin, worldPos);
    float normH  = (shellY - cloudBase()) / max(cloudSpan(), 1.0);
#ifdef CLOUD_INTERACTION
    if (isCameraNearCloudDeck()) {
        vec3  vortexShift;
        float wakeGain = evalCloudWake(worldPos, vortexShift);
        return saturate(evalCumulusDensityAtHeight(worldPos + vortexShift, normH, mipLod) * wakeGain);
    }
#endif
    return evalCumulusDensityAtHeight(worldPos, normH, mipLod);
}

bool intersectCloudShell(vec3 rayOrigin, vec3 rayDir, out float tEnter, out float tExit) {
    float r0   = rayOrigin.y + CLOUD_SHELL_RADIUS;
    float rBot = CLOUD_SHELL_RADIUS + cloudBase();
    float rTop = CLOUD_SHELL_RADIUS + cloudTop();
    float b    = r0 * rayDir.y;

    float dTop = b * b - (r0 * r0 - rTop * rTop);
    if (dTop <= 0.0) { tEnter = 0.0; tExit = 0.0; return false; }
    float sTop = sqrt(dTop);

    float dBot = b * b - (r0 * r0 - rBot * rBot);
    float sBot = dBot > 0.0 ? sqrt(dBot) : 0.0;

    if (r0 < rBot) {
        if (rayDir.y < -0.025) { tEnter = 0.0; tExit = 0.0; return false; }
        tEnter = max(-b + sBot, 0.0);
        tExit  = -b + sTop;
    } else if (r0 <= rTop) {
        tEnter = 0.0;
        float hitInner = (dBot > 0.0) ? (-b - sBot) : -1.0;
        tExit = (hitInner > 0.0) ? hitInner : (-b + sTop);
    } else {
        float hitTop = -b - sTop;
        if (hitTop < 0.0) { tEnter = 0.0; tExit = 0.0; return false; }
        tEnter = hitTop;
        tExit  = (dBot > 0.0 && (-b - sBot) > hitTop) ? (-b - sBot) : (-b + sTop);
    }
    return tExit > tEnter;
}

vec4 volumetricClouds(
    vec3 rayOrigin, vec3 rayDir, float geomDist, float jitter,
    vec3 lightDir, vec3 lightRad, vec3 zenithAmb, vec3 horizAmb
) {
    float tEnter, tExit;
    if (!intersectCloudShell(rayOrigin, rayDir, tEnter, tExit)) return vec4(0.0, 0.0, 0.0, 1.0);
    if (tEnter >= CLOUD_MAX_DIST || tEnter >= geomDist) return vec4(0.0, 0.0, 0.0, 1.0);

    float maxSlabSpan = mix(16000.0, 3800.0, saturate(abs(rayDir.y) * 2.6));
    tExit = min(min(tExit, geomDist), min(tEnter + maxSlabSpan, CLOUD_MAX_DIST));
    if (tExit <= tEnter) return vec4(0.0, 0.0, 0.0, 1.0);

    float yBot      = cloudBase();
    float yTop      = cloudTop();
    float spanH     = max(yTop - yBot, 1.0);
    bool  inDeck    = (rayOrigin.y > yBot && rayOrigin.y < yTop);
    int   stepCount = CLOUD_STEPS;
    float stepLen   = (tExit - tEnter) / float(stepCount);
    float stepGrow  = 1.0;
    if (inDeck) { stepLen = min(stepLen, 4.0); stepGrow = 1.22; }

    float currT    = tEnter + stepLen * jitter;
    float cosTheta = dot(rayDir, lightDir);
    float extCoeff = CLOUD_SIGMA_EXT * CLOUD_DENSITY * (1.0 + 0.28 * rainStrength + 0.20 * thunderStrength);
    float stormDim = (1.0 - 0.44 * rainStrength - 0.22 * thunderStrength) * CLOUD_BRIGHTNESS;
    float hScale   = max(spanH * (1.0 / 240.0), 0.65);

    float lowSun    = (1.0 - smoothstep(0.0, 0.28, abs(lightDir.y))) * step(-0.06, lightDir.y);
    vec3  cloudSun  = lightRad * mix(vec3(1.0), vec3(1.22, 0.96, 0.80), lowSun * 0.62);
    float ph0       = dualLobeCloudPhase(cosTheta, 1.00);
    float ph1       = dualLobeCloudPhase(cosTheta, 0.48);
    float ph2       = dualLobeCloudPhase(cosTheta, 0.20);
    vec3  bellyTint = mix(vec3(0.86, 0.93, 1.06), vec3(0.56, 0.64, 0.82), saturate(rainStrength * 0.65 + thunderStrength * 0.70));

    vec3  accumRad  = vec3(0.0);
    float trans     = 1.0;
    float firstHitT = -1.0;

    for (int i = 0; i < 64; ++i) {
        if (i >= stepCount || currT > tExit) break;
        vec3  samplePos = rayOrigin + rayDir * currT;
        float dens      = cloudShellDensityAt(rayOrigin, samplePos, currT > 9500.0 ? 1.0 : 0.0);
        if (dens > 0.003) {
            if (firstHitT < 0.0) firstHitT = currT;
            float relH   = saturate((evalSphericalCloudHeight(rayOrigin, samplePos) - yBot) / spanH);
            float sunTau = (cloudShellDensityAt(rayOrigin, samplePos + lightDir * (8.0  * hScale), 1.0) * 9.0
                          + cloudShellDensityAt(rayOrigin, samplePos + lightDir * (30.0 * hScale), 1.0) * 23.0
                          + cloudShellDensityAt(rayOrigin, samplePos + lightDir * (82.0 * hScale), 1.0) * 52.0) * extCoeff;
            float multScat  = exp(-sunTau) * ph0 + exp(-sunTau * 0.34) * ph1 * 0.50 + exp(-sunTau * 0.12) * ph2 * 0.24;
            float silverRim = 1.0 + 0.42 * exp(-sunTau * 1.8) * pow(max(cosTheta, 0.0), 3.0);
            vec3 bellyShade = (zenithAmb * mix(0.44, 0.28, rainStrength) + horizAmb * 0.20) * bellyTint;
            vec3 ambIrrad   = mix(bellyShade, zenithAmb * 1.16 + horizAmb * 0.20, smoothstep(0.06, mix(0.74, 0.88, rainStrength), relH));
            vec3 inScat     = (cloudSun * (multScat * silverRim * 0.68) + ambIrrad + horizAmb * (0.14 * (1.0 - relH) * exp(-dens * 1.6))) * stormDim;

            float stepTrans = exp(-extCoeff * dens * stepLen);
            accumRad += trans * inScat * (1.0 - stepTrans);
            trans    *= stepTrans;
            if (trans < 0.01) break;
        }
        currT   += stepLen;
        stepLen *= stepGrow;
    }

    if (firstHitT < 0.0) return vec4(0.0, 0.0, 0.0, 1.0);

    float cloudAlpha = 1.0 - trans;
    float airMix     = 1.0 - exp(-firstHitT * mix(0.000056, 0.000130, rainStrength));
    vec3  aerialCol  = mix(horizAmb * 1.04, zenithAmb * 0.80, saturate(rayDir.y * 3.2)) + cloudSun * (cloudPhaseHG(cosTheta, 0.76) * 0.07);
    accumRad         = mix(accumRad, aerialCol * cloudAlpha, airMix * 0.78);

    float visW = (1.0 - smoothstep(22000.0, CLOUD_MAX_DIST, firstHitT)) * (inDeck ? 1.0 : smoothstep(-0.022, 0.024, rayDir.y));
    return vec4(accumRad * visW, mix(1.0, trans, visW));
}

vec4 cloudsFlat(vec3 rayDir, vec3 lightDir, vec3 lightRad, vec3 zenithAmb) {
    float tEnter, tExit;
    if (!intersectCloudShell(cameraPosition, rayDir, tEnter, tExit)) return vec4(0.0);
    float tMid = mix(tEnter, tExit, 0.35);
    if (tMid > CLOUD_MAX_DIST) return vec4(0.0);

    float cover   = cloudCoverageMap(cameraPosition.xz + rayDir.xz * tMid);
    float opacity = smoothstep(0.05, 0.48, cover) * smoothstep(-0.01, 0.12, rayDir.y) * (1.0 - smoothstep(18000.0, CLOUD_MAX_DIST, tMid)) * 0.90;
    vec3  col     = zenithAmb * 0.82 + lightRad * (0.30 + 0.48 * (1.0 - cover) + 0.58 * pow(max(dot(rayDir, lightDir), 0.0), 6.0));
    return vec4(col * (1.0 - 0.46 * rainStrength - 0.20 * thunderStrength) * CLOUD_BRIGHTNESS, opacity);
}

// +-20 Chunks (320m) Exact 4-Tap 3D Cloud Raycast Shadow
float cloudShadow(vec3 worldPos, vec3 lightDir) {
    if (lightDir.y < 0.035) return 1.0;
    float yBot = cloudBase();
    float span = cloudSpan();
    if (worldPos.y >= yBot + span) return 1.0;

    float distXZ   = length(worldPos.xz - cameraPosition.xz);
    float farBlend = smoothstep(272.0, 344.0, distXZ);

    float planeY  = max(yBot + span * 0.28, worldPos.y + 1.0);
    vec2  projXZ  = worldPos.xz + lightDir.xz * ((planeY - worldPos.y) / lightDir.y);
    float fastCov = cloudCoverageMap(projXZ);
    float shFast  = 1.0 - mix(0.76, 0.92, rainStrength) * CLOUD_SHADOW_STRENGTH * smoothstep(0.24, 0.72, fastCov);
    if (farBlend >= 0.999 || fastCov <= 0.015) return shFast;
#ifndef VOLUMETRIC_CLOUDS
    return shFast;
#endif

    float stepPath = span * 0.22 / max(lightDir.y, 0.08);
    float extCoeff = CLOUD_SIGMA_EXT * CLOUD_DENSITY * (1.0 + 0.28 * rainStrength);
    float tau      = 0.0;

    for (int k = 0; k < 4; ++k) {
        float hFrac  = 0.14 + 0.22 * float(k);
        float tRay   = max((yBot + span * hFrac - worldPos.y) / lightDir.y, 0.0);
        vec3  pRay   = worldPos + lightDir * tRay;
        float shellH = (evalSphericalCloudHeight(cameraPosition, pRay) - yBot) / max(span, 1.0);
        tau         += evalCumulusDensityAtHeight(pRay, shellH, 1.0) * stepPath;
    }

    float sh3D = mix(1.0, max(exp(-tau * extCoeff * 0.64), 0.045), CLOUD_SHADOW_STRENGTH);
    return mix(sh3D, shFast, farBlend);
}

#endif
#endif
