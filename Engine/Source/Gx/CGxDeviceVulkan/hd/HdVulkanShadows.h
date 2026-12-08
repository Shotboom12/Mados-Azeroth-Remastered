// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstddef>
#include "wxl/VkRenderApi.h"
namespace HD::VulkanShadows {
struct Settings {
 bool enabled=false, contact=true; uint32_t quality=1, debug=0;
 float strength=1, sunAngle=.00465f, maxPenumbra=1.5f, normalBias=.015f;
 float contactLength=1.5f, contactThickness=.08f, contactStart=.035f, contactStrength=1.0f, tagTolerance=.03f, grassShade=1.0f;
 float extraJitterX=0,extraJitterY=0;
 float pixelScale=1; // HD (Claude) O1: render size / display size (FSR world target), 1 otherwise
 float farBias=.25f; // HD (Claude) O1: hdSunFarBias, receiver-plane bias in texels of slope (0 = none, .71 = full half diagonal)
 bool farFix=true; // HD (Claude) O1: hdSunFarFix (0 = shadows exactly as before O1, for A/B)
 float penumbraMin=.3f; // HD (Claude) SH3: hdSunPenumbraMin, narrowest penumbra radius in yards (soft start of a hill's shadow)
 uint32_t contactOpt=0;
 bool half=true; // Claude DEMI1 hdSunHalf: the PCSS sun worked out on one pixel in four, then enlarged by depth (same to the eye)
 bool halfBlur=true; // Claude DEMI4 hdSunHalfFlou: the enlargement reads 4 x 4 half pixels (tent), the half-size noise smoothed at its own size
 bool halfNoise=true; // Claude DEMI3 hdSunHalfBruit: the half pass reads its rotation noise on the half grid (no diagonal stripes)
 bool halfSlope=true; // Claude DEMI2 hdSunHalfPente: the enlargement's depth test follows the surface's slope (no line every other row on far ground)
 bool feHalf=true; // Claude FEDEMI1 hdSunDemiFe: the For Ever filter at half resolution too
 bool feFilter=false; // Claude FEPCF1 hdSunFiltreFe + hdRendu 1: For Ever's own shadow filter (fixed 32-tap PCF, no PCSS, no noise)
 bool denoise=true; // Claude DEBRUIT1 hdSunDebruit: the penumbra of the sun smoothed over 9 pixels in the blur passes (no grain in the soft shadow of small objects)
 bool adapt=true; // Claude ADAPT1 hdSunAdapt: 8 filter taps first, all lit or all dark ends the pixel (same to the eye)
 bool light=true; // Claude OMBRE1 hdOmbre1: the vertical blur inside the apply pass, the uniform blur windows left as they are, the finer tiles (same image); false = before
 bool temporal=false; // Claude TEMP1 hdSunTemporal: the half pass works out half its pixels a frame (checkerboard), the others from the last frame (reprojected, kept within the fresh neighbours)
 uint32_t tiles=0; // Claude SOLMM1 hdSunTiles: 1 the PCSS skips its taps where the map region is all lit or all dark, 3 control
};
struct NativeMaps {
 VkImageView views[5]{};VkImageLayout layouts[5]{};
 const void* images[5]{}; // HD: wxlvk image, layout re-read at Record (a map can still be a render target at capture)
 uint32_t captured=0,late=0;
 float rows[15][4]{},meta[5][4]{},towardLight[4]{};
 float csm[4]{}; // Claude CSM1: the 4 cascade split depths (yards) when the maps are cascades, zeros otherwise
 uint64_t serial=0;
};
struct alignas(16) Constants {
 float screen[4],view[4],rect[4],projection[4],depth[4],sun[4],settings[4],contact[4],jitter[4];
 float rows[15][4],maps[5][4];
 float extra[4]; // HD (Claude) O1: x = pixelScale (screen-space blur kept the same width on the display), y = farFix; SH3: w = penumbraMin
 float reproj[4][4]; // Claude TEMP1: this frame's view space -> last frame's clip (row vectors)
 float temporal[4]; // Claude TEMP1: x = checkerboard parity, y = 1 the history is usable, zw = last frame's extra jitter (pixels)
 float csm[4]; // Claude CSM1: the cascade split depths (For Ever mode with hdSunCsm), zeros = the maps around the player
 float ao[4]; // Claude AOAMB1: x = AO strength, y = 1 half resolution, z = 1 the apply pass puts the AO on the ambient part (zeros: no AO here)
};
static_assert(sizeof(Constants)==592,"GLSL UBO; no x86 offsets");
inline float Penumbra(float receiver,float blocker,float angularTan,float radius) {
 return std::max(0.0f,receiver-blocker)*angularTan/std::max(2*radius,.001f);
}
inline float DepthTag(float z) {return .505f+.49f*std::clamp((std::log2(std::max(z,.0625f))+4)/16,0.0f,1.0f);}
bool BuildConstants(const WXL_VkStageContext&,const Settings&,const NativeMaps&,Constants&);
class Effect {
public:
 bool Init(const WXL_VkRenderApi*);
 bool Resize(uint32_t,uint32_t);
 bool Record(const WXL_VkStageContext&,const Settings&,const NativeMaps&,const WXL_VkGBuffer&);
 bool Shutdown(uint64_t completedSerial);
 uint64_t LastUsed()const;uint64_t ImageAllocations()const;const char*Error()const;
 Effect()=default;Effect(const Effect&)=delete;Effect&operator=(const Effect&)=delete;
private:struct Impl;Impl*state_=nullptr;
};
bool Init();void Resize();void Record(const WXL_VkStageContext&);bool Shutdown();
void SetSubpixelOffset(float,float);
bool FullCasters();void CaptureNativeMaps();
bool TakePcfReload(); // HD: true once after Mode() flipped s_usePcfFiltering: caller reloads the terrain PCF shaders
}
