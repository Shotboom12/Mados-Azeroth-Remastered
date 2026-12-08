#include "WoW/Source/WorldClient/HD/HdWorldLightingFrame.h"
#include "WoW/Source/WorldClient/HD/HdLightTrace.h"
#include "Engine/Source/Tempest/CImVector.h"
#include "Engine/Source/Tempest/CMath.h"
#include "Engine/Source/ConsoleBase/ConsoleVar.h" // PLUIE3
#include "Engine/Source/ConsoleBase/Types.h" // PLUIE3: CATEGORY_GRAPHICS
#include <algorithm> // PLUIE3

namespace {
    // DayNight composition and render-constant preparation are main-thread work,
    // just like the DNInfo/CurrentLight data this replaces. No render-thread writes.
    HD::WorldLighting::Composition<>& State() {
        // CurrentLight global constructors may call Forget before other TUs initialize.
        static HD::WorldLighting::Composition<> state;
        return state;
    }

    CImVector Packed(HD::WorldLighting::Rgb255 color) {
        return {static_cast<uint8_t>(CMath::fint_(color.b)),
                static_cast<uint8_t>(CMath::fint_(color.g)),
                static_cast<uint8_t>(CMath::fint_(color.r)), 255};
    }
    void Write(const HD::WorldLighting::LightValue& value, HD::WorldLightOutput out) {
        out.sun = Packed(value.colors[HD::WorldLighting::Sun]);
        out.ambient = Packed(value.colors[HD::WorldLighting::SkyAmbient]);
        for (int i = 0; i < 6; ++i) out.sky[i] = Packed(value.colors[HD::WorldLighting::Sky0+i]);
        for (int i = 0; i < 5; ++i) out.clouds[i] = Packed(value.colors[HD::WorldLighting::Orb+i]);
    }
    HD::WorldLighting::LightValue FromPacked(HD::WorldLightInput input) {
        HD::WorldLighting::LightValue value;
        value.colors[HD::WorldLighting::Sun] = {float(input.sun.r), float(input.sun.g), float(input.sun.b)};
        for (int i = HD::WorldLighting::SkyAmbient; i <= HD::WorldLighting::GroundAmbient; ++i)
            value.colors[i] = {float(input.ambient.r), float(input.ambient.g), float(input.ambient.b)};
        for (int i = 0; i < 6; ++i)
            value.colors[HD::WorldLighting::Sky0+i] = {float(input.sky[i].r), float(input.sky[i].g), float(input.sky[i].b)};
        for (int i = 0; i < 5; ++i)
            value.colors[HD::WorldLighting::Orb+i] = {float(input.clouds[i].r), float(input.clouds[i].g), float(input.clouds[i].b)};
        return value;
    }
    void TracePublication() {
        if (!HD::LightTrace::Active()) return;
        HD::LightTrace::Set("world.composition.valid", State().published.valid ? 1.f : 0.f);
        HD::LightTrace::SetRgb("world.composition.horizonRatio", State().published.horizon);
        HD::LightTrace::SetRgb("world.composition.groundRatio", State().published.ground);
    }
}

HD::WorldLightUpdate::WorldLightUpdate(float time) : owner(State().Begin(WorldLightValueAt(nullptr, time))) {}
HD::WorldLightUpdate::~WorldLightUpdate() {
    Finish();
}
void HD::WorldLightUpdate::Finish() {
    if (owner) { State().End(); TracePublication(); owner = false; }
}

void HD::LoadWorldLightFor(const void* key, const LightParamsRec* params, float time,
                          HD::WorldLightOutput out) {
    const auto value = WorldLightValueAt(params, time);
    Write(value, out);
    if (State().Active()) State().Set(key, value);
}

void HD::BlendWorldLightFor(const void* dst, const void* src, float weight,
                           HD::WorldLightOutput out, HD::WorldLightInput input) {
    const auto packedDst = FromPacked({out.sun, out.ambient, out.sky, out.clouds});
    const auto packedSrc = FromPacked(input);
    if (!State().Active()) {
        // Non-world DTO blends (e.g. tools) still use the same For Ever math;
        // no state is published, and no legacy DB colour is consulted.
        Write(WorldLighting::Blend(packedDst, packedSrc, weight), out);
        return;
    }
    // AR1: a light not in the composition (copied by value, built outside Load) joins it
    // with the bytes it holds, so one odd light never degrades the whole frame.
    if (!State().Get(dst)) State().Set(dst, packedDst);
    if (!State().Get(src)) State().Set(src, packedSrc);
    if (State().BlendInto(dst, src, weight)) Write(*State().Get(dst), out);
    else Write(WorldLighting::Blend(packedDst, packedSrc, weight), out);
}

// Claude PLUIE3 (7 dec 2026, choix de Max: cible 60 %): under rain and storm, the whole light of the place (its sun + its
// ambient) never drops below hdPluieLumiere percent of the same place's clear light at the same hour. The storm hides the
// sun, so the missing part is given back to the ambient only (sky, horizon, ground), keeping the storm's own grey-blue hue
// (scaled by luminance); the sun, the sky and the clouds stay For Ever's storm. "Whole light" = ambient + the sun x
// kSunShare x its height in the sky (sunHeight 0 at the horizon or below, 1 straight up): a high sun lights the ground, a low
// one lights few surfaces. Calibrated on the Goldshire bench (clear vs rain photos at 0/6/12/18 h): with a fixed share the
// night and the evening came out at 95-103 % of the clear image. The ambient never goes above twice the clear ambient
// (kMaxLift: no flat glowing world). Clear weather never comes here. 0 = For Ever's storm light as it is.
// PLUIE3b: the floor works on the FINAL light of the place, after the area lights are mixed, never on one light alone.
// Venture Co. (edge of the Stranglethorn light, whose storm keeps a strong sun: 0.95 vs 0.76 clear) mixes with the global
// light, whose storm is dark: lifting the global light alone made the rain 112 % of the clear image. Now each light records
// its clear and storm luminances (StormRecord), they are mixed with the game's own weights (StormMixStart/StormMixBlend), and
// a place whose storm light (its storm sun + its storm ambient) already reaches the target keeps For Ever's storm as it is.
// The storm sun only decides WHETHER to lift: the lift itself still ignores it (at Goldshire it barely shows under the
// clouds; counting it there left noon at 36 % instead of 60 %).
namespace {
    struct PluieLums { float clearSun = 0, stormSun = 0, clearAmb[3] = {}, stormAmb[3] = {}; HD::WorldLighting::Rgb255 clearRgb[3] = {}; };
    PluieLums s_pluieLast, s_pluieMix;
    bool s_pluieLastValid = false, s_pluieMixValid = false;
    float PluieLum(const HD::WorldLighting::Rgb255& c) { return .2126f * c.r + .7152f * c.g + .0722f * c.b; }
    HD::WorldLighting::LightValue PluieValue(const void* key, HD::WorldLightInput in) {
        const HD::WorldLighting::LightValue* v = State().Get(key);
        return v ? *v : FromPacked(in);
    }
}

void HD::StormRecord(const void* clear, const void* storm, HD::WorldLightInput clearIn, HD::WorldLightInput stormIn) {
    const auto c = PluieValue(clear, clearIn), s = PluieValue(storm, stormIn);
    s_pluieLast.clearSun = PluieLum(c.colors[HD::WorldLighting::Sun]);
    s_pluieLast.stormSun = PluieLum(s.colors[HD::WorldLighting::Sun]);
    for (int i = 0; i < 3; ++i) {
        s_pluieLast.clearRgb[i] = c.colors[HD::WorldLighting::SkyAmbient + i];
        s_pluieLast.clearAmb[i] = PluieLum(c.colors[HD::WorldLighting::SkyAmbient + i]);
        s_pluieLast.stormAmb[i] = PluieLum(s.colors[HD::WorldLighting::SkyAmbient + i]);
    }
    s_pluieLastValid = true;
}

void HD::StormMixStart() {
    s_pluieMix = s_pluieLast;
    s_pluieMixValid = s_pluieLastValid;
    s_pluieLastValid = false;
}

void HD::StormMixBlend(float weight) {
    if (!s_pluieLastValid) return;
    s_pluieLastValid = false;
    if (!s_pluieMixValid) return;
    const float t = std::clamp(weight, 0.0f, 1.0f);
    auto mix = [t](float& a, float b) { a += (b - a) * t; };
    mix(s_pluieMix.clearSun, s_pluieLast.clearSun);
    mix(s_pluieMix.stormSun, s_pluieLast.stormSun);
    for (int i = 0; i < 3; ++i) {
        mix(s_pluieMix.clearAmb[i], s_pluieLast.clearAmb[i]);
        mix(s_pluieMix.stormAmb[i], s_pluieLast.stormAmb[i]);
        mix(s_pluieMix.clearRgb[i].r, s_pluieLast.clearRgb[i].r);
        mix(s_pluieMix.clearRgb[i].g, s_pluieLast.clearRgb[i].g);
        mix(s_pluieMix.clearRgb[i].b, s_pluieLast.clearRgb[i].b);
    }
}

void HD::StormAmbientFloor(const void* key, HD::WorldLightOutput out, float stormBlend, float sunHeight) {
    constexpr float kSunShare = 0.8f, kMaxLift = 2.0f; // kSunShare: Goldshire bench, 0.55 = noon 46 %, 1.0 = noon 70 % / evening 81 %
    static CVar* s_target = nullptr;
    if (!s_target) {
        s_target = CVar::Register("hdPluieLumiere", "HD PLUIE3: under rain and storm, the light (sun + ambient) never drops below this percent of the same zone's clear light at the same hour; the missing part goes to the ambient (0 = For Ever's storm light as it is, 60 = default, 100 = as bright as clear weather)", 0, "60", nullptr, CATEGORY_GRAPHICS, false, nullptr, false);
    }
    const bool valid = s_pluieMixValid;
    s_pluieMixValid = false;
    const float k = s_target ? std::clamp(s_target->m_floatValue, 0.0f, 100.0f) / 100.0f : 0.0f;
    const float sb = std::clamp(stormBlend, 0.0f, 1.0f);
    if (k <= 0.0f || sb <= 0.0f || !valid) return;
    const HD::WorldLighting::LightValue* state = State().Get(key);
    HD::WorldLighting::LightValue value = state ? *state : FromPacked({out.sun, out.ambient, out.sky, out.clouds});
    const float h = kSunShare * std::clamp(sunHeight, 0.0f, 1.0f);
    const float clearSun = h * s_pluieMix.clearSun, stormSun = h * s_pluieMix.stormSun;
    bool changed = false;
    for (int i = 0; i < 3; ++i) {
        const float lit = s_pluieMix.clearAmb[i], dark = s_pluieMix.stormAmb[i], target = k * (clearSun + lit);
        // The place's For Ever storm keeps its ambient (Duskwood, Tirisfal, Felwood) or its light (Stranglethorn's strong
        // storm sun): it chose its rain light itself, never touched.
        if (dark >= lit || stormSun + dark >= target) continue;
        const float want = std::min(target, kMaxLift * lit);
        if (want <= dark) continue;
        // The final ambient is lerp(clear, storm, sb): it should be lerp(clear, want, sb).
        auto& c = value.colors[HD::WorldLighting::SkyAmbient + i];
        const float have = PluieLum(c), wanted = lit + (want - lit) * sb;
        if (have >= wanted) continue;
        if (have < 1.0f) {
            const auto& l = s_pluieMix.clearRgb[i];
            const float s = wanted / std::max(lit, 1.0f); // no storm colour to keep: the clear light's, at the wanted level
            c = {std::min(255.0f, l.r * s), std::min(255.0f, l.g * s), std::min(255.0f, l.b * s)};
        } else {
            const float s = wanted / have;
            c = {std::min(255.0f, c.r * s), std::min(255.0f, c.g * s), std::min(255.0f, c.b * s)};
        }
        changed = true;
    }
    if (!changed) return;
    if (state) State().Set(key, value);
    out.ambient = Packed(value.colors[HD::WorldLighting::SkyAmbient]);
}

void HD::CopyWorldLightFor(const void* dst, const void* src) {
    if (State().Active()) State().Copy(dst, src);
}

void HD::ForgetWorldLightFor(const void* key) { State().Forget(key); }

void HD::PublishWorldLightFor(const void* key, HD::WorldLightOutput out) {
    State().Publish(key, FromPacked({out.sun, out.ambient, out.sky, out.clouds}));
    Write(State().published.value, out);
    TracePublication();
}

uint64_t HD::WorldLightRevision() { return State().published.revision; }

bool HD::CurrentWorldHemisphere(float* horizon, float* ground) {
    if (!horizon || !ground) return false;
    if (!State().published.ready) {
        WorldLighting::HemisphereRatios(WorldLightValueAt(nullptr, 0), horizon, ground);
        return false;
    }
    for (int i = 0; i < 3; ++i) {
        horizon[i] = State().published.horizon[i];
        ground[i] = State().published.ground[i];
    }
    return State().published.valid;
}
