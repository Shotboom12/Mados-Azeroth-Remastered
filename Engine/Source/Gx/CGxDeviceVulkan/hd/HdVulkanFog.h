// SPDX-License-Identifier: GPL-3.0-or-later
// HD: standalone Vulkan port of HdFog.cpp's three-layer, 32-step integration.
#pragma once
#include <array>
#include <cstddef>
#include <cstdint>
#include "wxl/VkRenderApi.h"

namespace HD {struct ForeverFog;} // Claude 2026-11-02 kit R1 lot L1
namespace HD::VulkanFog {
// Append this exact point in wxl as documented; there is deliberately no BeforeUi fallback.
constexpr uint32_t Point = 5;
struct alignas(16) Row {float x=0,y=0,z=0,w=0;};
struct alignas(16) Parameters {
    std::array<Row,34> r{}; // exact D3D9 c0..c33
    Row viewport; // normalized offset xy, inverse normalized size zw
    Row extra; // missing projection jitter xy in full-resolution pixels; zero by default
    uint32_t flags[4]{}; // 0: frame working image is BGRA; 1: For Ever structure; 2: RENDU1 classic fog entries (0..4); 3: CIEL1 sky without volume fog (hdRenduCielBrume 0)
    // RENDU1 (Claude 2026-11-28): For Ever's classic surface fog, 4 entries x 14 rows (its cb5 layout =
    // WebWowViewerCpp PSFog), camera-relative world space. Read only when flags[2] > 0 (hdRendu 1).
    std::array<Row,56> classic{};
    // GRILLE1 (Claude 2026-12-01): For Ever's froxel grid (shader passes 5..8). 0 = (1/gx, 1/gy, gx, gy), 1 = (far,
    // slices, frac(frame x 0.618034), history valid), 2 = camera position (view matrix) + w 1 when the 4 CSM1
    // cascades are in, 3..5 = the previous frame's view (world -> view, one column each), 6 = its projection (p0, p5,
    // p8, p9), 8 = the 4 cascade split depths, 9..20 = the 4 cascades' rows (view -> map), 21 = For Ever's per-cascade
    // depth offsets (GRILLE2). PAGES1: 22..24 = view -> page space, 25 = (level-0 depth, levels, table, page size), 26 =
    // (atlas width, height, pages on, page jobs), 27..30 = the jobs (origin x, y, page width, atlas index), 31..33 = the
    // light axes x, y, depth (w: H0, Rz, depth of the anchor), 34 = CASES1 / EAUPROF1, 35 = LAMPES1 (on, g, strength,
    // clusters across), 36 = LAMPES2 (clusters down, lamp count, clusters deep, 0), 37..39 spare.
    std::array<Row,40> grid{};
    // BANC3 (Claude 2026-12-04): the Lumenveil banks in the grid's fill (pass 5), see BankInputs. bank[40].x = 1 when on.
    std::array<Row,48> bank{};
    // BRUIT1 (Claude 2026-12-06): For Ever's fog noise, 4 rows per layer i: 4i, 4i+1 = the two octaves (offset in yards
    // xyz, 1 / tile w: frac((world - offset) x w)), 4i+2 = tint of the thin parts (rgb, linear) + strength x weight
    // (w, 0 = no noise), 4i+3 = (1 / octaves on, octave 0 on, octave 1 on, 0).
    std::array<Row,12> noise{};
};
static_assert(sizeof(Parameters)==592+896+640+768+192 && offsetof(Parameters,viewport)==544 && offsetof(Parameters,grid)==1488 && offsetof(Parameters,bank)==2128 && offsetof(Parameters,noise)==2896,"std140 fog layout");
// BANC3 (Claude 2026-12-04): For Ever exact + hdLvBancs 1: Lumenveil hands its banks to the grid each frame (its
// point 5 stage, order 90, runs before the fog's order 100). rows = the shader's fog.bank[0..47] (see HdVulkanFog.comp);
// noise = its drift noise volume, floors = its floor map (both GENERAL, nothing writes them during the fog stage).
struct BankInputs {
    uint64_t serial=0;
    VkImageView noise{},floors{};
    VkImageLayout noiseLayout=VK_IMAGE_LAYOUT_GENERAL,floorsLayout=VK_IMAGE_LAYOUT_GENERAL;
    std::array<Row,48> rows{};
};
void PublishBanks(const BankInputs& banks);
bool GridBanks(); // the grid will draw the banks this frame (For Ever exact, hdRenduFeGrille 1): Lumenveil then skips its own
// LAMPES1 (Claude 2026-12-07): For Ever exact + grid: Lumenveil hands its lamps of this frame to the grid (its point 5 stage,
// order 90, runs before the fog's order 100), which lights its cells as For Ever's volumefoglightscatter does.
// world = 8 floats per lamp: world position xyz, reach (yards), colour rgb (Lumenveil's haze colour of the lamp), 0.
struct LampInputs {
    static constexpr uint32_t kMax=1024;
    uint64_t serial=0;
    uint32_t count=0;
    std::array<float,kMax*8> world{};
};
void PublishLamps(const LampInputs& lamps);
// hdRenduFeLampes 2 (default 0 = Lumenveil halos, Max 2026-12-07) with the grid on this frame: the lamps glow in the grid only, Lumenveil skips its halos
bool GridLampsReplaceHalos();
struct ShadowMaps {
    uint64_t serial=0;
    VkImageView view[4]{};      // 0..2 = the three bands; 3 = the 20 yd map (GRILLE1: CSM1's first cascade)
    VkImageLayout layout[4]{};
    bool comparison=false; // depth maps: linear hardware compare; raw R32F: point compare in shader
    bool csm=false;        // GRILLE1: CSM1 drew the 4 cascades this frame (view[3] valid, splits/rows below)
    float splits[4]{};
    float rows[12][4]{};   // s_shadowMatrices[0..11]: cascade c = rows 3c..3c+2
};
// Fill projection, camera rotation and viewport from THIS frame; keep layer/lighting rows.
// Refuses reversed-Z/orthographic projections instead of silently changing the D3D9 formula.
bool Prepare(const WXL_VkStageContext& ctx,Parameters& parameters);
float Phase(float cosine,float g);
float TonePeak(float peak);
class Effect {
public:
    bool Init(const WXL_VkRenderApi* api);
    // FEFOG1: scale 2 or 4 = the march at 1/2 or 1/4 on each axis. GRILLE1: cell > 0 = For Ever's froxel grid, one cell
    // per cell x cell pixels, slices 64/96/128/192 (the march is then not used, scale is 1)
    bool Resize(uint32_t width,uint32_t height,uint32_t scale=1,uint32_t cell=0,uint32_t slices=0);
    bool Record(const WXL_VkStageContext& ctx,const Parameters& parameters,const ShadowMaps& maps={},const BankInputs* banks=nullptr,
                const LampInputs* lamps=nullptr);
    bool Shutdown(uint64_t completedSerial);
    bool CurrentScatter(uint64_t serial,VkImageView& view,VkExtent2D& extent) const;
    uint64_t LastUsed() const;
    const char* Error() const;
    // PAGES1 (Claude 2026-12-01): the terrain the far shadow pages are drawn from. tiles: 2 rows of 4 floats per tile
    // (origin x, y, vertices per side n, first height; row step x, y, column step x, y), heights: n x n world z each.
    // A new signature replaces the lists (the pages are then drawn again); the same one keeps them.
    void SetTerrain(const float* tiles,uint32_t tileCount,const float* heights,uint32_t heightCount,uint64_t signature);
    void SetPages(bool on,uint32_t perFrame);
    Effect()=default;
    Effect(const Effect&)=delete;
    Effect& operator=(const Effect&)=delete;
private:
    struct Impl;
    Impl* state_=nullptr;
};
// Engine-owner wrappers. Init after device creation; Resize before BeginWorld; Record is the stage.
// Dispatchers replace the three WorldFrame fog calls: D3D9 keeps its original functions;
// Vulkan uses only the exact EndWorld boundary before SpellVisualsTick.
bool Init();
void Resize();
void BeginWorld();
void EndWorld();
void FinishWorld();
void ReachBoundary();
void Record(const WXL_VkStageContext& ctx);
bool Shutdown();
bool CurrentScatter(uint64_t serial,VkImageView& view,VkExtent2D& extent);
float ForeverFogHere(HD::ForeverFog& fog); // Forever fog at the camera and its weight (0 = none), read only
float ForeverFogHereAt(HD::ForeverFog& fog,float bandTime); // Claude 2026-11-13 lot LV10: same place, any time (0-2880), clear weather
bool ReferenceRequested();                 // hdFog asked this frame (the native fog may still skip)
void SetSubpixelOffset(float x,float y);
}
