#include <cstdio> // SOLEIL1: snprintf
#include "WoW/Source/WorldClient/HD/HdTime.h"
// SPDX-License-Identifier: GPL-3.0-or-later
// HD: HdFog.cpp port. No dependency on the Cata water or the AO module.
#include "HdVulkanFog.h"
#if defined(WOWDECOMP_LUMEN) && !defined(HD_FOG_STANDALONE)
#include "lumen/LvClient.h" // Claude 2026-11-02 kit R1 lot L1: R2 boundaries (point 5)
namespace {bool LumenComposedFog(uint64_t s){return HD::Lumen::Client::ComposedFog(s);}bool LumenNeedsBeforeSpells(){return HD::Lumen::Client::NeedsBeforeSpells();}}
#else
namespace {bool LumenComposedFog(uint64_t){return false;}bool LumenNeedsBeforeSpells(){return false;}} // WOWDECOMP_LUMEN OFF: exactly the old fog
#endif
#include <algorithm>
#include <chrono> // BRUIT1: the noise drift
#include <cmath>
#include <cstring>
#include <initializer_list>
#include <new>
#include <vector>
#ifndef HD_FOG_STANDALONE
#include "Engine/Source/ConsoleBase/ConsoleVar.h"
#include "Engine/Source/ConsoleBase/Types.h"
#include "Engine/Source/Gx/CGxTex.h"
#include "Engine/Source/Gx/CGxDevice/CGxDevice.h"
#include "Engine/Source/Gx/Types.h"
#include "Engine/Source/Gx/GxSeam.h" // HD (Claude): g_gxCataPlane, read only
#include "Engine/Source/Services/Texture.h"
#include "Engine/Source/ShaderEffect/ShadowCache.h"
#include "WoW/Source/WorldClient/DayNight__DNInfo.h"
#include "WoW/Source/WorldClient/Map.h" // PAGES1: the relief drawn into the far shadow pages (read only)
#include "WoW/Source/WorldClient/MapChunk.h"
#include "WoW/Source/WorldClient/MapLowDetail.h"
#include "WoW/Source/WorldClient/HD/HdForever.h"
#include "WoW/Source/WorldClient/HD/HdFog.h"
#include "WoW/Source/DB/Rec/LightRec.h"
#include "native/Slots.hpp"
#include "native/Present.hpp"
#include "stages/Chain.hpp"
#include "wxl/Script.hpp"
#endif

namespace HD::VulkanFog {
namespace {
#include "shaders/fog/HdVulkanFog.spv.h"
#include "shaders/fog/HdFogBlueNoise.h" // GRILLE1
    bool Invert(const float* m, float* out) {
        float inv[16];
        inv[0] = m[5] * m[10] * m[15] - m[5] * m[11] * m[14] - m[9] * m[6] * m[15] + m[9] * m[7] * m[14] + m[13] * m[6] * m[11] - m[13] * m[7] * m[10];
        inv[4] = -m[4] * m[10] * m[15] + m[4] * m[11] * m[14] + m[8] * m[6] * m[15] - m[8] * m[7] * m[14] - m[12] * m[6] * m[11] + m[12] * m[7] * m[10];
        inv[8] = m[4] * m[9] * m[15] - m[4] * m[11] * m[13] - m[8] * m[5] * m[15] + m[8] * m[7] * m[13] + m[12] * m[5] * m[11] - m[12] * m[7] * m[9];
        inv[12] = -m[4] * m[9] * m[14] + m[4] * m[10] * m[13] + m[8] * m[5] * m[14] - m[8] * m[6] * m[13] - m[12] * m[5] * m[10] + m[12] * m[6] * m[9];
        inv[1] = -m[1] * m[10] * m[15] + m[1] * m[11] * m[14] + m[9] * m[2] * m[15] - m[9] * m[3] * m[14] - m[13] * m[2] * m[11] + m[13] * m[3] * m[10];
        inv[5] = m[0] * m[10] * m[15] - m[0] * m[11] * m[14] - m[8] * m[2] * m[15] + m[8] * m[3] * m[14] + m[12] * m[2] * m[11] - m[12] * m[3] * m[10];
        inv[9] = -m[0] * m[9] * m[15] + m[0] * m[11] * m[13] + m[8] * m[1] * m[15] - m[8] * m[3] * m[13] - m[12] * m[1] * m[11] + m[12] * m[3] * m[9];
        inv[13] = m[0] * m[9] * m[14] - m[0] * m[10] * m[13] - m[8] * m[1] * m[14] + m[8] * m[2] * m[13] + m[12] * m[1] * m[10] - m[12] * m[2] * m[9];
        inv[2] = m[1] * m[6] * m[15] - m[1] * m[7] * m[14] - m[5] * m[2] * m[15] + m[5] * m[3] * m[14] + m[13] * m[2] * m[7] - m[13] * m[3] * m[6];
        inv[6] = -m[0] * m[6] * m[15] + m[0] * m[7] * m[14] + m[4] * m[2] * m[15] - m[4] * m[3] * m[14] - m[12] * m[2] * m[7] + m[12] * m[3] * m[6];
        inv[10] = m[0] * m[5] * m[15] - m[0] * m[7] * m[13] - m[4] * m[1] * m[15] + m[4] * m[3] * m[13] + m[12] * m[1] * m[7] - m[12] * m[3] * m[5];
        inv[14] = -m[0] * m[5] * m[14] + m[0] * m[6] * m[13] + m[4] * m[1] * m[14] - m[4] * m[2] * m[13] - m[12] * m[1] * m[6] + m[12] * m[2] * m[5];
        inv[3] = -m[1] * m[6] * m[11] + m[1] * m[7] * m[10] + m[5] * m[2] * m[11] - m[5] * m[3] * m[10] - m[9] * m[2] * m[7] + m[9] * m[3] * m[6];
        inv[7] = m[0] * m[6] * m[11] - m[0] * m[7] * m[10] - m[4] * m[2] * m[11] + m[4] * m[3] * m[10] + m[8] * m[2] * m[7] - m[8] * m[3] * m[6];
        inv[11] = -m[0] * m[5] * m[11] + m[0] * m[7] * m[9] + m[4] * m[1] * m[11] - m[4] * m[3] * m[9] - m[8] * m[1] * m[7] + m[8] * m[3] * m[5];
        inv[15] = m[0] * m[5] * m[10] - m[0] * m[6] * m[9] - m[4] * m[1] * m[10] + m[4] * m[2] * m[9] + m[8] * m[1] * m[6] - m[8] * m[2] * m[5];
        float det = m[0] * inv[0] + m[1] * inv[4] + m[2] * inv[8] + m[3] * inv[12];
        if (fabsf(det) < 1e-12f) return false;
        det = 1.0f / det;
        for (int i = 0; i < 16; i++) out[i] = inv[i] * det;
        return true;
    }
    // GRILLE1: binding 0 the parameters; 2 the frame, 9/10 the scatter images, 11/14 the grid volumes (storage); the
    // rest sampled: 1 depth, 3..8 the band maps, 12 injection/integrated, 13 previous blend, 15 blue noise, 16/17 the
    // 20 yd map (CSM1's first cascade)
    // PAGES1: 19 page table, 20 atlas (float), 21 atlas (uint, storage), 22/23 terrain tiles and heights (storage buffers)
    // BANC3: 24 = Lumenveil's drift noise (3D, wrapped sampler with mips), 25 = its floor map
    // BRUIT1: 26 = For Ever's fog noise (3D, wrapped)
    // PHASE1: 27 = For Ever's phase table (2D, linear, clamped)
    constexpr uint32_t Bindings=30; // LAMPES1: 28 = the lamps, 29 = their clusters (storage buffers)
    // GRILLE2: 18 = the final (blended) volume, sampled
    // PHASE1 (Claude 2026-12-06): For Ever reads the sun's phase from a table (its t8, volumefogglobalfog) at u = 1 -
    // ((1 - cos) / 2)^(1/3), v = the layer's g (0..1 in its data). Its table is not in the files we have: this one holds
    // our curve (Phase, 1 toward the sun) at the texel centres, R32F, made once here. 512 x 256: against the curve, at
    // most 0.012 of the sun's peak (g = 0 looking away from the sun: v clamped to the first row), less elsewhere.
    constexpr uint32_t kPhaseU=512,kPhaseV=256;
    void MakePhaseTable(std::vector<float>& out) {
        out.resize(size_t(kPhaseU)*kPhaseV);
        for(uint32_t y=0;y<kPhaseV;++y) {
            const float g=(float(y)+.5f)/float(kPhaseV);
            for(uint32_t x=0;x<kPhaseU;++x) {
                const float t=1.0f-(float(x)+.5f)/float(kPhaseU); // ((1 - cos) / 2)^(1/3)
                out[size_t(y)*kPhaseU+x]=Phase(1.0f-2.0f*t*t*t,g);
            }
        }
    }
    // BRUIT1 (Claude 2026-12-06): the fog noise volume, kFogNoise^3 R8, made once here. For Ever's own texture (its t2)
    // is set by its engine and not in the files we have: this one is a tileable gradient noise as coa-vfog makes it
    // (4 cells across, 3 finer octaves at half gain), its values spread evenly over 0..1 (median 0.5).
    constexpr uint32_t kFogNoise=64;
    void MakeFogNoise(std::vector<uint8_t>& out) {
        const uint32_t n=kFogNoise;std::vector<float> v(size_t(n)*n*n,0.0f);
        auto hash=[](uint32_t x,uint32_t y,uint32_t z,uint32_t o){uint32_t h=x*73856093u^y*19349663u^z*83492791u^o*2654435761u;
            h^=h>>13;h*=0x5bd1e995u;h^=h>>15;return h;};
        float gain=1.0f;
        for(uint32_t o=0,cells=4;o<4;++o,cells*=2,gain*=.5f) {
            const float step=float(cells)/float(n);
            for(uint32_t z=0;z<n;++z) for(uint32_t y=0;y<n;++y) for(uint32_t x=0;x<n;++x) {
                const float p[3]={x*step,y*step,z*step};int i0[3];float f[3],u[3];
                for(int a=0;a<3;++a) {i0[a]=int(std::floor(p[a]));f[a]=p[a]-float(i0[a]);u[a]=f[a]*f[a]*f[a]*(f[a]*(f[a]*6.0f-15.0f)+10.0f);}
                float corner[8];
                for(int c=0;c<8;++c) {
                    const int d[3]={c&1,(c>>1)&1,(c>>2)&1};
                    const uint32_t h=hash(uint32_t(i0[0]+d[0])%cells,uint32_t(i0[1]+d[1])%cells,uint32_t(i0[2]+d[2])%cells,o);
                    // one of the 12 cube edge directions
                    static const float g[12][3]={{1,1,0},{-1,1,0},{1,-1,0},{-1,-1,0},{1,0,1},{-1,0,1},{1,0,-1},{-1,0,-1},{0,1,1},{0,-1,1},{0,1,-1},{0,-1,-1}};
                    const float* gv=g[h%12];
                    corner[c]=gv[0]*(f[0]-d[0])+gv[1]*(f[1]-d[1])+gv[2]*(f[2]-d[2]);
                }
                auto lerp=[](float a,float b,float t){return a+(b-a)*t;};
                const float x0=lerp(corner[0],corner[1],u[0]),x1=lerp(corner[2],corner[3],u[0]),x2=lerp(corner[4],corner[5],u[0]),x3=lerp(corner[6],corner[7],u[0]);
                v[(size_t(z)*n+y)*n+x]+=gain*lerp(lerp(x0,x1,u[1]),lerp(x2,x3,u[1]),u[2]);
            }
        }
        // rank -> 0..255: the values spread evenly, the median at the middle
        std::vector<uint32_t> order(v.size());for(uint32_t i=0;i<order.size();++i) order[i]=i;
        std::sort(order.begin(),order.end(),[&](uint32_t a,uint32_t b){return v[a]<v[b];});
        out.assign(v.size(),0);
        for(size_t r=0;r<order.size();++r) out[order[r]]=uint8_t((r*256)/order.size());
    }
    VkDescriptorType BindingType(uint32_t i) {
        if(i==0) return VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER;
        if(i==22||i==23||i==28||i==29) return VK_DESCRIPTOR_TYPE_STORAGE_BUFFER; // PAGES1, LAMPES1
        if(i==2||i==9||i==10||i==11||i==14||i==21) return VK_DESCRIPTOR_TYPE_STORAGE_IMAGE;
        return VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    }
}
float Phase(float cosine,float g) {
    g=std::clamp(g,-.95f,.95f);
    float k=(1-g)/std::sqrt(std::max(1+g*g-2*g*cosine,1e-4f));return k*k*k;
}
float TonePeak(float peak) {return peak>.7f?.7f+.3f*(1-std::exp(-(peak-.7f)/.3f)):peak;}
bool Prepare(const WXL_VkStageContext& ctx,Parameters& parameters) {
    if(!ctx.sceneValid || !ctx.scene || !ctx.extent.width || !ctx.extent.height || ctx.extent.width>16384 || ctx.extent.height>16384) return false;
    const float* p=ctx.scene->projection;const auto& vp=ctx.viewport;
    for(int i=0;i<16;++i) if(!std::isfinite(p[i]) || !std::isfinite(ctx.scene->view[i])) return false;
    if(p[0]==0 || p[5]==0 || p[11]!=1 || p[15]!=0 || p[10]<=0 || p[14]>=0 ||
       !std::isfinite(vp.minDepth) || !std::isfinite(vp.maxDepth) || vp.maxDepth<=vp.minDepth ||
       !std::isfinite(vp.width) || !std::isfinite(vp.height) || vp.width<=0 || vp.height<=0 ||
       !std::isfinite(vp.x) || !std::isfinite(vp.y)) return false;
    float inv[16];if(!Invert(ctx.scene->view,inv)) return false;
    Parameters next=parameters;
    next.r[0]={1.0f/float(ctx.extent.width),1.0f/float(ctx.extent.height),p[10],p[14]};
    next.r[1]={p[0],p[5],p[8],p[9]};
    for(int i=0;i<3;++i) next.r[2+i]={inv[i*4],inv[i*4+1],inv[i*4+2],0};
    next.r[7].x=vp.minDepth;next.r[7].y=vp.maxDepth;
    next.viewport={vp.x/float(ctx.extent.width),vp.y/float(ctx.extent.height),float(ctx.extent.width)/vp.width,float(ctx.extent.height)/vp.height};
    next.flags[0]=ctx.swapRB;
    if(next.r[5].w<=0 || next.r[8].x<=0 || next.r[8].y<=0) return false;
    for(const Row& r:next.r) if(!std::isfinite(r.x)||!std::isfinite(r.y)||!std::isfinite(r.z)||!std::isfinite(r.w)) return false;
    if(!std::isfinite(next.extra.x)||!std::isfinite(next.extra.y)) return false;
    parameters=next;return true;
}
struct Effect::Impl {
    const WXL_VkRenderApi* api=nullptr;WXL_VkDeviceInfo device{};
    const char* error="";uint32_t width=0,height=0;uint64_t last=0;
    VkDescriptorSetLayout setLayout{};VkPipelineLayout layout{};VkPipeline pipeline{};VkDescriptorPool pool{};
    VkPipeline march{},blurH{},composite{},blurV{}; // HD: the march + two depth-aware blurs (the shafts' grain); FEFOG1: blurV = the reduced march's vertical blur
    uint32_t scale=1,lowWidth=0,lowHeight=0; // FEFOG1: the scatter images' size, 1/scale of the screen on each axis
    VkSampler point{},comparison{};
    uint32_t failedWidth=0,failedHeight=0;
    struct Slot {void* handle=nullptr;WXL_VkBufferInfo buffer{};VkDescriptorSet set{};uint64_t serial=0;
        void* scatter[2]{};WXL_VkImageInfo scatterInfo[2]{};bool shareScatter=false;}; // HD: RGBA16F in-scatter + transmittance, A then B
    std::array<Slot,8> slots{};
    // GRILLE1 (Claude 2026-12-01): For Ever's froxel grid. vol[0] = injection, then the integrated volume; vol[1], vol[2]
    // = the temporally blended injection, this frame's and the previous one's in turn. One set for all frame slots:
    // the frames run in order on the one queue and every pass starts behind a barrier.
    VkPipeline inject{},temporal{},integrate{},apply{};
    struct Volume {VkImage image{};VkDeviceMemory memory{};VkImageView view{};uint64_t last=0;};
    std::array<Volume,3> vol{};
    Volume fogNoise{};void* fogNoiseUpload=nullptr;WXL_VkBufferInfo fogNoiseBuffer{}; // BRUIT1, copied in with the blue noise
    std::array<Volume,12> retired{}; // volumes of an older size, destroyed once their last frame has completed
    uint32_t cell=0,gridW=0,gridH=0,gridN=0,failedCell=0,failedW=0,failedH=0;
    bool gridFresh=false; // the volumes were just created: UNDEFINED -> GENERAL on the next frame
    uint64_t frames=0,lastGridSerial=0,completedSeen=0;bool havePrev=false;
    float prevView[16]{},prevProj[4]{};
    void* noise=nullptr;WXL_VkImageInfo noiseInfo{};void* noiseUpload=nullptr;WXL_VkBufferInfo noiseBuffer{};bool noiseReady=false;
    void* phase=nullptr;WXL_VkImageInfo phaseInfo{};void* phaseUpload=nullptr;WXL_VkBufferInfo phaseBuffer{}; // PHASE1, copied in with the noises
    VkSampler linear{};
    VkSampler wrap{}; // BANC3: Lumenveil's LvWrap (linear, mips, repeat) for its drift noise
    VkPhysicalDeviceMemoryProperties memory{};
    // PAGES1 (Claude 2026-12-01): For Ever's far shadow map by pages. Its sampling (PageShadow in the shader) is its
    // own: levels by view depth, a table of pages per level read with wrap-around, a depth atlas. The values its engine
    // sends (cb2[135], cb2[136]) are not readable; ours: level 0 for the first 64 yd of view depth, 5 levels (to 1024
    // yd and beyond: the last level holds everything up to its window), 8 x 8 pages of 128 texels per level.
    // Two sets of pages: the one read, and the one being drawn for a new sun direction or new terrain, which takes
    // over once complete (no frame without far shadow while the sun moves).
    static constexpr uint32_t kLevels=5,kTable=8,kPage=128,kPerRow=20,kSetPages=kLevels*kTable*kTable;
    static constexpr float kBase=128.0f,kH0=256.0f,kRz=8000.0f;
    VkPipeline pageClear{},pageDraw{};
    VkPipeline tileDepth{}; // CASES1 (Claude 2026-12-05): pass 11, each column's farthest pixel depth
    VkPipeline lampCluster{}; // LAMPES2 (Claude 2026-12-07): pass 12, For Ever's lamp clusters built on the GPU
    VkImage atlas{};VkDeviceMemory atlasMemory{};VkImageView atlasU{},atlasF{};
    VkImage table{};VkDeviceMemory tableMemory{};VkImageView tableView{};
    bool pagesFresh=true;
    std::array<void*,8> tableUpload{};std::array<WXL_VkBufferInfo,8> tableBuffer{};
    void* tiles=nullptr;WXL_VkBufferInfo tilesInfo{};void* heights=nullptr;WXL_VkBufferInfo heightsInfo{};
    uint32_t tileCount=0;uint64_t terrainSig=0;
    // LAMPES1 (Claude 2026-12-07): per frame slot, the lamps (2 vec4 each) and For Ever's clusters (33 uints each)
    std::array<void*,8> lampBuf{},clusterBuf{};std::array<WXL_VkBufferInfo,8> lampInfo{},clusterInfo{};
    std::array<size_t,8> clusterBytes{};
    bool pagesOn=false;uint32_t pagesPerFrame=4;
    struct PageSet {
        float r[3]{},u[3]{},f[3]{},anchor[3]{};uint64_t terrain=0;bool used=false;
        std::array<int32_t,kSetPages> gx{},gy{};std::array<bool,kSetPages> valid{};
    };
    PageSet sets[2];int current=-1,next=-1;
    bool CreatePageImages() {
        auto memoryFor=[&](VkImage image,VkDeviceMemory& out) {
            VkMemoryRequirements req{};GetImageMemoryRequirements(device.device,image,&req);uint32_t type=UINT32_MAX;
            for(uint32_t i=0;i<memory.memoryTypeCount;++i) if((req.memoryTypeBits&(1u<<i))&&(memory.memoryTypes[i].propertyFlags&VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)) {type=i;break;}
            VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};ai.allocationSize=req.size;ai.memoryTypeIndex=type;
            return type!=UINT32_MAX&&AllocateMemory(device.device,&ai,nullptr,&out)==VK_SUCCESS&&BindImageMemory(device.device,image,out,0)==VK_SUCCESS;
        };
        VkImageCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};ci.flags=VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT;ci.imageType=VK_IMAGE_TYPE_2D;
        ci.format=VK_FORMAT_R32_UINT;ci.extent={kPerRow*kPage,(2*kSetPages+kPerRow-1)/kPerRow*kPage,1};ci.mipLevels=1;ci.arrayLayers=1;
        ci.samples=VK_SAMPLE_COUNT_1_BIT;ci.tiling=VK_IMAGE_TILING_OPTIMAL;ci.usage=VK_IMAGE_USAGE_STORAGE_BIT|VK_IMAGE_USAGE_SAMPLED_BIT;
        if(CreateImage(device.device,&ci,nullptr,&atlas)!=VK_SUCCESS||!memoryFor(atlas,atlasMemory)) return false;
        VkImageViewCreateInfo vi{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};vi.image=atlas;vi.viewType=VK_IMAGE_VIEW_TYPE_2D;vi.format=VK_FORMAT_R32_UINT;
        vi.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
        if(CreateImageView(device.device,&vi,nullptr,&atlasU)!=VK_SUCCESS) return false;
        vi.format=VK_FORMAT_R32_SFLOAT;if(CreateImageView(device.device,&vi,nullptr,&atlasF)!=VK_SUCCESS) return false;
        VkImageCreateInfo ti=ci;ti.flags=0;ti.extent={kTable,kTable,1};ti.arrayLayers=kLevels;ti.usage=VK_IMAGE_USAGE_SAMPLED_BIT|VK_IMAGE_USAGE_TRANSFER_DST_BIT;
        if(CreateImage(device.device,&ti,nullptr,&table)!=VK_SUCCESS||!memoryFor(table,tableMemory)) return false;
        VkImageViewCreateInfo tv{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};tv.image=table;tv.viewType=VK_IMAGE_VIEW_TYPE_2D_ARRAY;tv.format=VK_FORMAT_R32_UINT;
        tv.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,kLevels};
        return CreateImageView(device.device,&tv,nullptr,&tableView)==VK_SUCCESS;
    }
    void DestroyPageImages() {
        for(VkImageView v:{atlasU,atlasF,tableView}) if(v) DestroyImageView(device.device,v,nullptr);
        for(VkImage i:{atlas,table}) if(i) DestroyImage(device.device,i,nullptr);
        for(VkDeviceMemory m:{atlasMemory,tableMemory}) if(m) FreeMemory(device.device,m,nullptr);
        atlasU=atlasF=tableView=VK_NULL_HANDLE;atlas=table=VK_NULL_HANDLE;atlasMemory=tableMemory=VK_NULL_HANDLE;
    }
#define FOG_FUNCTIONS(X) X(CreateDescriptorSetLayout) X(DestroyDescriptorSetLayout) X(CreatePipelineLayout) X(DestroyPipelineLayout) \
    X(CreateDescriptorPool) X(DestroyDescriptorPool) X(AllocateDescriptorSets) X(UpdateDescriptorSets) \
    X(CreateSampler) X(DestroySampler) X(CreateShaderModule) X(DestroyShaderModule) X(CreateComputePipelines) X(DestroyPipeline) \
    X(CmdPipelineBarrier) X(CmdBindPipeline) X(CmdBindDescriptorSets) X(CmdDispatch) \
    X(CreateImage) X(DestroyImage) X(GetImageMemoryRequirements) X(AllocateMemory) X(FreeMemory) X(BindImageMemory) \
    X(CreateImageView) X(DestroyImageView) X(CmdCopyBufferToImage)
#define DECL(n) PFN_vk##n n=nullptr;
    FOG_FUNCTIONS(DECL)
#undef DECL
    // GRILLE1: a 3D RGBA16F volume, storage + sampled, device local (BRUIT1: or another format / use)
    bool CreateVolume(Volume& v,uint32_t w,uint32_t h,uint32_t d,VkFormat format=VK_FORMAT_R16G16B16A16_SFLOAT,
                      VkImageUsageFlags usage=VK_IMAGE_USAGE_STORAGE_BIT|VK_IMAGE_USAGE_SAMPLED_BIT) {
        VkImageCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};ci.imageType=VK_IMAGE_TYPE_3D;ci.format=format;
        ci.extent={w,h,d};ci.mipLevels=1;ci.arrayLayers=1;ci.samples=VK_SAMPLE_COUNT_1_BIT;ci.tiling=VK_IMAGE_TILING_OPTIMAL;
        ci.usage=usage;ci.initialLayout=VK_IMAGE_LAYOUT_UNDEFINED;
        if(CreateImage(device.device,&ci,nullptr,&v.image)!=VK_SUCCESS) {v={};return false;}
        VkMemoryRequirements req{};GetImageMemoryRequirements(device.device,v.image,&req);uint32_t type=UINT32_MAX;
        for(uint32_t i=0;i<memory.memoryTypeCount;++i) if((req.memoryTypeBits&(1u<<i))&&(memory.memoryTypes[i].propertyFlags&VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)) {type=i;break;}
        VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};ai.allocationSize=req.size;ai.memoryTypeIndex=type;
        if(type==UINT32_MAX||AllocateMemory(device.device,&ai,nullptr,&v.memory)!=VK_SUCCESS||BindImageMemory(device.device,v.image,v.memory,0)!=VK_SUCCESS) {DestroyVolume(v);return false;}
        VkImageViewCreateInfo vi{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};vi.image=v.image;vi.viewType=VK_IMAGE_VIEW_TYPE_3D;vi.format=ci.format;
        vi.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
        if(CreateImageView(device.device,&vi,nullptr,&v.view)!=VK_SUCCESS) {DestroyVolume(v);return false;}
        return true;
    }
    void DestroyVolume(Volume& v) {
        if(v.view) DestroyImageView(device.device,v.view,nullptr);
        if(v.image) DestroyImage(device.device,v.image,nullptr);
        if(v.memory) FreeMemory(device.device,v.memory,nullptr);
        v={};
    }
    // a volume a frame in flight may still use waits in retired[] until that frame has completed
    void Retire(Volume& v,uint64_t completed) {
        if(!v.image) return;
        if(v.last<=completed) {DestroyVolume(v);return;}
        for(auto& r:retired) if(!r.image) {r=v;v={};return;}
        DestroyVolume(v); // no room (a storm of sizes): Resize runs between frames, the older ones are done by now
    }
    void Collect(uint64_t completed) {for(auto& r:retired) if(r.image&&r.last<=completed) DestroyVolume(r);}
};
bool Effect::Init(const WXL_VkRenderApi* api) {
    if(state_) return true;
    if(!api || api->apiVersion!=WXL_VK_RENDER_API_VERSION || api->structSize<offsetof(WXL_VkRenderApi,RetireImage)+sizeof(api->RetireImage) ||
       !api->GetDeviceInfo || !api->CreateBuffer || !api->RetireBuffer || !api->FlushBuffer || !api->CreateImage || !api->RetireImage) return false;
    auto* s=new(std::nothrow) Impl();if(!s) return false;
    s->device.structSize=sizeof s->device;
    if(!api->GetDeviceInfo(&s->device)||!s->device.device||!s->device.getDeviceProcAddr||!s->device.frameSlots||s->device.frameSlots>8) {delete s;return false;}
#define LOAD(n) s->n=reinterpret_cast<PFN_vk##n>(s->device.getDeviceProcAddr(s->device.device,"vk" #n));if(!s->n){delete s;return false;}
    FOG_FUNCTIONS(LOAD)
#undef LOAD
    s->api=api;state_=s;
    auto fail=[&](){Shutdown(0);return false;};
    {   // GRILLE1: the device's memory types, for the 3D volumes
        auto props=reinterpret_cast<PFN_vkGetPhysicalDeviceMemoryProperties>(s->device.getInstanceProcAddr(s->device.instance,"vkGetPhysicalDeviceMemoryProperties"));
        if(!props) return fail();
        props(s->device.physicalDevice,&s->memory);
    }
    std::array<VkDescriptorSetLayoutBinding,Bindings> bindings{};
    for(uint32_t i=0;i<Bindings;++i) {
        auto& b=bindings[i];b.binding=i;b.descriptorCount=1;b.stageFlags=VK_SHADER_STAGE_COMPUTE_BIT;
        b.descriptorType=BindingType(i);
    }
    VkDescriptorSetLayoutCreateInfo sl{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};sl.bindingCount=Bindings;sl.pBindings=bindings.data();
    if(s->CreateDescriptorSetLayout(s->device.device,&sl,nullptr,&s->setLayout)!=VK_SUCCESS) return fail();
    VkPipelineLayoutCreateInfo pl{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};pl.setLayoutCount=1;pl.pSetLayouts=&s->setLayout;
    if(s->CreatePipelineLayout(s->device.device,&pl,nullptr,&s->layout)!=VK_SUCCESS) return fail();
    const uint32_t* codes[13]={kHdVulkanFog,kHdVulkanFogMarch,kHdVulkanFogBlurH,kHdVulkanFogComposite,kHdVulkanFogBlurV,
        kHdVulkanFogInject,kHdVulkanFogTemporal,kHdVulkanFogIntegrate,kHdVulkanFogApply,kHdVulkanFogPageClear,kHdVulkanFogPageDraw,kHdVulkanFogTileDepth,kHdVulkanFogLampCluster};
    const size_t bytes[13]={sizeof kHdVulkanFog,sizeof kHdVulkanFogMarch,sizeof kHdVulkanFogBlurH,sizeof kHdVulkanFogComposite,sizeof kHdVulkanFogBlurV,
        sizeof kHdVulkanFogInject,sizeof kHdVulkanFogTemporal,sizeof kHdVulkanFogIntegrate,sizeof kHdVulkanFogApply,
        sizeof kHdVulkanFogPageClear,sizeof kHdVulkanFogPageDraw,sizeof kHdVulkanFogTileDepth,sizeof kHdVulkanFogLampCluster};
    VkPipeline* targets[13]={&s->pipeline,&s->march,&s->blurH,&s->composite,&s->blurV,&s->inject,&s->temporal,&s->integrate,&s->apply,
        &s->pageClear,&s->pageDraw,&s->tileDepth,&s->lampCluster};
    for(int i=0;i<13;++i) {
        VkShaderModuleCreateInfo sm{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};sm.codeSize=bytes[i];sm.pCode=codes[i];
        VkShaderModule module{};if(s->CreateShaderModule(s->device.device,&sm,nullptr,&module)!=VK_SUCCESS) return fail();
        VkComputePipelineCreateInfo cp{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};cp.stage.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        cp.stage.stage=VK_SHADER_STAGE_COMPUTE_BIT;cp.stage.module=module;cp.stage.pName="main";cp.layout=s->layout;
        VkResult result=s->CreateComputePipelines(s->device.device,s->device.pipelineCache,1,&cp,nullptr,targets[i]);
        s->DestroyShaderModule(s->device.device,module,nullptr);if(result!=VK_SUCCESS) return fail();
    }
    VkSamplerCreateInfo si{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};si.magFilter=si.minFilter=VK_FILTER_NEAREST;si.mipmapMode=VK_SAMPLER_MIPMAP_MODE_NEAREST;
    si.addressModeU=si.addressModeV=si.addressModeW=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    if(s->CreateSampler(s->device.device,&si,nullptr,&s->point)!=VK_SUCCESS) return fail();
    si.magFilter=si.minFilter=VK_FILTER_LINEAR; // GRILLE1: the grid's trilinear reads (For Ever's s1 / s13)
    if(s->CreateSampler(s->device.device,&si,nullptr,&s->linear)!=VK_SUCCESS) return fail();
    {   // BANC3: the drift noise as Lumenveil reads it (LvGpu: linear, linear mips, repeat, maxLod 32)
        VkSamplerCreateInfo wi=si;wi.mipmapMode=VK_SAMPLER_MIPMAP_MODE_LINEAR;wi.maxLod=32;
        wi.addressModeU=wi.addressModeV=wi.addressModeW=VK_SAMPLER_ADDRESS_MODE_REPEAT;
        if(s->CreateSampler(s->device.device,&wi,nullptr,&s->wrap)!=VK_SUCCESS) return fail();
    }
    si.magFilter=si.minFilter=VK_FILTER_NEAREST;
    si.compareEnable=VK_TRUE;si.compareOp=VK_COMPARE_OP_LESS_OR_EQUAL;si.magFilter=si.minFilter=VK_FILTER_LINEAR;
    if(s->CreateSampler(s->device.device,&si,nullptr,&s->comparison)!=VK_SUCCESS) return fail();
    const uint32_t n=s->device.frameSlots;
    uint32_t storage=0,combined=0,buffers=0;
    for(uint32_t i=1;i<Bindings;++i) {const auto t=BindingType(i);(t==VK_DESCRIPTOR_TYPE_STORAGE_IMAGE?storage:t==VK_DESCRIPTOR_TYPE_STORAGE_BUFFER?buffers:combined)++;}
    VkDescriptorPoolSize sizes[4]={{VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,n},{VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,n*storage},
        {VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,n*combined},{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,n*buffers}};
    VkDescriptorPoolCreateInfo pi{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};pi.maxSets=n;pi.poolSizeCount=4;pi.pPoolSizes=sizes;
    if(s->CreateDescriptorPool(s->device.device,&pi,nullptr,&s->pool)!=VK_SUCCESS) return fail();
    std::array<VkDescriptorSetLayout,8> layouts{};layouts.fill(s->setLayout);std::array<VkDescriptorSet,8> sets{};
    VkDescriptorSetAllocateInfo ai{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};ai.descriptorPool=s->pool;ai.descriptorSetCount=n;ai.pSetLayouts=layouts.data();
    if(s->AllocateDescriptorSets(s->device.device,&ai,sets.data())!=VK_SUCCESS) return fail();
    WXL_VkBufferDesc bd{sizeof(Parameters),VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT,WXL_VK_MEMORY_STREAM};
    for(uint32_t i=0;i<n;++i) {
        auto& slot=s->slots[i];slot.set=sets[i];slot.handle=api->CreateBuffer(&bd,&slot.buffer);
        if(!slot.handle || !slot.buffer.mapped) return fail();
    }
    {   // GRILLE1: the blue noise (128 x 128 R8), copied in on the first frame
        WXL_VkImageDesc nd{VK_FORMAT_R8_UNORM,128,128,1,VK_IMAGE_USAGE_SAMPLED_BIT|VK_IMAGE_USAGE_TRANSFER_DST_BIT,VK_IMAGE_ASPECT_COLOR_BIT};
        s->noise=api->CreateImage(&nd,&s->noiseInfo);
        WXL_VkBufferDesc ub{sizeof kHdFogBlueNoise,VK_BUFFER_USAGE_TRANSFER_SRC_BIT,WXL_VK_MEMORY_STREAM};
        s->noiseUpload=api->CreateBuffer(&ub,&s->noiseBuffer);
        if(!s->noise||!s->noiseUpload||!s->noiseBuffer.mapped) return fail();
        std::memcpy(s->noiseBuffer.mapped,kHdFogBlueNoise,sizeof kHdFogBlueNoise);api->FlushBuffer(s->noiseUpload);
    }
    {   // BRUIT1: the fog noise volume, copied in on the first frame with the blue noise
        std::vector<uint8_t> bytes;MakeFogNoise(bytes);
        if(!s->CreateVolume(s->fogNoise,kFogNoise,kFogNoise,kFogNoise,VK_FORMAT_R8_UNORM,VK_IMAGE_USAGE_SAMPLED_BIT|VK_IMAGE_USAGE_TRANSFER_DST_BIT)) return fail();
        WXL_VkBufferDesc ub{bytes.size(),VK_BUFFER_USAGE_TRANSFER_SRC_BIT,WXL_VK_MEMORY_STREAM};
        s->fogNoiseUpload=api->CreateBuffer(&ub,&s->fogNoiseBuffer);
        if(!s->fogNoiseUpload||!s->fogNoiseBuffer.mapped) return fail();
        std::memcpy(s->fogNoiseBuffer.mapped,bytes.data(),bytes.size());api->FlushBuffer(s->fogNoiseUpload);
    }
    {   // PHASE1: the phase table, copied in on the first frame with the noises
        std::vector<float> table;MakePhaseTable(table);
        WXL_VkImageDesc pd{VK_FORMAT_R32_SFLOAT,kPhaseU,kPhaseV,1,VK_IMAGE_USAGE_SAMPLED_BIT|VK_IMAGE_USAGE_TRANSFER_DST_BIT,VK_IMAGE_ASPECT_COLOR_BIT};
        s->phase=api->CreateImage(&pd,&s->phaseInfo);
        WXL_VkBufferDesc ub{table.size()*sizeof(float),VK_BUFFER_USAGE_TRANSFER_SRC_BIT,WXL_VK_MEMORY_STREAM};
        s->phaseUpload=api->CreateBuffer(&ub,&s->phaseBuffer);
        if(!s->phase||!s->phaseUpload||!s->phaseBuffer.mapped) return fail();
        std::memcpy(s->phaseBuffer.mapped,table.data(),table.size()*sizeof(float));api->FlushBuffer(s->phaseUpload);
    }
    {   // PAGES1: the atlas and the table, one table upload per frame slot, small terrain lists until SetTerrain
        if(!s->CreatePageImages()) return fail();
        WXL_VkBufferDesc tb{Impl::kSetPages*4,VK_BUFFER_USAGE_TRANSFER_SRC_BIT,WXL_VK_MEMORY_STREAM};
        for(uint32_t i=0;i<n;++i) {s->tableUpload[i]=api->CreateBuffer(&tb,&s->tableBuffer[i]);if(!s->tableUpload[i]||!s->tableBuffer[i].mapped) return fail();}
        WXL_VkBufferDesc eb{64,VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,WXL_VK_MEMORY_STREAM};
        s->tiles=api->CreateBuffer(&eb,&s->tilesInfo);s->heights=api->CreateBuffer(&eb,&s->heightsInfo);
        if(!s->tiles||!s->heights) return fail();
    }
    {   // LAMPES1: the lamps of each frame slot (room for every lamp Lumenveil hands over). LAMPES2: the clusters are the
        // GPU's own (pass 12 writes them, pass 5 reads them), a first one-cluster list until the grid's size is known
        WXL_VkBufferDesc lb{VkDeviceSize(LampInputs::kMax)*8*sizeof(float),VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,WXL_VK_MEMORY_STREAM};
        WXL_VkBufferDesc cb{33*sizeof(uint32_t),VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,WXL_VK_MEMORY_DEVICE_LOCAL};
        for(uint32_t i=0;i<n;++i) {
            s->lampBuf[i]=api->CreateBuffer(&lb,&s->lampInfo[i]);s->clusterBuf[i]=api->CreateBuffer(&cb,&s->clusterInfo[i]);
            if(!s->lampBuf[i]||!s->clusterBuf[i]||!s->lampInfo[i].mapped) return fail();
            s->clusterBytes[i]=size_t(cb.size);
        }
    }
    return true;
}
void Effect::SetPages(bool on,uint32_t perFrame) {if(state_) {state_->pagesOn=on;state_->pagesPerFrame=std::clamp(perFrame,1u,8u);}}
void Effect::SetTerrain(const float* tiles,uint32_t tileCount,const float* heights,uint32_t heightCount,uint64_t signature) {
    // PAGES1: the relief drawn into the pages (8 floats per tile: origin xyz, cells n, row step xy, column step xy)
    auto* s=state_;if(!s||signature==s->terrainSig) return;
    if(!tileCount||!heightCount) {s->tileCount=0;s->terrainSig=signature;s->current=s->next=-1;return;} // no terrain here
    WXL_VkBufferDesc tb{VkDeviceSize(tileCount)*8*sizeof(float),VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,WXL_VK_MEMORY_STREAM};
    WXL_VkBufferDesc hb{VkDeviceSize(heightCount)*sizeof(float),VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,WXL_VK_MEMORY_STREAM};
    WXL_VkBufferInfo ti{},hi{};void* t=s->api->CreateBuffer(&tb,&ti);void* h=s->api->CreateBuffer(&hb,&hi);
    if(!t||!h||!ti.mapped||!hi.mapped) {if(t) s->api->RetireBuffer(t,s->last);if(h) s->api->RetireBuffer(h,s->last);return;}
    std::memcpy(ti.mapped,tiles,size_t(tb.size));std::memcpy(hi.mapped,heights,size_t(hb.size));
    s->api->FlushBuffer(t);s->api->FlushBuffer(h);
    if(s->tiles) s->api->RetireBuffer(s->tiles,s->last);
    if(s->heights) s->api->RetireBuffer(s->heights,s->last);
    s->tiles=t;s->tilesInfo=ti;s->heights=h;s->heightsInfo=hi;s->tileCount=tileCount;s->terrainSig=signature;
}
bool Effect::Resize(uint32_t w,uint32_t h,uint32_t scale,uint32_t cell,uint32_t slices) {
    if(!state_ || !w || !h || w>16384 || h>16384) return false;
    auto* s=state_;
    // GRILLE1: For Ever's froxel grid, one cell per cell x cell pixels, 64/96/128/192 slices (its 4 qualities). The
    // volumes follow the back buffer; on a failed allocation the grid is off (the march runs) and that size is not retried.
    if(cell) {
        cell=std::clamp(cell,4u,32u);
        slices=slices<=64?64:slices<=96?96:slices<=128?128:192;
        const uint32_t gw=(w+cell-1)/cell,gh=(h+cell-1)/cell;
        if(gw!=s->gridW||gh!=s->gridH||slices!=s->gridN||!s->vol[0].image) {
            if(s->failedCell==cell&&s->failedW==w&&s->failedH==h) cell=0;
            else {
                for(auto& v:s->vol) s->Retire(v,s->completedSeen);
                bool okay=true;for(auto& v:s->vol) okay=okay&&s->CreateVolume(v,gw,gh,slices);
                if(!okay) {for(auto& v:s->vol) s->DestroyVolume(v);s->failedCell=cell;s->failedW=w;s->failedH=h;cell=0;s->gridW=s->gridH=s->gridN=0;}
                else {s->gridW=gw;s->gridH=gh;s->gridN=slices;s->gridFresh=true;s->havePrev=false;s->failedCell=0;}
            }
        }
    }
    s->cell=cell&&s->vol[0].image?cell:0;
    if(s->cell) scale=1; // the halos read the grid's (light, transmittance) per screen pixel in the second scatter image
    scale=scale==2||scale==4?scale:1; // FEFOG1
    const uint32_t lw=(w+scale-1)/scale,lh=(h+scale-1)/scale;
    // HD: the two scatter images per slot follow the back buffer. On a failed allocation the previous ones (or none:
    // then Record uses the original single pass) are kept, and the same size is not retried every frame.
    bool have=s->slots[0].scatter[0]!=nullptr;
    if(s->width==w && s->height==h && s->scale==scale && (have || (s->failedWidth==w && s->failedHeight==h))) return true;
    std::array<std::array<void*,2>,8> handles{};std::array<std::array<WXL_VkImageInfo,2>,8> infos{};bool okay=true;
    WXL_VkImageDesc desc{VK_FORMAT_R16G16B16A16_SFLOAT,lw,lh,1,VK_IMAGE_USAGE_STORAGE_BIT|VK_IMAGE_USAGE_SAMPLED_BIT,VK_IMAGE_ASPECT_COLOR_BIT};
    for(uint32_t i=0;i<s->device.frameSlots && okay;++i) for(uint32_t j=0;j<2;++j) {
        handles[i][j]=s->api->CreateImage(&desc,&infos[i][j]);if(!handles[i][j]) {okay=false;break;}
    }
    if(!okay) {
        for(auto& slot:handles) for(auto handle:slot) if(handle) s->api->RetireImage(handle,0);
        s->failedWidth=w;s->failedHeight=h;
        for(auto& slot:s->slots) for(auto& handle:slot.scatter) if(handle) {s->api->RetireImage(handle,slot.serial);handle=nullptr;}
    } else {
        for(uint32_t i=0;i<s->device.frameSlots;++i) for(uint32_t j=0;j<2;++j) {
            auto& slot=s->slots[i];if(slot.scatter[j]) s->api->RetireImage(slot.scatter[j],slot.serial);
            slot.scatter[j]=handles[i][j];slot.scatterInfo[j]=infos[i][j];
        }
        s->failedWidth=s->failedHeight=0;
    }
    s->width=w;s->height=h;s->scale=scale;s->lowWidth=lw;s->lowHeight=lh;return true;
}
bool Effect::Record(const WXL_VkStageContext& ctx,const Parameters& parameters,const ShadowMaps& maps,const BankInputs* banks,
                    const LampInputs* lamps) {
    auto* s=state_;if(!s) return false;
    if(ctx.structSize<sizeof ctx || ctx.point!=Point || !ctx.cmd || !ctx.depthView || !ctx.colorView || !ctx.serial ||
       ctx.colorFormat!=VK_FORMAT_R8G8B8A8_UNORM || ctx.colorLayout!=VK_IMAGE_LAYOUT_GENERAL ||
       ctx.frameSlots!=s->device.frameSlots || ctx.frameSlot>=s->device.frameSlots || ctx.extent.width!=s->width || ctx.extent.height!=s->height) {
        s->error="fog frame/extent unavailable";return false;
    }
    auto& slot=s->slots[ctx.frameSlot];if(slot.serial==ctx.serial || slot.serial>ctx.completedSerial) {s->error="fog slot in flight/duplicate";return false;}
    s->completedSeen=ctx.completedSerial;s->Collect(ctx.completedSerial); // GRILLE1: volumes of an older size
    Parameters p=parameters;if(!Prepare(ctx,p)) {s->error="unsupported fog projection/parameters";return false;}
    p.r[8].w=float(s->scale); // FEFOG1: the shaders read the scatter images' real size
    bool shadows=maps.serial==ctx.serial;
    for(int i=0;i<3;++i) shadows=shadows && maps.view[i] && (maps.layout[i]==VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL ||
        maps.layout[i]==VK_IMAGE_LAYOUT_GENERAL || maps.layout[i]==VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL);
    p.r[33].x=shadows?1.0f:0;p.r[33].y=shadows&&maps.comparison?1.0f:0;
    // GRILLE1: CSM1's 4 cascades (the 20 yd map is the first)
    const bool csm=shadows&&maps.csm&&maps.view[3]&&(maps.layout[3]==VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL ||
        maps.layout[3]==VK_IMAGE_LAYOUT_GENERAL || maps.layout[3]==VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL);
    // EAUPROF1 (Claude 2026-12-06): the fog stops at the water surface each pixel sees: its depth is this frame's depth
    // with the Cata water (kept by the device after the liquids, wxl present::WaterDepth). The water plane only cuts the
    // sky (open sea past the drawn water); before, it cut every pixel and came and went with the pond on screen.
    VkImageView depthView=ctx.depthView;VkImageLayout depthLayout=ctx.depthLayout;
    {VkImageView wv=VK_NULL_HANDLE;VkImageLayout wl{};
     if(p.grid[34].y>.5f&&wxlvk::native::present::WaterDepth(wv,wl)) {depthView=wv;depthLayout=wl;}}
    const bool plane=g_gxCataPlane.m_valid&&std::isfinite(g_gxCataPlane.m_height);
    p.extra.z=plane?g_gxCataPlane.m_height:0;p.extra.w=plane?1.0f:0;
    // HD: the debug views 1, 2 and 4 show raw data: the original single pass. So does a missing scatter image.
    const int mode=int(p.r[7].z+.5f);
    const bool views=mode!=1 && mode!=2 && mode!=4;
    const bool grid=s->cell && s->vol[0].image && slot.scatter[1] && views; // GRILLE1
    const bool split=!grid && slot.scatter[0] && slot.scatter[1] && views;
    // BANC3: the Lumenveil banks of this very frame, filled into the grid with the For Ever layers
    const bool bankOn=grid&&banks&&banks->serial==ctx.serial&&banks->noise;
    if(bankOn) {p.bank=banks->rows;p.bank[40].x=1;} else p.bank[40].x=0;
    float view[16];std::memcpy(view,ctx.scene->view,sizeof view);
    const float proj[4]={ctx.scene->projection[0],ctx.scene->projection[5],ctx.scene->projection[8],ctx.scene->projection[9]};
    if(grid) {
        // GRILLE1: For Ever's grid constants (its cb0[17], [18], [20]) and the previous frame's camera (cb0[8..10])
        float inv[16];if(!Invert(view,inv)) {s->error="fog view not invertible";return false;}
        const bool history=s->havePrev&&!s->gridFresh&&s->lastGridSerial+1==ctx.serial;
        const double golden=double(s->frames)*0.618034;
        p.grid[0]={1.0f/float(s->gridW),1.0f/float(s->gridH),float(s->gridW),float(s->gridH)};
        p.grid[1]={p.r[8].x,float(s->gridN),float(golden-std::floor(golden)),history?1.0f:0};
        p.grid[2]={inv[12],inv[13],inv[14],csm?1.0f:0};
        // the previous view, world -> view (row vectors: q_j = sum_i world_i x view[i][j] + view[3][j]), one column per row
        for(int j=0;j<3;++j) p.grid[3+j]={s->prevView[j],s->prevView[4+j],s->prevView[8+j],s->prevView[12+j]};
        p.grid[6]={s->prevProj[0],s->prevProj[1],s->prevProj[2],s->prevProj[3]};
        if(csm) {
            p.grid[8]={maps.splits[0],maps.splits[1],maps.splits[2],maps.splits[3]};
            for(int i=0;i<12;++i) p.grid[9+i]={maps.rows[i][0],maps.rows[i][1],maps.rows[i][2],maps.rows[i][3]};
            // GRILLE2: For Ever's per-cascade offsets (yards toward the sun) in our maps' depth (ortho 1..4000, ShadowQuery)
            const float range=3999.0f;p.grid[21]={-0.05f/range,-0.3f/range,-0.4f/range,-1.0f/range};
        }
    }
    // LAMPES1 (Claude 2026-12-07): For Ever's lamps in the fog. LAMPES2: the CPU only hands the lamps over (camera-relative
    // position, reach, colour; the ones with no reach or no colour left out), pass 12 builds For Ever's clusters on the GPU
    // (volumefoglightscatter: 33 uints, a count capped at 32 then the lamp indices; a cluster = 16 x 16 cells x 8 slices).
    if(p.grid[35].x>.5f) {
        p.grid[35].x=0;
        if(grid&&lamps&&lamps->serial==ctx.serial&&lamps->count) {
            const uint32_t cx=(s->gridW+15)/16,cy=(s->gridH+15)/16,cz=(s->gridN+7)/8;
            const size_t bytes=size_t(cx)*cy*cz*33*sizeof(uint32_t);
            const uint32_t k=ctx.frameSlot;
            if(s->clusterBytes[k]<bytes) {
                WXL_VkBufferDesc cb{VkDeviceSize(bytes),VK_BUFFER_USAGE_STORAGE_BUFFER_BIT,WXL_VK_MEMORY_DEVICE_LOCAL};
                WXL_VkBufferInfo info{};void* buffer=s->api->CreateBuffer(&cb,&info);
                if(buffer) {
                    if(s->clusterBuf[k]) s->api->RetireBuffer(s->clusterBuf[k],slot.serial);
                    s->clusterBuf[k]=buffer;s->clusterInfo[k]=info;s->clusterBytes[k]=bytes;
                }
            }
            if(s->clusterBytes[k]>=bytes) {
                float* list=static_cast<float*>(s->lampInfo[k].mapped);
                const float cam[3]={p.grid[2].x,p.grid[2].y,p.grid[2].z};
                uint32_t used=0;
                for(uint32_t i=0;i<lamps->count&&i<LampInputs::kMax;++i) {
                    const float* L=&lamps->world[size_t(i)*8];
                    if(!(L[3]>0)||!(std::max({L[4],L[5],L[6]})>0)) continue;
                    float* d=list+size_t(used)*8;
                    d[0]=L[0]-cam[0];d[1]=L[1]-cam[1];d[2]=L[2]-cam[2];d[3]=L[3];d[4]=L[4];d[5]=L[5];d[6]=L[6];d[7]=0;
                    ++used;
                }
                if(used) {
                    s->api->FlushBuffer(s->lampBuf[k]);
                    p.grid[35].x=1;p.grid[35].w=float(cx);p.grid[36]={float(cy),float(used),float(cz),0};
                }
            }
        }
    }
    // PAGES1: which pages to draw this frame, and the page table of the set read
    uint32_t jobs=0;int jobSet=-1;
    std::array<uint32_t,Impl::kSetPages> tableData{};
    if(grid&&s->pagesOn&&s->tileCount&&s->atlas) {
        using I=Impl;
        float f[3]={-p.r[6].x,-p.r[6].y,-p.r[6].z};
        float cam[3]={p.grid[2].x,p.grid[2].y,p.grid[2].z};
        auto dot3=[](const float* a,const float* b){return a[0]*b[0]+a[1]*b[1]+a[2]*b[2];};
        auto start=[&](int k) {
            auto& set=s->sets[k];
            std::memcpy(set.f,f,sizeof f);
            const float up[3]={std::fabs(f[2])>.99f?1.0f:0,0,std::fabs(f[2])>.99f?0:1.0f};
            float r[3]={up[1]*f[2]-up[2]*f[1],up[2]*f[0]-up[0]*f[2],up[0]*f[1]-up[1]*f[0]};
            const float l=std::sqrt(dot3(r,r));for(float& x:r) x/=l;
            std::memcpy(set.r,r,sizeof r);
            set.u[0]=f[1]*r[2]-f[2]*r[1];set.u[1]=f[2]*r[0]-f[0]*r[2];set.u[2]=f[0]*r[1]-f[1]*r[0];
            std::memcpy(set.anchor,cam,sizeof cam);set.terrain=s->terrainSig;set.used=true;set.valid.fill(false);
        };
        // a new set for a sun that moved more than a quarter of a degree, or new terrain
        if(s->current<0&&s->next<0) {s->next=0;start(0);}
        else if(s->next<0&&s->current>=0) {
            const auto& c=s->sets[s->current];
            if(dot3(c.f,f)<0.99999048f||c.terrain!=s->terrainSig) {s->next=1-s->current;start(s->next);}
        }
        // the pages each level should hold: 8 x 8 around the camera, on the set's light axes
        auto wanted=[&](const I::PageSet& set,uint32_t level,uint32_t slot,int32_t& gx,int32_t& gy) {
            const float page=2.0f*I::kH0*float(1u<<level)/float(I::kTable);
            const float rel[3]={cam[0]-set.anchor[0],cam[1]-set.anchor[1],cam[2]-set.anchor[2]};
            const int32_t cx=int32_t(std::floor(dot3(rel,set.r)/page+I::kTable/2)),cy=int32_t(std::floor(dot3(rel,set.u)/page+I::kTable/2));
            const int32_t sx=int32_t(slot%I::kTable),sy=int32_t(slot/I::kTable),lo=-int32_t(I::kTable/2),n=int32_t(I::kTable);
            gx=cx+lo+(((sx-(cx+lo))%n)+n)%n;gy=cy+lo+(((sy-(cy+lo))%n)+n)%n;
        };
        auto missing=[&](int k,std::array<uint32_t,8>& out)->uint32_t {
            uint32_t count=0;const auto& set=s->sets[k];
            for(uint32_t i=0;i<I::kSetPages&&count<s->pagesPerFrame;++i) {
                int32_t gx,gy;wanted(set,i/(I::kTable*I::kTable),i%(I::kTable*I::kTable),gx,gy);
                if(!set.valid[i]||set.gx[i]!=gx||set.gy[i]!=gy) out[count++]=i;
            }
            return count;
        };
        std::array<uint32_t,8> list{};
        // the set read first (the camera moved: pages of its window), then the set being drawn
        if(s->current>=0&&(jobs=missing(s->current,list))) jobSet=s->current;
        else if(s->next>=0) {jobs=missing(s->next,list);jobSet=s->next;if(!jobs) {s->current=s->next;s->next=-1;}}
        if(jobs&&uint64_t(jobs)*s->tileCount>65535u) jobs=std::max(1u,65535u/s->tileCount);
        if(jobs) {
            auto& set=s->sets[jobSet];
            for(uint32_t j=0;j<jobs;++j) {
                const uint32_t i=list[j],level=i/(I::kTable*I::kTable);
                int32_t gx,gy;wanted(set,level,i%(I::kTable*I::kTable),gx,gy);
                const float page=2.0f*I::kH0*float(1u<<level)/float(I::kTable);
                p.grid[27+j]={(float(gx)-I::kTable/2)*page+dot3(set.anchor,set.r),(float(gy)-I::kTable/2)*page+dot3(set.anchor,set.u),
                              page,float(uint32_t(jobSet)*I::kSetPages+i)};
                set.gx[i]=gx;set.gy[i]=gy;set.valid[i]=true; // drawn below, before the fog reads it
            }
            p.grid[31]={set.r[0],set.r[1],set.r[2],I::kH0};p.grid[32]={set.u[0],set.u[1],set.u[2],I::kRz};
            p.grid[33]={set.f[0],set.f[1],set.f[2],dot3(set.anchor,set.f)};
        }
        p.grid[25]={I::kBase,float(I::kLevels),float(I::kTable),float(I::kPage)};
        p.grid[26]={float(I::kPerRow*I::kPage),float((2*I::kSetPages+I::kPerRow-1)/I::kPerRow*I::kPage),s->current>=0?1.0f:0,float(std::max(jobs,1u))};
        if(s->current>=0) {
            // view -> page space of the set read (For Ever's cb2[131..134]): world = view x rotation + camera
            const auto& set=s->sets[s->current];
            const float rel[3]={cam[0]-set.anchor[0],cam[1]-set.anchor[1],cam[2]-set.anchor[2]};
            const float* axes[3]={set.r,set.u,set.f};const float scale[3]={1/I::kH0,1/I::kH0,1/I::kRz};
            for(int a=0;a<3;++a) {
                const float* ax=axes[a];
                p.grid[22+a]={(p.r[2].x*ax[0]+p.r[2].y*ax[1]+p.r[2].z*ax[2])*scale[a],(p.r[3].x*ax[0]+p.r[3].y*ax[1]+p.r[3].z*ax[2])*scale[a],
                              (p.r[4].x*ax[0]+p.r[4].y*ax[1]+p.r[4].z*ax[2])*scale[a],dot3(rel,ax)*scale[a]};
            }
            for(uint32_t i=0;i<I::kSetPages;++i) {
                int32_t gx,gy;wanted(set,i/(I::kTable*I::kTable),i%(I::kTable*I::kTable),gx,gy);
                if(set.valid[i]&&set.gx[i]==gx&&set.gy[i]==gy) {
                    const uint32_t index=uint32_t(s->current)*I::kSetPages+i;
                    tableData[i]=((index%I::kPerRow)<<11)|((index/I::kPerRow)<<4)|6u;
                }
            }
        }
    }
    std::memcpy(slot.buffer.mapped,&p,sizeof p);s->api->FlushBuffer(slot.handle);
    VkDescriptorBufferInfo uniform{slot.buffer.buffer,0,sizeof p};
    VkDescriptorBufferInfo terrain[2]={{s->tilesInfo.buffer,0,VK_WHOLE_SIZE},{s->heightsInfo.buffer,0,VK_WHOLE_SIZE}}; // PAGES1
    VkDescriptorBufferInfo lampLists[2]={{s->lampInfo[ctx.frameSlot].buffer,0,VK_WHOLE_SIZE},{s->clusterInfo[ctx.frameSlot].buffer,0,VK_WHOLE_SIZE}}; // LAMPES1
    std::array<VkDescriptorImageInfo,Bindings> all{};
    all[1]={s->point,depthView,depthLayout};all[2]={VK_NULL_HANDLE,ctx.colorView,ctx.colorLayout};
    for(int i=0;i<3;++i) {
        all[3+i]={s->point,shadows&&!maps.comparison?maps.view[i]:ctx.depthView,shadows&&!maps.comparison?maps.layout[i]:ctx.depthLayout};
        all[6+i]={s->comparison,shadows&&maps.comparison?maps.view[i]:ctx.depthView,shadows&&maps.comparison?maps.layout[i]:ctx.depthLayout};
    }
    uint32_t count=9;
    if(split||grid) {for(int j=0;j<2;++j) all[9+j]={VK_NULL_HANDLE,slot.scatterInfo[j].view,VK_IMAGE_LAYOUT_GENERAL};count=11;}
    const uint32_t cur=1+uint32_t(s->frames&1),prev=1+uint32_t((s->frames+1)&1);
    if(grid) {
        all[11]={VK_NULL_HANDLE,s->vol[0].view,VK_IMAGE_LAYOUT_GENERAL};
        all[12]={s->linear,s->vol[0].view,VK_IMAGE_LAYOUT_GENERAL};
        all[13]={s->linear,s->vol[prev].view,VK_IMAGE_LAYOUT_GENERAL};
        all[14]={VK_NULL_HANDLE,s->vol[cur].view,VK_IMAGE_LAYOUT_GENERAL};
        all[15]={s->point,s->noiseInfo.view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
        all[16]={s->point,csm&&!maps.comparison?maps.view[3]:ctx.depthView,csm&&!maps.comparison?maps.layout[3]:ctx.depthLayout};
        all[17]={s->comparison,csm&&maps.comparison?maps.view[3]:ctx.depthView,csm&&maps.comparison?maps.layout[3]:ctx.depthLayout};
        all[18]={s->linear,s->vol[cur].view,VK_IMAGE_LAYOUT_GENERAL};
        all[19]={s->point,s->tableView,VK_IMAGE_LAYOUT_GENERAL};all[20]={s->point,s->atlasF,VK_IMAGE_LAYOUT_GENERAL};
        all[21]={VK_NULL_HANDLE,s->atlasU,VK_IMAGE_LAYOUT_GENERAL};
        // BANC3: the banks' textures (unused stand-ins when the banks are off: the shader never reads them then)
        all[24]=bankOn?VkDescriptorImageInfo{s->wrap,banks->noise,banks->noiseLayout}:VkDescriptorImageInfo{s->linear,s->vol[0].view,VK_IMAGE_LAYOUT_GENERAL};
        all[25]=bankOn&&banks->floors?VkDescriptorImageInfo{s->point,banks->floors,banks->floorsLayout}:VkDescriptorImageInfo{s->point,s->noiseInfo.view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
        count=Bindings;
    }
    // BRUIT2 + PHASE1 (Claude 2026-12-06): the fog noise and the phase table are read by every pass that marches For Ever's
    // layers (the grid's fill, the per-pixel march, the single pass): written in every mode
    all[26]={s->wrap,s->fogNoise.view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL}; // BRUIT1
    all[27]={s->linear,s->phaseInfo.view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL}; // PHASE1
    std::array<VkWriteDescriptorSet,Bindings> writes{};
    uint32_t written=0;
    for(uint32_t i=0;i<Bindings;++i) {
        if(i>=count&&i!=26&&i!=27) continue;
        auto& w=writes[written++];w.sType=VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;w.dstSet=slot.set;w.dstBinding=i;w.descriptorCount=1;
        w.descriptorType=BindingType(i);
        if(i==0) w.pBufferInfo=&uniform;else if(i==22||i==23) w.pBufferInfo=&terrain[i-22];
        else if(i==28||i==29) w.pBufferInfo=&lampLists[i-28];else w.pImageInfo=&all[i];
    }
    s->UpdateDescriptorSets(s->device.device,written,writes.data(),0,nullptr);
    VkMemoryBarrier barrier{VK_STRUCTURE_TYPE_MEMORY_BARRIER};barrier.srcAccessMask=VK_ACCESS_MEMORY_WRITE_BIT;barrier.dstAccessMask=VK_ACCESS_SHADER_READ_BIT|VK_ACCESS_SHADER_WRITE_BIT;
    // GRILLE1: once, the blue noise is copied into its image. BRUIT2 + PHASE1: on the first frame of any mode (the fog
    // noise and the phase table are read by every mode now)
    if(!s->noiseReady) {
        VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};b.oldLayout=VK_IMAGE_LAYOUT_UNDEFINED;b.newLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        b.srcQueueFamilyIndex=b.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED;b.image=s->noiseInfo.image;b.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
        b.dstAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;
        s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,nullptr,0,nullptr,1,&b);
        VkBufferImageCopy c{};c.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};c.imageExtent={128,128,1};
        s->CmdCopyBufferToImage(ctx.cmd,s->noiseBuffer.buffer,s->noiseInfo.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&c);
        b.oldLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;b.newLayout=VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        b.srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;b.dstAccessMask=VK_ACCESS_SHADER_READ_BIT;
        s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,0,nullptr,0,nullptr,1,&b);
        // BRUIT1: the fog noise volume the same way
        b.oldLayout=VK_IMAGE_LAYOUT_UNDEFINED;b.newLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;b.image=s->fogNoise.image;
        b.srcAccessMask=0;b.dstAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;
        s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,nullptr,0,nullptr,1,&b);
        VkBufferImageCopy n3{};n3.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};n3.imageExtent={kFogNoise,kFogNoise,kFogNoise};
        s->CmdCopyBufferToImage(ctx.cmd,s->fogNoiseBuffer.buffer,s->fogNoise.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&n3);
        b.oldLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;b.newLayout=VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        b.srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;b.dstAccessMask=VK_ACCESS_SHADER_READ_BIT;
        s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,0,nullptr,0,nullptr,1,&b);
        // PHASE1: the phase table the same way
        b.oldLayout=VK_IMAGE_LAYOUT_UNDEFINED;b.newLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;b.image=s->phaseInfo.image;
        b.srcAccessMask=0;b.dstAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;
        s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,nullptr,0,nullptr,1,&b);
        VkBufferImageCopy p2{};p2.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1};p2.imageExtent={kPhaseU,kPhaseV,1};
        s->CmdCopyBufferToImage(ctx.cmd,s->phaseBuffer.buffer,s->phaseInfo.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&p2);
        b.oldLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;b.newLayout=VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        b.srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;b.dstAccessMask=VK_ACCESS_SHADER_READ_BIT;
        s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,0,nullptr,0,nullptr,1,&b);
        s->noiseReady=true;
    }
    s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&barrier,0,nullptr,0,nullptr);
    s->CmdBindDescriptorSets(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,s->layout,0,1,&slot.set,0,nullptr);
    VkMemoryBarrier between{VK_STRUCTURE_TYPE_MEMORY_BARRIER};between.srcAccessMask=VK_ACCESS_SHADER_WRITE_BIT;between.dstAccessMask=VK_ACCESS_SHADER_READ_BIT|VK_ACCESS_SHADER_WRITE_BIT;
    // images whose old content is discarded or that are new: UNDEFINED -> GENERAL
    auto toGeneral=[&](uint32_t n,const VkImage* images) {
        std::array<VkImageMemoryBarrier,4> layouts{};
        for(uint32_t j=0;j<n;++j) {
            auto& b=layouts[j];b.sType=VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;b.oldLayout=VK_IMAGE_LAYOUT_UNDEFINED;b.newLayout=VK_IMAGE_LAYOUT_GENERAL;
            b.srcQueueFamilyIndex=b.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED;b.image=images[j];
            b.subresourceRange.aspectMask=VK_IMAGE_ASPECT_COLOR_BIT;b.subresourceRange.levelCount=b.subresourceRange.layerCount=1;
            b.dstAccessMask=VK_ACCESS_SHADER_READ_BIT|VK_ACCESS_SHADER_WRITE_BIT;
        }
        s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,0,nullptr,0,nullptr,n,layouts.data());
    };
    if(grid) {
        // GRILLE1: For Ever's passes in its order: fill the grid, blend it with the previous frame's, sum it front to
        // back, apply it to the frame (and leave each pixel's light and transmittance for the halos)
        VkImage scatter[2]={slot.scatterInfo[0].image,slot.scatterInfo[1].image};toGeneral(2,scatter);
        if(s->gridFresh) {VkImage v[3]={s->vol[0].image,s->vol[1].image,s->vol[2].image};toGeneral(3,v);s->gridFresh=false;}
        // PAGES1: the page table of the set read (copied from this slot's upload), then this frame's pages drawn
        if(s->pagesFresh) {
            std::array<VkImageMemoryBarrier,2> b{};
            for(uint32_t j=0;j<2;++j) {
                b[j].sType=VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;b[j].oldLayout=VK_IMAGE_LAYOUT_UNDEFINED;b[j].newLayout=VK_IMAGE_LAYOUT_GENERAL;
                b[j].srcQueueFamilyIndex=b[j].dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED;b[j].image=j?s->table:s->atlas;
                b[j].subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,j?Impl::kLevels:1u};
                b[j].dstAccessMask=VK_ACCESS_SHADER_READ_BIT|VK_ACCESS_SHADER_WRITE_BIT|VK_ACCESS_TRANSFER_WRITE_BIT;
            }
            s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT|VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,nullptr,0,nullptr,2,b.data());
            s->pagesFresh=false;
        }
        {
            std::memcpy(s->tableBuffer[ctx.frameSlot].mapped,tableData.data(),sizeof tableData);s->api->FlushBuffer(s->tableUpload[ctx.frameSlot]);
            VkMemoryBarrier read{VK_STRUCTURE_TYPE_MEMORY_BARRIER};read.srcAccessMask=VK_ACCESS_SHADER_READ_BIT;read.dstAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;
            s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,0,1,&read,0,nullptr,0,nullptr);
            VkBufferImageCopy c{};c.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,Impl::kLevels};c.imageExtent={Impl::kTable,Impl::kTable,1};
            s->CmdCopyBufferToImage(ctx.cmd,s->tableBuffer[ctx.frameSlot].buffer,s->table,VK_IMAGE_LAYOUT_GENERAL,1,&c);
            VkMemoryBarrier copied{VK_STRUCTURE_TYPE_MEMORY_BARRIER};copied.srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;copied.dstAccessMask=VK_ACCESS_SHADER_READ_BIT;
            s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&copied,0,nullptr,0,nullptr);
        }
        if(jobs) {
            s->CmdBindPipeline(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,s->pageClear);
            s->CmdDispatch(ctx.cmd,Impl::kPage/8,Impl::kPage/8,jobs);
            s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&between,0,nullptr,0,nullptr);
            s->CmdBindPipeline(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,s->pageDraw);
            s->CmdDispatch(ctx.cmd,2,2,jobs*s->tileCount);
            s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&between,0,nullptr,0,nullptr);
        }
        // LAMPES2: For Ever's lamp clusters for the fill (pass 12), when lamps were handed over this frame
        if(p.grid[35].x>.5f) {
            s->CmdBindPipeline(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,s->lampCluster);
            s->CmdDispatch(ctx.cmd,uint32_t(p.grid[35].w),uint32_t(p.grid[36].x),uint32_t(p.grid[36].z));
            s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&between,0,nullptr,0,nullptr);
        }
        // CASES1 (Claude 2026-12-05): the fill skips the cells no pixel reads; pass 11 first leaves each column's
        // farthest pixel depth in ScatterA (unused by the grid)
        if(p.grid[34].x>.5f) {
            s->CmdBindPipeline(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,s->tileDepth);
            s->CmdDispatch(ctx.cmd,(s->gridW+7)/8,(s->gridH+7)/8,1);
            s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&between,0,nullptr,0,nullptr);
        }
        // GRILLE2: For Ever's order: fill, sum (in place), blend with the previous final volume, apply
        struct Pass {VkPipeline pipeline;uint32_t x,y,z;} passes[4]={
            {s->inject,(s->gridW+7)/8,(s->gridH+7)/8,s->gridN},
            {s->integrate,(s->gridW+7)/8,(s->gridH+7)/8,1},
            {s->temporal,(s->gridW+3)/4,(s->gridH+3)/4,s->gridN/4},
            {s->apply,(s->width+7)/8,(s->height+7)/8,1}};
        for(uint32_t i=0;i<4;++i) {
            if(i) s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&between,0,nullptr,0,nullptr);
            s->CmdBindPipeline(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,passes[i].pipeline);
            s->CmdDispatch(ctx.cmd,passes[i].x,passes[i].y,passes[i].z);
        }
        for(auto& v:s->vol) v.last=ctx.serial;
        std::memcpy(s->prevView,view,sizeof view);std::memcpy(s->prevProj,proj,sizeof proj);
        s->havePrev=true;s->lastGridSerial=ctx.serial;++s->frames;
    } else if(split) {
        // HD: this frame rewrites both scatter images whole: their old content is discarded (UNDEFINED -> GENERAL).
        VkImage scatter[2]={slot.scatterInfo[0].image,slot.scatterInfo[1].image};toGeneral(2,scatter);
        // FEFOG1: march and blurs at the scatter images' size, a reduced march has its own vertical blur, the composite
        // is always at the screen's size
        VkPipeline passes[4]={s->march,s->blurH,s->composite,VK_NULL_HANDLE};uint32_t n=3;
        if(s->scale>1) {passes[2]=s->blurV;passes[3]=s->composite;n=4;}
        for(uint32_t i=0;i<n;++i) {
            const bool screen=i+1==n;
            if(i) s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,0,1,&between,0,nullptr,0,nullptr);
            s->CmdBindPipeline(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,passes[i]);
            s->CmdDispatch(ctx.cmd,((screen?s->width:s->lowWidth)+7)/8,((screen?s->height:s->lowHeight)+7)/8,1);
        }
    } else {
        s->CmdBindPipeline(ctx.cmd,VK_PIPELINE_BIND_POINT_COMPUTE,s->pipeline);
        s->CmdDispatch(ctx.cmd,(s->width+7)/8,(s->height+7)/8,1);
    }
    if(!grid) s->havePrev=false; // GRILLE1: a frame without the grid breaks the history
    barrier.srcAccessMask=VK_ACCESS_SHADER_WRITE_BIT;barrier.dstAccessMask=VK_ACCESS_SHADER_READ_BIT|VK_ACCESS_TRANSFER_READ_BIT;
    s->CmdPipelineBarrier(ctx.cmd,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT,VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT|VK_PIPELINE_STAGE_TRANSFER_BIT,0,1,&barrier,0,nullptr,0,nullptr);
    slot.shareScatter=(split||grid)&&mode==0;slot.serial=s->last=ctx.serial;s->error="";return true;
}
bool Effect::CurrentScatter(uint64_t serial,VkImageView& view,VkExtent2D& extent) const {
    view=VK_NULL_HANDLE;extent={};if(!state_||!serial)return false;
    // FEFOG1: a reduced image covers lowWidth x scale screen pixels (the halos' uv are fractions of this extent)
    for(const auto& slot:state_->slots)if(slot.serial==serial&&slot.shareScatter&&slot.scatter[1]){view=slot.scatterInfo[1].view;extent={state_->lowWidth*state_->scale,state_->lowHeight*state_->scale};return true;}
    return false;
}
bool Effect::Shutdown(uint64_t completed) {
    auto* s=state_;if(!s) return true;if(completed<s->last) {s->error="fog shutdown pending serial";return false;}
    for(auto& slot:s->slots) {
        if(slot.handle) s->api->RetireBuffer(slot.handle,slot.serial);
        for(auto handle:slot.scatter) if(handle) s->api->RetireImage(handle,slot.serial);
    }
    // GRILLE1: the grid volumes (every frame that used them has completed), the blue noise, the linear sampler
    for(auto& v:s->vol) s->DestroyVolume(v);
    for(auto& v:s->retired) s->DestroyVolume(v);
    if(s->noise) s->api->RetireImage(s->noise,s->last);
    if(s->noiseUpload) s->api->RetireBuffer(s->noiseUpload,s->last);
    s->DestroyVolume(s->fogNoise); // BRUIT1 (every frame that used it has completed)
    if(s->fogNoiseUpload) s->api->RetireBuffer(s->fogNoiseUpload,s->last);
    if(s->phase) s->api->RetireImage(s->phase,s->last); // PHASE1
    if(s->phaseUpload) s->api->RetireBuffer(s->phaseUpload,s->last);
    if(s->linear) s->DestroySampler(s->device.device,s->linear,nullptr);
    if(s->wrap) s->DestroySampler(s->device.device,s->wrap,nullptr); // BANC3
    s->DestroyPageImages(); // PAGES1 (every frame that used them has completed)
    for(auto handle:s->tableUpload) if(handle) s->api->RetireBuffer(handle,s->last);
    for(auto handle:s->lampBuf) if(handle) s->api->RetireBuffer(handle,s->last); // LAMPES1
    for(auto handle:s->clusterBuf) if(handle) s->api->RetireBuffer(handle,s->last);
    if(s->tiles) s->api->RetireBuffer(s->tiles,s->last);
    if(s->heights) s->api->RetireBuffer(s->heights,s->last);
    if(s->pool) s->DestroyDescriptorPool(s->device.device,s->pool,nullptr);
    if(s->point) s->DestroySampler(s->device.device,s->point,nullptr);
    if(s->comparison) s->DestroySampler(s->device.device,s->comparison,nullptr);
    if(s->pipeline) s->DestroyPipeline(s->device.device,s->pipeline,nullptr);
    for(VkPipeline extra:{s->march,s->blurH,s->composite,s->blurV,s->inject,s->temporal,s->integrate,s->apply,s->pageClear,s->pageDraw,s->tileDepth,s->lampCluster}) if(extra) s->DestroyPipeline(s->device.device,extra,nullptr);
    if(s->layout) s->DestroyPipelineLayout(s->device.device,s->layout,nullptr);
    if(s->setLayout) s->DestroyDescriptorSetLayout(s->device.device,s->setLayout,nullptr);
    delete s;state_=nullptr;return true;
}
uint64_t Effect::LastUsed() const {return state_?state_->last:0;}
const char* Effect::Error() const {return state_?state_->error:"fog not initialized";}

#ifndef HD_FOG_STANDALONE

namespace {
Effect effect;
const WXL_VkRenderApi* api=nullptr;
void* stage=nullptr;
CVar *enabled=nullptr,*density=nullptr,*sunScale=nullptr,*ambient=nullptr,*shadow=nullptr,*debug=nullptr,*info=nullptr;
// HD FOG2 (Claude 2026-11-28): For Ever structure (64 cubic slices, volumefogglobalfog formula) and the 4 values
// the For Ever shaders receive from Wow.exe that no file holds (density scale, far distance, sun, colour level).
CVar *feMode=nullptr,*feDensity=nullptr,*feDistance=nullptr,*feSun=nullptr,*feColor=nullptr;
// RENDU1 (Claude 2026-11-28): hdRendu 0 = Ma version (nothing below runs), 1 = For Ever exact: For Ever's volume fog
// with the mode's own values (never Max's sliders) + For Ever's classic surface fog. The hdRenduFe* values are the
// numbers For Ever's program prepares and no file holds: they are solved from For Ever captures, not tuned by eye.
CVar *rendu=nullptr,*reDensity=nullptr,*reDistance=nullptr,*reSun=nullptr,*reColor=nullptr,*reClassic=nullptr,*reClassicDensity=nullptr,*reSky=nullptr; // CIEL1: reSky
CVar *reFade=nullptr,*reFadeScale=nullptr; // FONDU1
CVar *reSunDark=nullptr; // HALO1
CVar *reLines=nullptr; // LIGNES1 test
CVar *reFast=nullptr,*reScale=nullptr; // FEFOG1
CVar *reGrid=nullptr,*reSlices=nullptr,*reCell=nullptr; // GRILLE1
CVar *rePages=nullptr,*rePagesPerFrame=nullptr; // PAGES1
CVar *reHidden=nullptr; // CASES1
CVar *waterDepth=nullptr; // EAUPROF1
CVar *reLamps=nullptr,*reLampG=nullptr,*reLampForce=nullptr; // LAMPES1
Parameters current;
ShadowMaps currentMaps;
// BANC3 (Claude 2026-12-04): the banks Lumenveil handed over this frame, and whether the grid is drawn this frame
BankInputs currentBanks;
LampInputs currentLamps; // LAMPES1
bool gridFrame=false;
bool wanted=false;
bool sawRecord=false;
const char* lastInfo="";
float extraX=0,extraY=0;
// SOLEIL1 (Claude 2026-11-29): For Ever's glare shader multiplies the glare by a screen value read at the sun
// (fog in front of the sun). Here: the volume fog transmittance toward the sun, same sum as ScatterForEver's sky.
float sunFade=1;
CVar* sunInfo=nullptr;
float Clamp(float x,float lo,float hi) {return std::isfinite(x)?std::clamp(x,lo,hi):lo;}
bool ForEverExact() {return rendu && rendu->m_intValue==1;}
// GRILLE1 (Claude 2026-12-01): For Ever's froxel grid in the For Ever exact mode (hdRenduFeGrille 1)
bool GridOn() {return ForEverExact()&&reGrid&&reGrid->m_intValue!=0;}
    // HD: blend two Forever fogs, t = 0 keeps a, 1 gives b
    void LerpFog(HD::ForeverFog& a, const HD::ForeverFog& b, float t) {
        for (int i = 0; i < 3; i++) HD::LerpFogLayer(a.layers[i], b.layers[i], t);
        if (b.count > a.count) a.count = b.count;
    }

    // HD: Forever's fog for one light, clear weather blended to storm like the client's colours.
    bool LightFog(const LightRec* light, float time, float storm, HD::ForeverFog& out) {
        if (!HD::ForeverFogAt(light, 0, time, &out)) return false;
        if (storm > 0.0f) {
            HD::ForeverFog stormFog;
            if (HD::ForeverFogAt(light, 2, time, &stormFog)) LerpFog(out, stormFog, storm);
        }
        return true;
    }

    // HD: the fog where the camera is: the zone light, then the nearby area lights blended in by
    // distance (same falloff as DayNight::BlendAreaLight). Lights Forever does not have fade the fog out.
    // Returns how much Forever fog there is here (0 = none).
    // Claude 2026-11-13 lot LV10: same blend at any band time and storm (hdLvDensityAdapt reads the whole day).
    float CurrentForeverFogAt(HD::ForeverFog& fog, float time, float storm) {
        const DayNight::DNInfo& info = DayNight::g_dnInfo;
        const TSGrowableArray<const LightRec*>& lights = DayNight::g_areaLights;
        if (!lights.m_count) return 0.0f;

        bool have = LightFog(lights.m_data[0], time, storm, fog);
        float strength = have ? 1.0f : 0.0f;

        // ZONESH (lot H): For Ever's zone lights, between the global light and the circles (DayNight::DoAreaLights)
        const LightRec* zones[5];
        float zoneWeights[5];
        for (int32_t i = 0, n = HD::ForeverZonesHere(zones, zoneWeights); i < n; i++) {
            HD::ForeverFog other;
            const float w = zoneWeights[i];
            if (LightFog(zones[i], time, storm, other)) {
                if (!have) { fog = other; have = true; strength = w; }
                else { LerpFog(fog, other, w); strength += (1.0f - strength) * w; }
            } else if (!HD::ForeverSettingWithoutFog(zones[i], 0)) { // TROU1: a hole of our table leaves the fog as it is
                strength *= 1.0f - w;
            }
        }

        struct Near { const LightRec* light; float distSq; float weight; };
        Near nearLights[32];
        int32_t count = 0;
        for (uint32_t i = 1; i < lights.m_count && count < 32; i++) {
            const LightRec* light = lights.m_data[i];
            float dx = info.m_lightRefPos.x - light->m_gameCoords[0];
            float dy = info.m_lightRefPos.y - light->m_gameCoords[1];
            float dz = info.m_lightRefPos.z - light->m_gameCoords[2];
            float distSq = dx * dx + dy * dy + dz * dz;
            if (distSq >= light->m_gameFalloffEnd * light->m_gameFalloffEnd) continue;
            float distance = sqrtf(distSq);
            float weight = 1.0f;
            if (distance > light->m_gameFalloffStart) {
                float span = light->m_gameFalloffEnd - light->m_gameFalloffStart;
                weight = span > 0.0f ? Clamp(1.0f - (distance - light->m_gameFalloffStart) / span, 0.0f, 1.0f) : 0.0f;
            }
            if (weight <= 0.0f) continue;
            nearLights[count].light = light;
            nearLights[count].distSq = distSq;
            nearLights[count].weight = weight;
            count++;
        }
        // farthest first, so the nearest light wins
        for (int32_t i = 1; i < count; i++) {
            Near n = nearLights[i];
            int32_t j = i - 1;
            while (j >= 0 && nearLights[j].distSq < n.distSq) { nearLights[j + 1] = nearLights[j]; j--; }
            nearLights[j + 1] = n;
        }
        for (int32_t i = 0; i < count; i++) {
            HD::ForeverFog other;
            float w = nearLights[i].weight;
            if (LightFog(nearLights[i].light, time, storm, other)) {
                if (!have) { fog = other; have = true; strength = w; }
                else { LerpFog(fog, other, w); strength += (1.0f - strength) * w; }
            } else if (!HD::ForeverSettingWithoutFog(nearLights[i].light, 0)) { // TROU1: a hole of our table leaves the fog as it is
                strength *= 1.0f - w;
            }
        }
        return have ? strength : 0.0f;
    }

    // HD: the fog where the camera is, now (unchanged by lot LV10).
    float CurrentForeverFog(HD::ForeverFog& fog) {
        const DayNight::DNInfo& info = DayNight::g_dnInfo;
        return CurrentForeverFogAt(fog, HD::DayNightBandTime(info.m_dayProgression * 2880.0f), info.m_stormBlend);
    }


void Info(const char* value) {if(info && std::strcmp(lastInfo,value)){info->Set(value,true,false,false,false);lastInfo=value;}}
CVar* Var(const char* name,const char* help,const char* value,uint32_t flags=1) {
    if(auto* existing=CVar::LookupRegistered(name)) return existing;
    return CVar::Register(name,help,flags,value,nullptr,CATEGORY_GRAPHICS,false,nullptr,false);
}
int __cdecl Wanted(void*) {return wanted?1:0;}
void __cdecl Stage(void*,const WXL_VkStageContext* ctx) {if(ctx) {sawRecord=true;if(LumenComposedFog(ctx->serial)){Info("Lumen fog composed; reference retained for fallback");return;}Record(*ctx);}}
bool IsVulkan() {return g_theGxDevicePtr && g_theGxDevicePtr->DeviceApi()==GxApi_Vulkan;}
ShadowMaps Maps(uint64_t serial) {
    ShadowMaps result;
    if(!shadow || !shadow->m_intValue || CShadowCache::GetShadowMode()<=SHADOW_MEDIUM) return result;
    for(int i=0;i<3;++i) {
        auto& band=CShadowCache::s_extShadowBands[i];
        CTexture* texture=band.m_textures[band.m_current];if(!texture) return {};
        CGxTex* gx=TextureGetGxTex(texture,1,nullptr);
        const wxlvk::vk::texture::Image* image=nullptr;
        if(!gx || gx->m_needsCreation || !wxlvk::native::impl::ResolveTexture(gx,image) || !image || image->cube || image->layers!=1) return {};
        bool compare=gx->m_format==GxTex_D24X8;
        bool depth=image->format==VK_FORMAT_D16_UNORM || image->format==VK_FORMAT_D32_SFLOAT || image->format==VK_FORMAT_D24_UNORM_S8_UINT || image->format==VK_FORMAT_D32_SFLOAT_S8_UINT;
        if(compare && !depth) return {};
        if(i && compare!=result.comparison) return {};
        result.comparison=compare;result.view[i]=image->view;result.layout[i]=image->layout;
        if(result.layout[i]!=VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL && result.layout[i]!=VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL && result.layout[i]!=VK_IMAGE_LAYOUT_GENERAL) return {};
    }
    // GRILLE1: with CSM1 the 20 yd map is the first of For Ever's 4 cascades (rows 0..2 of s_shadowMatrices, the bands 3..11)
    if(CShadowCache::CsmSplits(result.splits)) {
        CTexture* texture=CShadowCache::s_extDynShadow.m_textures[0];
        CGxTex* gx=texture?TextureGetGxTex(texture,1,nullptr):nullptr;
        const wxlvk::vk::texture::Image* image=nullptr;
        if(gx && !gx->m_needsCreation && wxlvk::native::impl::ResolveTexture(gx,image) && image && !image->cube && image->layers==1 &&
           (gx->m_format==GxTex_D24X8)==result.comparison &&
           (image->layout==VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL || image->layout==VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL || image->layout==VK_IMAGE_LAYOUT_GENERAL)) {
            result.view[3]=image->view;result.layout[3]=image->layout;result.csm=true;
            std::memcpy(result.rows,&CShadowCache::s_shadowMatrices[0].x,sizeof result.rows);
        }
    }
    result.serial=serial;return result;
}
// AR1: never no fog of ours: the For Ever fog is on with hdFog 1, and also whenever Lumenveil's fog is off.
bool On() {
    if(!enabled) return false;
    if(ForEverExact()) return true; // RENDU1
    if(enabled->m_intValue!=0) return true;
    const CVar* lumen=CVar::LookupRegistered("hdLvFog");
    return !lumen || lumen->m_intValue==0;
}
// RENDU1 (Claude 2026-11-28): For Ever's classic surface fog, packed like its cb5 entries (14 rows each, the layout
// of WebWowViewerCpp's PSFog, MapSceneRenderer::updateSceneWideChunk). Same lights and weights as the volume fog:
// the zone light, then the nearby area lights (nearest last); each later light takes weight w from the earlier ones.
// A light without classic fog is an empty entry (its pixels keep their colour). Returns the number of entries.
float SunFogDayCurve(float day) { // WebWowViewerCpp sunFogStrengthDayCurve: 6:30-7:00 up, 18:00-18:30 down
    const float upA=.2708333f,upB=.2916667f,downA=.75f,downB=.7708333f;
    if(day<=upA || day>=downB) return 0;
    if(day<upB) return (day-upA)/(upB-upA);
    if(day<=downA) return 1;
    return 1-(day-downA)/(downB-downA);
}
float Lin(float c) {return std::pow(std::clamp(c,0.0f,1.0f),2.2f);}
void PackClassic(Row* R,const HD::ForeverClassicFog* f,float weight,float sx,float sy,float sz,float camZ,float farClip,float day) {
    for(int i=0;i<14;++i) R[i]={};
    R[12].w=weight;
    if(!f) {R[0].y=-1;return;} // empty entry
    const float dmf=Clamp(reClassicDensity?reClassicDensity->m_floatValue:.0005f,0,1);
    const float fogEnd=std::min(std::max(f->fogEnd,277.5f),farClip);
    const float fogStart=std::min(fogEnd,3000.0f)*std::clamp(f->fogScaler,-1.0f,1.0f);
    R[0]={fogStart,fogEnd,std::max(f->fogDensity,.9f)*dmf,0};
    R[2]={0,0,1,camZ-f->fogHeight};
    R[3]={Lin(f->skyFogColor[0]),Lin(f->skyFogColor[1]),Lin(f->skyFogColor[2]),std::clamp(f->fogHeightScaler,-1.0f,1.0f)};
    R[4]={f->fogHeightDensity*dmf,Lin(f->endFogColor[0]),Lin(f->endFogColor[1]),Lin(f->endFogColor[2])};
    R[5]={f->sunFogAngle,Lin(f->sunFogColor[0]),Lin(f->sunFogColor[1]),Lin(f->sunFogColor[2])};
    R[6]={Lin(f->fogHeightColor[0]),Lin(f->fogHeightColor[1]),Lin(f->fogHeightColor[2]),f->endFogColorDistance>0?f->endFogColorDistance:1000};
    R[7]={f->sunAngleBlend*SunFogDayCurve(day)*f->sunFogStrength,f->sunFogStrength,1,1};
    R[8]={sx,sy,sz,f->fogZScalar};
    auto len2=[](const float* c){return c[0]*c[0]+c[1]*c[1]+c[2]*c[2]+c[3]*c[3];};
    // LightData stores the curves constant first; the shader reads x = cubic .. w = constant
    auto rev=[](Row& r,const float* c){r={c[3],c[2],c[1],c[0]};};
    if(len2(f->heightCoeff)<=1.1920929e-7f) R[9]={1,0,0,0};else rev(R[9],f->heightCoeff);
    rev(R[10],f->mainCoeff);rev(R[11],f->heightDensityCoeff);
    const bool artistic=len2(f->mainCoeff)>1.1920929e-7f || len2(f->heightDensityCoeff)>1.1920929e-7f;
    const bool mainOk=f->mainStart+.001f<=f->mainEnd;
    R[12]={mainOk?f->mainEnd:f->mainStart+.001f,std::max(f->mainStart,0.0f),artistic?0.0f:1.0f,weight};
    R[13]={Lin(f->endFogHeightColor[0]),Lin(f->endFogHeightColor[1]),Lin(f->endFogHeightColor[2]),f->fogStartOffset};
}
// The light's classic fog, clear weather blended toward its storm setting (slot 2) like the volume fog.
bool ClassicAt(const LightRec* light,float time,float storm,HD::ForeverClassicFog& out) {
    if(!HD::ForeverClassicFogAt(light,0,time,&out)) return false;
    HD::ForeverClassicFog wet;
    if(storm>0 && HD::ForeverClassicFogAt(light,2,time,&wet)) {
        float* a=&out.fogEnd;const float* b=&wet.fogEnd;
        const size_t n=sizeof(HD::ForeverClassicFog)/sizeof(float);
        for(size_t i=0;i<n;i++) a[i]+=(b[i]-a[i])*storm;
    }
    return true;
}
int BuildClassic(float sx,float sy,float sz,float camZ,float farClip) {
    const DayNight::DNInfo& info=DayNight::g_dnInfo;
    const TSGrowableArray<const LightRec*>& lights=DayNight::g_areaLights;
    current.flags[2]=0;
    if(!lights.m_count) return 0;
    const float time=HD::DayNightBandTime(info.m_dayProgression*2880.0f);
    const float day=info.m_dayProgression-std::floor(info.m_dayProgression);
    struct Entry {HD::ForeverClassicFog fog;bool have;float w;float distSq;};
    Entry e[33];int n=0;
    e[0].have=ClassicAt(lights.m_data[0],time,info.m_stormBlend,e[0].fog);e[0].w=1;e[0].distSq=0;n=1;
    // ZONESH (lot H): For Ever's zone lights are folded into entry 0 (the global light), before the circles, as
    // DayNight::DoAreaLights blends them: the shader's 4 entries stay the global light + the 3 nearest circles.
    {const LightRec* zones[5];float zw[5];
     for(int32_t i=0,zn=HD::ForeverZonesHere(zones,zw);i<zn;i++) {
        HD::ForeverClassicFog z;
        if(!ClassicAt(zones[i],time,info.m_stormBlend,z)) continue;
        if(!e[0].have) {e[0].fog=z;e[0].have=true;continue;}
        float* a=&e[0].fog.fogEnd;const float* b=&z.fogEnd;
        for(size_t c=0;c<sizeof(HD::ForeverClassicFog)/sizeof(float);c++) a[c]+=(b[c]-a[c])*zw[i];
     }}
    for(uint32_t i=1;i<lights.m_count && n<33;i++) {
        const LightRec* light=lights.m_data[i];
        float dx=info.m_lightRefPos.x-light->m_gameCoords[0],dy=info.m_lightRefPos.y-light->m_gameCoords[1],dz=info.m_lightRefPos.z-light->m_gameCoords[2];
        float distSq=dx*dx+dy*dy+dz*dz;
        if(distSq>=light->m_gameFalloffEnd*light->m_gameFalloffEnd) continue;
        float distance=std::sqrt(distSq),w=1;
        if(distance>light->m_gameFalloffStart) {
            float span=light->m_gameFalloffEnd-light->m_gameFalloffStart;
            w=span>0?Clamp(1-(distance-light->m_gameFalloffStart)/span,0,1):0;
        }
        if(w<=0) continue;
        e[n].have=ClassicAt(light,time,info.m_stormBlend,e[n].fog);e[n].w=w;e[n].distSq=distSq;n++;
    }
    // farthest first (nearest wins), then keep the zone light and the 3 nearest: For Ever's shader takes 4 entries
    std::sort(e+1,e+n,[](const Entry& a,const Entry& b){return a.distSq>b.distSq;});
    int first=n>4?n-3:1;
    Entry kept[4];int k=0;kept[k++]=e[0];for(int i=first;i<n;i++) kept[k++]=e[i];
    bool any=false;for(int i=0;i<k;i++) any=any||kept[i].have;
    if(!any) return 0;
    // weights of the nested blend: each later light w, the earlier ones x (1 - w)
    float weights[4]={1,0,0,0};
    for(int i=1;i<k;i++) {for(int j=0;j<i;j++) weights[j]*=1-kept[i].w;weights[i]=kept[i].w;}
    for(int i=0;i<k;i++) PackClassic(&current.classic[i*14],kept[i].have?&kept[i].fog:nullptr,weights[i],sx,sy,sz,camZ,farClip,day);
    // COULEUR1 (Claude 2026-12-07): the shader takes every colour from entry 0 (only the distances are per entry). Entry 0
    // held the global light's own colours, so under circles that replace it (Eastern Plaguelands: weight 1) the far
    // ground still took the global light's fog colour (noon 7748: 659EBB, blue, instead of CB6A26). The colours are the
    // blend of every light, in the client's order (global + zones, then the circles farthest first, each by its weight),
    // as WebWowViewerCpp mixes each FogResult colour (DayNightLightHolder::getLightResultsFromDB, mixStructure).
    {   float col[5][3]={};bool any0=false;
        auto take=[&](const HD::ForeverClassicFog& f,float w) {
            const float* src[5]={f.skyFogColor,f.endFogColor,f.sunFogColor,f.fogHeightColor,f.endFogHeightColor};
            for(int c=0;c<5;c++) for(int a=0;a<3;a++) col[c][a]=any0?col[c][a]+(src[c][a]-col[c][a])*w:src[c][a];
            any0=true;
        };
        for(int i=0;i<n;i++) if(e[i].have) take(e[i].fog,i==0?1.0f:e[i].w);
        Row* R=&current.classic[0];
        R[3].x=Lin(col[0][0]);R[3].y=Lin(col[0][1]);R[3].z=Lin(col[0][2]);
        R[4].y=Lin(col[1][0]);R[4].z=Lin(col[1][1]);R[4].w=Lin(col[1][2]);
        R[5].y=Lin(col[2][0]);R[5].z=Lin(col[2][1]);R[5].w=Lin(col[2][2]);
        R[6].x=Lin(col[3][0]);R[6].y=Lin(col[3][1]);R[6].z=Lin(col[3][2]);
        R[13].x=Lin(col[4][0]);R[13].y=Lin(col[4][1]);R[13].z=Lin(col[4][2]);
    }
    current.flags[2]=uint32_t(k);
    return k;
}
// SOLEIL1: transmittance of the For Ever exact volume fog along the sky ray toward the sun (the sky pixel under
// the glare): ScatterForEver's 64 cubic slices, no jitter, sun side lit (S = 1, so shadowMul plays no part).
float SunTransmittance(float sx,float sy,float sz,float farD) {
    const auto& dn=DayNight::g_dnInfo;
    float view=dn.m_cameraDir.x*sx+dn.m_cameraDir.y*sy+dn.m_cameraDir.z*sz;
    float rayLen=1.0f/std::clamp(view,.5f,1.0f); // ray length per unit of view depth at the sun's pixel
    float tau=0;
    for(int k=0;k<64;k++) {
        float u0=k/64.0f,u1=(k+1)/64.0f,um=(k+.5f)/64.0f;
        float z0=farD*u0*u0*u0,z1=farD*u1*u1*u1,zm=farD*um*um*um;
        float thick=std::max((z1-z0)*rayLen,1e-4f),d=zm*rayLen,h=dn.m_cameraPos.z+sz*d;
        for(int i=0;i<3;i++) {
            const int b=9+i*5;const float layerDen=current.r[b].w;
            if(layerDen<=0) continue;
            float x=d-current.r[b+2].x,cov=std::clamp(x/thick,0.0f,1.0f);
            if(cov<=0) continue;
            float ramp=1+current.r[b+2].y*std::pow(std::max(std::clamp(std::max(x,0.0f)/farD,0.0f,1.0f),1e-6f),current.r[b+2].z);
            // FONDU1 (Claude 2026-11-29, choice of Max): the glare keeps SOLEIL1's look from before FONDU1, i.e. the
            // fog toward the sun without the height fades (thinner fog upward let the 3.3.5 glare blotch back in)
            (void)h; const float fade=1.0f;
            tau+=layerDen*thick*cov*ramp*fade;
        }
    }
    return std::isfinite(tau)?std::exp(-tau):1.0f;
}
// BRUIT1 (Claude 2026-12-06): For Ever's fog noise, rows fog.noise[4i..4i+3] of layer i (For Ever exact, grid). Each
// octave drifts with the wind: its phase (in tiles) moves by direction x speed / tile per second, and when the tile
// size changes (zones, time keys blending) it is shifted so the pattern stays still at the camera (coa-vfog's
// AuthoredNoiseScroll). The shader reads frac((world - phase x tile) / tile).
struct NoiseScroll {float phase[2][3]{};float inv[2]{};};
NoiseScroll noiseScroll[3];
std::chrono::steady_clock::time_point noiseClock{};bool noiseClockSet=false;
void NoiseRows(int i,const HD::ForeverFogLayer& l,float base,float camX,float camY,float camZ,float dt) {
    NoiseScroll& st=noiseScroll[i];
    const float weight=Clamp(l.noiseWeight,0,1)*Clamp(l.noiseStrength,0,1);
    const float cam[3]={camX,camY,camZ};
    int on=0;
    for(int o=0;o<2;++o) {
        const float tile=l.noiseTile[o]*100.0f; // hundreds of yards
        Row& r=current.noise[i*4+o];
        if(weight<=0||!(tile>0)||!std::isfinite(tile)) {st.inv[o]=0;r={};continue;}
        const float inv=1.0f/tile;
        for(int a=0;a<3;++a) {
            float& phase=st.phase[o][a];
            if(st.inv[o]>0) phase+=cam[a]*(inv-st.inv[o]);
            phase+=l.noiseDir[o][a]*l.noiseSpeed[o]*inv*dt;
            phase-=std::floor(phase);
            if(!std::isfinite(phase)) phase=0;
        }
        st.inv[o]=inv;
        r={st.phase[o][0]*tile,st.phase[o][1]*tile,st.phase[o][2]*tile,inv};
        ++on;
    }
    if(!on) {current.noise[i*4+2]={};current.noise[i*4+3]={};return;}
    current.noise[i*4+2]={std::pow(Clamp(l.noiseColor[0],0,1),2.2f)*base,std::pow(Clamp(l.noiseColor[1],0,1),2.2f)*base,
                          std::pow(Clamp(l.noiseColor[2],0,1),2.2f)*base,weight};
    current.noise[i*4+3]={1.0f/float(on),current.noise[i*4].w>0?1.0f:0,current.noise[i*4+1].w>0?1.0f:0,0};
}
bool BuildLive() {
    sunFade=1; // SOLEIL1
    current={};currentMaps={};wanted=On();
    if(!wanted) {Info("off");return false;}
    HD::ForeverFog fog{};float weight=CurrentForeverFog(fog);
    int mode=debug?std::clamp(debug->m_intValue,0,4):0;
    int classicCount=0; // RENDU1: For Ever's classic surface fog (For Ever exact only)
    // CLASSIQUE1 (Claude 2026-12-07): For Ever's terrain shader runs its classic fog loop only when cb5[168].y == 0, and cb5[168]
    // is its volume fog row (.x = the grid's far end): the classic fog is used ONLY where the volume fog is off. Before, both
    // were drawn here (double haze: Goldshire's blue veil, Light's Hope's orange wall). Now: only where For Ever has no volume fog.
    if(ForEverExact() && weight<=0 && (!reClassic || reClassic->m_intValue!=0)) {
        auto& d0=DayNight::g_dnInfo;auto toSun=DayNight::g_planets.m_sun.m_position-d0.m_cameraPos;
        float l0=std::sqrt(toSun.x*toSun.x+toSun.y*toSun.y+toSun.z*toSun.z);
        if(l0<1e-4f) {toSun.x=0;toSun.y=0;toSun.z=1;l0=1;}
        classicCount=BuildClassic(toSun.x/l0,toSun.y/l0,toSun.z/l0,d0.m_cameraPos.z,d0.m_farClip>50?d0.m_farClip:1000);
    }
    if(weight<=0 && !mode && !classicCount) {wanted=false;Info("Vulkan fog: no fog data for this light");return false;}
    auto& dn=DayNight::g_dnInfo;
    current.r[5]={dn.m_cameraPos.x,dn.m_cameraPos.y,dn.m_cameraPos.z,dn.m_farClip>50?dn.m_farClip:1000};
    auto sun=DayNight::g_planets.m_sun.m_position-dn.m_cameraPos;
    float length=std::sqrt(sun.x*sun.x+sun.y*sun.y+sun.z*sun.z);
    if(length<1e-4f) {sun.x=0;sun.y=0;sun.z=1;length=1;}
    sun.x/=length;sun.y/=length;sun.z/=length;current.r[6]={sun.x,sun.y,sun.z,0};
    const bool exact=ForEverExact(); // RENDU1
    const bool fe=exact || (feMode && feMode->m_intValue!=0);
    const float farEnd=exact?Clamp(reDistance?reDistance->m_floatValue:1000,50,20000):fe?Clamp(feDistance?feDistance->m_floatValue:1000,50,20000):5000;
    current.r[7].z=float(mode);current.r[8]={farEnd,1.0f/farEnd,0,0};
    if(exact&&reLines) current.r[8].z=float(std::clamp(reLines->m_intValue,0,3)); // LIGNES1 test, For Ever exact only
    if(exact&&(!reFast||reFast->m_intValue!=0)) current.r[8].z+=4; // FEFOG1: the exact fast path
    if(exact&&reFast&&reFast->m_intValue>=2) current.r[8].z+=reFast->m_intValue==2?8:24; // FEFOG1: proof (2), witness (3)
    current.grid[34]={exact&&(!reHidden||reHidden->m_intValue!=0)?1.0f:0.0f,!waterDepth||waterDepth->m_intValue!=0?1.0f:0.0f,0,0}; // CASES1 (For Ever exact); y: EAUPROF1 (every mode, read by the CPU only)
    // LAMPES1: the lamps in the grid (For Ever exact, hdRenduFeLampes 1 or 2): on, g, strength (Effect::Record: clusters)
    current.grid[35]={exact&&reLamps&&reLamps->m_intValue>0?1.0f:0.0f,Clamp(reLampG?reLampG->m_floatValue:0,-.95f,.95f),
                      Clamp(reLampForce?reLampForce->m_floatValue:1,0,100),0};
    current.extra={extraX,extraY,0,0}; // FEFOG1: back on its own line (LIGNES1 had put it inside the comment above)
    current.flags[1]=fe?1u:0u;
    current.flags[3]=exact&&reSky&&reSky->m_intValue==0?1u:0u; // CIEL1 (For Ever exact only)
    float den=(exact?1.0f:Clamp(density?density->m_floatValue:1,0,5))*weight;
    float lit=Clamp(sunScale?sunScale->m_floatValue:1,0,5)*.88f;
    float base=Clamp(ambient?ambient->m_floatValue:1,0,5)*.034f;
    float perYard=.0035f;
    if(fe) {
        // the database value x hdFogFeDensity = extinction per yard; colours sRGB -> linear x hdFogFeColor;
        // sun colour (linear) x layer intensity x hdFogFeSun x phase (1 toward the sun)
        perYard=Clamp(feDensity?feDensity->m_floatValue:.01f,0,1);
        lit=Clamp(feSun?feSun->m_floatValue:1,0,20);
        base=Clamp(feColor?feColor->m_floatValue:1,0,20);
        if(exact) { // RENDU1: the mode's own values
            perYard=Clamp(reDensity?reDensity->m_floatValue:.01f,0,1);
            lit=Clamp(reSun?reSun->m_floatValue:1,0,20);
            base=Clamp(reColor?reColor->m_floatValue:1,0,20);
        }
    }
    float noiseDt=0; // BRUIT1: seconds since the last frame (at most a quarter of a second)
    {const auto now=std::chrono::steady_clock::now();
     if(noiseClockSet) noiseDt=std::clamp(std::chrono::duration<float>(now-noiseClock).count(),0.0f,.25f);
     noiseClock=now;noiseClockSet=true;}
    for(int i=0;i<3 && i<fog.count;++i) {
        const auto& l=fog.layers[i];if(!l.flags || l.density<=0) continue;
        auto& a=current.r[9+i*5];auto& b=current.r[10+i*5];auto& c=current.r[11+i*5];auto& d=current.r[12+i*5];auto& e=current.r[13+i*5];
        a={std::pow(l.emissive[0],2.2f)*base,std::pow(l.emissive[1],2.2f)*base,std::pow(l.emissive[2],2.2f)*base,l.density*perYard*den};
        b={std::pow(l.diffuse[0],2.2f)*l.intensity*lit,std::pow(l.diffuse[1],2.2f)*l.intensity*lit,std::pow(l.diffuse[2],2.2f)*l.intensity*lit,l.g};
        if(exact) {
            // RENDU3 (Claude 2026-11-28): the layer flags as For Ever's volumefogglobalfog reads them (the only
            // four bits its shader tests): 2 = sun shadow, 32 = height fades on, 64 = first fade, 128 = second
            // fade. A fade whose bit is off has rate 0 here, so it multiplies by exp(0) = 1, as For Ever skips it.
            // FONDU1 (Claude 2026-11-29): no layer of For Ever's data carries bit 32 (flags 8..15 only) while 2826
            // layers have fade rates, so For Ever's engine sets 32/64/128 itself. hdRenduFondu 1 = the height fades
            // always on (rate 0 = exp(0) = 1, as a skipped fade); 0 = before (bits from the data: never on).
            const bool forced=reFade&&reFade->m_intValue!=0;
            const bool fades=forced||(l.flags&32)!=0;
            // HAUTREL1 (Claude 2026-12-06): For Ever's fade rate is the column x 0.01 per yard (volumefogglobal_7674322:
            // x 0.014427 before exp2); hdRenduFonduEchelle defaults to it (was 0.02, chosen by eye before the proof)
            const float scale=forced&&reFadeScale?Clamp(reFadeScale->m_floatValue,0,10):.01f;
            // HAUTREL1: the heights of a layer with bit 2 (heights relative, 6349 of For Ever's layers) are relative to the
            // camera: For Ever adds its camera height cb0[6].w (volumefogglobal_7674322). Before, every layer was in world
            // z (G9), so a layer thinning above its height 0 vanished over high ground. The weight is the blended one
            // (zones, time keys): no jump at zone edges.
            const float rel=HD::FogRelativeHeightWeight(l)*dn.m_cameraPos.z;
            // OMBRE2 (Claude 2026-12-06, choice of Max): bit 2 (For Ever's sun shadow) always on: the sun in the fog is always
            // blocked by the trees and the ground. Taken from the blended light zones, the bit jumped at their edges (rain,
            // Tirisfal) and the fog flipped between dark with rays and flat bright.
            c={l.start,l.strength,l.exponent,1.0f};
            d={fades&&(forced||(l.flags&64))?l.topRate*scale:0,l.topHeight+rel,fades&&(forced||(l.flags&128))?l.bottomRate*scale:0,l.bottomHeight+rel};
        } else {
            c={l.start,l.strength,l.exponent,HD::SmoothFogFeatures()?HD::FogShadowWeight(l):((l.flags&1)?1.0f:0)};
            float rel=(HD::SmoothFogFeatures()?HD::FogRelativeHeightWeight(l):((l.flags&2)?1.0f:0))*dn.m_playerPos.z;
            d={l.topRate*.01f,l.topHeight+rel,l.bottomRate*.01f,l.bottomHeight+rel};
        }
        e={std::pow(l.shadow[0],2.2f)*base,std::pow(l.shadow[1],2.2f)*base,std::pow(l.shadow[2],2.2f)*base,l.shadowMul};
        if(exact) NoiseRows(i,l,base,dn.m_cameraPos.x,dn.m_cameraPos.y,dn.m_cameraPos.z,noiseDt); // BRUIT1
    }
    // NUIT1 (Claude 2026-11-30, For Ever exact only): a sun under the ground does not light the fog. At night the
    // drawn sun sits 10 degrees under the horizon; the layers with the shadow flag already get no sun then
    // (r[33].z = 0), the others kept its full glow, which came out at the foot of the mountains (Gilneas).
    // Sun above the horizon (sun.z >= 0): nothing changes.
    if(exact && sun.z<0) {
        const float under=Clamp(1+sun.z*20,0,1); // 1 at the horizon, 0 from 3 degrees under it
        for(int i=0;i<3;i++) if(current.r[11+i*5].w==0) {auto& b=current.r[10+i*5];b.x*=under;b.y*=under;b.z*=under;}
    }
    current.r[33].z=Clamp(sun.z*4+.2f,0,1);
    if(exact) { // SOLEIL1: For Ever exact only, Ma version keeps its glare untouched
        sunFade=SunTransmittance(sun.x,sun.y,sun.z,farEnd);
        // HALO1 (Claude 2026-11-29, choice of Max): the fog's sun halo level follows the same measure as the
        // glare: thick fog toward the sun (Tirisfal, Duskwood: transmittance 0) = hdRenduFeSunSombre, clear
        // sky (transmittance 1) = hdRenduFeSun, linear in between; clear zones keep their halo.
        float halo=lit;
        if(reSunDark&&lit>0) {
            const float dark=Clamp(reSunDark->m_floatValue,0,20);
            halo=dark+(lit-dark)*std::clamp(sunFade,0.0f,1.0f);
            const float k=halo/lit;
            for(int i=0;i<3;i++) {auto& b=current.r[10+i*5];b.x*=k;b.y*=k;b.z*=k;}
        }
        if(sunInfo) {char text[96];std::snprintf(text,sizeof text,"glare x %.3f (fog toward the sun), halo %.3f",sunFade,halo);sunInfo->Set(text,true,false,false,false);}
    }
    return true;
}
}
bool Init() {
    if(stage) return true;
    enabled=Var("hdFog","Azeroth Remastered: Azeroth Remastered volumetric fog, 1 on / 0 off when Lumenveil fog is on (never no fog: AR1)","0");
    density=Var("hdFogDensity","HD: fog density multiplier, 0..5","1");sunScale=Var("hdFogSun","HD: sun scattering multiplier, 0..5","1");
    ambient=Var("hdFogAmbient","HD: ambient fog multiplier, 0..5","1");
    feMode=Var("hdFogFe","HD FOG2: 1 = For Ever structure (64 cubic slices), 0 = the older 32-step port","1");
    feDensity=Var("hdFogFeDensity","HD FOG2: extinction per yard for a database density of 1","0.01");
    feDistance=Var("hdFogFeDistance","HD FOG2: far end of the fog volume, yards","1000");
    feSun=Var("hdFogFeSun","HD FOG2: sun scattering level","1");
    feColor=Var("hdFogFeColor","HD FOG2: fog colour level (linear)","1");
    rendu=Var("hdRendu","Azeroth Remastered RENDU1: 0 = Ma version, 1 = For Ever exact","0");
    reDensity=Var("hdRenduFeDensity","RENDU1 For Ever exact: volume fog extinction per yard for a database density of 1 (For Ever value, solved from captures)","0.01");
    reDistance=Var("hdRenduFeDistance","RENDU1 For Ever exact: far end of the volume fog, yards (For Ever value, solved from captures)","1000");
    reSun=Var("hdRenduFeSun","RENDU1 For Ever exact: volume fog sun scattering level (For Ever value, solved from captures)","1");
    reColor=Var("hdRenduFeColor","RENDU1 For Ever exact: volume fog colour level (For Ever value, solved from captures)","1");
    reClassic=Var("hdRenduClassique","RENDU1 For Ever exact: 1 = For Ever's classic surface fog where For Ever has no volume fog (its cb5[168].y rule, CLASSIQUE1), 0 = never","1");
    reClassicDensity=Var("hdRenduClassicDensity","RENDU1 For Ever exact: classic fog density per database unit (WebWowViewerCpp 0.0005)","0.0005");
    reSky=Var("hdRenduCielBrume","CIEL1 For Ever exact: 1 = the sky inside the volume fog (before), 0 = the sky keeps its own colours (fog on the world only)","1");
    reFade=Var("hdRenduFondu","FONDU1 For Ever exact: 1 = height fades on every layer (For Ever's engine sets them), 0 = before","1");
    reFadeScale=Var("hdRenduFonduEchelle","FONDU1 For Ever exact: fade rate column x this = per yard (HAUTREL1: 0.01 = For Ever's shader)","0.01");
    shadow=Var("hdFogShadow","HD: sun shadow cascades in the fog","1");
    debug=Var("hdFogDebug","HD: 1 distance, 2 depth, 3 fog alone, 4 sun shadows","0",0);info=Var("hdFogInfo","HD: fog status","off",0);
    reLines=Var("hdRenduFeLignes","LIGNES1 test For Ever exact: 0 = as before, 1 = no per-pixel jitter, 2 = blur follows sloped surfaces, 3 = both","0");
    reSunDark=Var("hdRenduFeSunSombre","HALO1 For Ever exact: sun halo level where the fog toward the sun is thick (hdRenduFeSun stays the clear-sky level)","0.25");
    reFast=Var("hdRenduFeRapide","FEFOG1 For Ever exact: 1 = the volume fog's exact fast path (same image: known results not worked out, each view depth read once by the blurs), 0 = before, 2 = proof at hdRenduFeEchelle 1 (green = equal, magenta = different), 3 = witness of the proof (must show magenta)","1");
    reScale=Var("hdRenduFeEchelle","FEFOG1 For Ever exact: the volume fog march at 1 = every pixel (before), 2 = one pixel in 2 on each axis, 4 = one in 4; blurred there and brought up to the screen by depth","2");
    reGrid=Var("hdRenduFeGrille","GRILLE1 For Ever exact: 1 = For Ever's froxel fog (3D grid, blue noise + golden ratio each frame, 95/5 blend with the reprojected previous frame, front-to-back sum, trilinear read at each pixel's depth), 0 = the per-pixel march (before)","1");
    reSlices=Var("hdRenduFeTranches","GRILLE1 For Ever exact: slices of the grid, 64 / 96 / 128 / 192 (For Ever's 4 fog qualities; 192 = its level 4)","192");
    rePages=Var("hdRenduFePages","PAGES1 For Ever exact (grid): 1 = For Ever's far shadow map by pages in the fog (its sampling; filled with the terrain: loaded chunks + the far WDL relief), 0 = cascades only (before)","1");
    reHidden=Var("hdRenduFeCasesCachees","CASES1 For Ever exact (grid): 1 = the grid cells behind every pixel of their column and its neighbours are not filled (read by no pixel; -0.45 ms at Grom'gol 18h, same image to the eye), 0 = every cell filled (before)","1");
    reLamps=Var("hdRenduFeLampes","LAMPES1 For Ever exact (grid): the lamps glow in the fog as For Ever's volumefoglightscatter (each grid cell adds its lamps' light x its own fog density): 2 = these only, the Lumenveil halos off (For Ever), 1 = both, 0 = Lumenveil halos only (default, Max's choice 2026-12-07)","0");
    reLampG=Var("hdRenduFeLampesG","LAMPES1: the lamps' phase in the fog, -0.95..0.95 (0 = even all round; For Ever's own value is sent by its engine, not readable)","0");
    reLampForce=Var("hdRenduFeLampesForce","LAMPES1: strength of the lamps in the fog, 0..100 (For Ever's own value is sent by its engine, not readable)","1");
    waterDepth=Var("hdBrouillardEauProf","EAUPROF1: 1 = the fog stops at the water surface each pixel sees (the depth with the Cata water), 0 = the fog goes on to the bottom (no stop at the water)","1");
    rePagesPerFrame=Var("hdRenduFePagesParImage","PAGES1: pages drawn per frame (1..8)","4");
    reCell=Var("hdRenduFeCase","GRILLE1 For Ever exact: screen pixels per grid cell on each axis (4..32; For Ever's own value is set by its engine and not readable)","8");
    sunInfo=Var("hdRenduSoleilInfo","SOLEIL1 For Ever exact: sun glare factor from the fog toward the sun","",0);
    api=wxl::ScriptMgr::GetInterface<const WXL_VkRenderApi>(WXL_VK_RENDER_API_NAME,WXL_VK_RENDER_API_VERSION);
    if(!api || api->structSize<offsetof(WXL_VkRenderApi,UnregisterStage)+sizeof(api->UnregisterStage) || !api->RegisterStage || !api->UnregisterStage || !effect.Init(api)) {Info("Vulkan fog: Init failed");return false;}
    WXL_VkStageDesc desc{};desc.structSize=sizeof desc;desc.point=Point;desc.order=100;
    desc.flags=WXL_VK_STAGE_NEEDS_DEPTH|WXL_VK_STAGE_WRITES_COLOR;desc.Wanted=Wanted;desc.Run=Stage;
    stage=api->RegisterStage(&desc,"HD.Fog");
    if(!stage) {effect.Shutdown(0);Info("Vulkan fog: exact before-spells point not installed");return false;}
    Info("off");return true;
}
void Resize() {
    if(!stage || !On()) return;
    VkFormat format{};VkExtent2D extent{};
    // FEFOG1: For Ever exact only, hdRenduFeEchelle (Ma version: always every pixel)
    const uint32_t scale=ForEverExact()&&reScale?uint32_t(std::clamp(reScale->m_intValue,1,4)):1u;
    // GRILLE1: the grid (For Ever exact, hdRenduFeGrille 1): hdRenduFeCase pixels per cell, hdRenduFeTranches slices
    const uint32_t cell=GridOn()&&reCell?uint32_t(std::clamp(reCell->m_intValue,4,32)):0u;
    const uint32_t slices=reSlices?uint32_t(std::clamp(reSlices->m_intValue,64,192)):192u;
    if(wxlvk::native::present::BackBufferInfo(format,extent)) effect.Resize(extent.width,extent.height,scale,cell,slices);
}
// PAGES1 (Claude 2026-12-01): the relief for the far shadow pages, rebuilt when the loaded terrain changes (looked at
// every 30 frames). Tiles: 8 floats (origin x, y, cells + 1, first height; row step x, y, column step x, y). Loaded
// chunks: their 9 x 9 outer vertices. Elsewhere up to 5000 yd: the WDL's 17 x 17 outer heights (an area whose ADT
// has a loaded chunk is skipped).
uint32_t terrainTick=0;
std::vector<float> terrainTiles,terrainHeights;
void UpdateTerrain() {
    if(++terrainTick%30!=1) return;
    const C3Vector cam=DayNight::g_dnInfo.m_cameraPos;
    constexpr float kOrigin=17066.666f,kAdt=533.33331f,kRadius=5000.0f;
    const int32_t cx=int32_t(std::floor((kOrigin-cam.x)/kAdt)),cy=int32_t(std::floor((kOrigin-cam.y)/kAdt));
    uint64_t sig=1469598103934665603ull;auto mix=[&](uint64_t v){sig=(sig^v)*1099511628211ull;};
    static bool loaded[4096];std::memset(loaded,0,sizeof loaded);
    uint32_t chunks=0;
    for(CMapChunk* chunk=CMap::s_mapChunkList.Head();chunk;chunk=CMap::s_mapChunkList.Next(chunk)) {
        if(!chunk->m_height) continue;
        const int32_t ax=int32_t(std::floor((kOrigin-chunk->m_topLeftCoords.x+1.0f)/kAdt)),ay=int32_t(std::floor((kOrigin-chunk->m_topLeftCoords.y+1.0f)/kAdt));
        if(ax>=0&&ax<64&&ay>=0&&ay<64) loaded[ax*64+ay]=true;
        mix(uint64_t(uintptr_t(chunk)));++chunks;
    }
    mix(chunks);
    for(int32_t ax=std::max(cx-10,0);ax<=std::min(cx+10,63);++ax) for(int32_t ay=std::max(cy-10,0);ay<=std::min(cy+10,63);++ay) {
        const CMapAreaLow* area=CMap::s_lowDetail.m_areas[ax*64+ay];
        if(area&&area->m_heights&&!loaded[ax*64+ay]) mix(uint64_t(ax*64+ay)+(1ull<<40));
    }
    static uint64_t lastSig=0;if(sig==lastSig) return;lastSig=sig;
    terrainTiles.clear();terrainHeights.clear();
    auto tile=[&](float ox,float oy,uint32_t n,float rx,float ry,float kx,float ky) {
        const float first=float(terrainHeights.size());
        terrainTiles.insert(terrainTiles.end(),{ox,oy,float(n),first,rx,ry,kx,ky});
    };
    const C3Vector* v=CMapChunk::vertexList;
    for(CMapChunk* chunk=CMap::s_mapChunkList.Head();chunk;chunk=CMap::s_mapChunkList.Next(chunk)) {
        if(!chunk->m_height) continue;
        const C3Vector& t=chunk->m_topLeftCoords;
        tile(v[0].x+t.x,v[0].y+t.y,9,v[17].x-v[0].x,v[17].y-v[0].y,v[1].x-v[0].x,v[1].y-v[0].y);
        for(int r=0;r<9;++r) for(int c=0;c<9;++c) terrainHeights.push_back(chunk->m_height[r*17+c]+t.z);
    }
    for(int32_t ax=std::max(cx-10,0);ax<=std::min(cx+10,63);++ax) for(int32_t ay=std::max(cy-10,0);ay<=std::min(cy+10,63);++ay) {
        const CMapAreaLow* area=CMap::s_lowDetail.m_areas[ax*64+ay];
        if(!area||!area->m_heights||loaded[ax*64+ay]) continue;
        const float mx=area->m_topLeft.x-kAdt*.5f-cam.x,my=area->m_topLeft.y-kAdt*.5f-cam.y;
        if(mx*mx+my*my>kRadius*kRadius) continue;
        tile(area->m_topLeft.x,area->m_topLeft.y,17,-33.333332f,0,0,-33.333332f);
        for(int i=0;i<17*17;++i) terrainHeights.push_back(float(area->m_heights[i]));
    }
    effect.SetTerrain(terrainTiles.data(),uint32_t(terrainTiles.size()/8),terrainHeights.data(),uint32_t(terrainHeights.size()),sig);
}
void ReachBoundary() {
    const bool reference=stage&&BuildLive();
    // PAGES1: the far shadow pages (For Ever exact, grid)
    {const bool pages=reference&&GridOn()&&rePages&&rePages->m_intValue!=0;
     effect.SetPages(pages,rePagesPerFrame?uint32_t(std::clamp(rePagesPerFrame->m_intValue,1,8)):4u);
     if(pages) UpdateTerrain();}
    gridFrame=reference&&GridOn(); // BANC3: known before Lumenveil's point 5 stage (order 90) asks
    if(!reference&&!LumenNeedsBeforeSpells())return;
    sawRecord=false;
    // Appended private Point index 4 corresponds to public point 5; see INTEGRATION.md.
    wxlvk::stages::chain::Run(static_cast<wxlvk::stages::Point>(4));
    wanted=false; // never request this effect from a different engine boundary
    if(reference&&!sawRecord) Info("Vulkan fog skipped: exact boundary/backbuffer/depth unavailable");
}
void BeginWorld() {if(!IsVulkan()) HD::FogBeginWorld();}
void EndWorld() {if(IsVulkan()) ReachBoundary();else HD::FogEndWorld();}
void FinishWorld() {if(!IsVulkan()) HD::FogFinishWorld();}
void Record(const WXL_VkStageContext& ctx) {
    currentMaps=Maps(ctx.serial);
    if(currentMaps.serial==ctx.serial) std::memcpy(&current.r[24],&CShadowCache::s_shadowMatrices[3].x,9*sizeof(Row));
    if(!effect.Record(ctx,current,currentMaps,&currentBanks,&currentLamps)) {Info(effect.Error());return;}
    if(GridOn()) Info(currentMaps.csm?"Vulkan fog: For Ever grid (GRILLE1), 4 cascades":currentMaps.serial?"Vulkan fog: For Ever grid (GRILLE1), 3 bands":"Vulkan fog: For Ever grid (GRILLE1), no shadow maps"); // GRILLE1
    else if(current.flags[1]) Info(currentMaps.serial?"Vulkan fog: For Ever 3 layers / 64 slices, shadow maps":"Vulkan fog: For Ever 3 layers / 64 slices, no shadow maps (sun height retained)");
    else Info(currentMaps.serial?"Vulkan fog: 3 layers / 32 steps, shadow maps":"Vulkan fog: 3 layers / 32 steps, no shadow maps (sun height retained)");
}
bool CurrentScatter(uint64_t serial,VkImageView& view,VkExtent2D& extent){return effect.CurrentScatter(serial,view,extent);}
void PublishBanks(const BankInputs& banks) {currentBanks=banks;} // BANC3
bool GridBanks() {return stage&&gridFrame;} // BANC3
void PublishLamps(const LampInputs& lamps) {currentLamps.serial=lamps.serial;currentLamps.count=std::min(lamps.count,LampInputs::kMax);
    std::memcpy(currentLamps.world.data(),lamps.world.data(),size_t(currentLamps.count)*8*sizeof(float));} // LAMPES1
bool GridLampsReplaceHalos() {return stage&&gridFrame&&reLamps&&reLamps->m_intValue==2;} // LAMPES1
// Claude 2026-11-02 kit R1 lot L1: read-only views for the Lumen snapshot (same functions BuildLive uses).
float ForeverFogHere(HD::ForeverFog& fog){fog={};return CurrentForeverFog(fog);}
float ForeverFogHereAt(HD::ForeverFog& fog,float time){fog={};return CurrentForeverFogAt(fog,time,0.0f);} // Claude 2026-11-13 lot LV10: clear weather
bool ReferenceRequested(){return On();}
float SunGlareFade(){return ForEverExact()&&stage?sunFade:1.0f;} // SOLEIL1: 1 in Ma version
void SetSubpixelOffset(float x,float y) {extraX=x;extraY=y;}
bool Shutdown() {
    if(!api && !stage) return true;
    wanted=false;if(stage) {api->UnregisterStage(stage);stage=nullptr;}
    if(effect.LastUsed()>wxlvk::native::present::Completed()) {
        if(wxlvk::native::present::FrameOpen() && !wxlvk::native::present::FlushAndWait()) return false;
        if(!wxlvk::native::present::WaitSerial(effect.LastUsed())) return false;
    }
    bool okay=effect.Shutdown(wxlvk::native::present::Completed());if(okay) {api=nullptr;Info("off");}return okay;
}

#endif
}
