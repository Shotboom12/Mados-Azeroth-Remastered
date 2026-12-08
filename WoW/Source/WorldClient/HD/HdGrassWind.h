#ifndef WOW_SOURCE_WORLDCLIENT_HD_HDGRASSWIND_H
#define WOW_SOURCE_WORLDCLIENT_HD_HDGRASSWIND_H

// Waystone HD: grass wind and grass parting around the player (not part of the original client).
// Algorithm and default values adapted from wxl-grasswind (WarcraftXL, by iThorgrim, GPLv3,
// https://www.gnu.org/licenses/): WarcraftXL patches Blizzard's grass bytecode, here the same motion lives in our own
// HLSL grass vertex shader (HdDetailDoodad.cpp, function GrassOffset) and the constants go in c53..c59.
//   - wind: two travelling sine waves in the world plane plus a small downwind lean; the blade bends with
//     ((1 - uv.y - anchor) / (1 - anchor))^2 (uv.y is 1 at the foot of the blade, 0 at its tip), so the foot never
//     moves, on flat ground or on a slope; a per-blade spread of amplitude and phase, less sway far away;
//   - parting: blades inside a radius around the camera's target (the player, or what the player rides) lean away from it,
//     strongest at the centre, only the part of the blade higher than 0.3 yd above the player's feet, and times
//     the blade weight (not in WarcraftXL: on a slope above the player the foot of the blade must not move either).
//   hdGrassWind 1 = wind on (default), 0 = off
//   hdGrassWindSpeed      wave speed in yards per second (default 3)
//   hdGrassWindDirection  where the wind goes, degrees in the world plane (default 45)
//   hdGrassWindStrength   sway multiplier (default 1 = WarcraftXL's amplitudes)
//   hdGrassReact 1 = grass parts around the player (default), 0 = off
//   hdGrassReactRadius    radius of the parting in yards (default 2)
// Works only while our grass shaders are in place (hdGrassLight 1, 2 or 3).

namespace HD {
    // Registers the cvars above (once).
    void GrassWindRegister();

    // Once per frame, before the grass chunks are drawn: advances the wave phases, reads the player's position.
    void GrassWindPrepare();

    // c53..c59 (28 floats) for one grass chunk. chunkOffset = the chunk's translation in the grass world matrix
    // (CWorldScene::RenderDetailDoodads: chunk->m_topLeftCoords - CWorldScene::s_activeWorldView).
    void GrassWindConstants(float chunkOffsetX, float chunkOffsetY, float chunkOffsetZ, float* out);

    // Claude HERBE2 (2026-12-07): the frame-wide part of c53..c59 and the render origin, as GrassWindConstants uses
    // them now. The grass motion vectors (hd/fsr/HdFsrWind.cpp) take this frame's and the previous frame's and give
    // the GPU only their difference: previous constants = current constants + that difference, for every chunk.
    struct GrassWindMotionState {
        double phase1 = 0.0, phase2 = 0.0;          // the waves' phases before k . chunk corner
        float dir1[2] = {}, dir2[2] = {};           // c56.zw, c57.zw
        float amp1[2] = {}, amp2[2] = {};           // c56.xy, c57.xy
        float push = 0.0f, on = 0.0f, radius = 0.0f;// c54.w, c59.w, c55.y
        bool havePlayer = false;
        double player[3] = {};                      // the player (c54.xyz = player - chunk corner)
        double view[3] = {};                        // CWorldScene::s_activeWorldView (chunk translation = corner - view)
    };
    // False until GrassWindPrepare has run once.
    bool GrassWindMotion(GrassWindMotionState* out);
}

#endif
