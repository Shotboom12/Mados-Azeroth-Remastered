// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Engine-facing declarations: no Vulkan includes or binary offsets in WorldClient.
namespace HD::VulkanShadows {bool FullCasters();void CaptureNativeMaps();bool TakePcfReload();
// Claude CSM1: true in For Ever mode with hdSunCsm 1 (the sun maps as 4 cascades fitted to the view); first/farZ = hdSunCsmPres/Loin
bool CsmWanted(float& first,float& farZ,bool& fine);} /* Claude CSM2048: fine = hdSunCsm4k */
