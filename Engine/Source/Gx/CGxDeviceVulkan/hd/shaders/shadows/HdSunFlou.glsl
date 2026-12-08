// Claude OMBRE1, 24 nov 2026: one line of the shadow blur (HdSunBlur.comp), red and green only (blue repeats green). A window of five
// equal texels is its own average (the pixel's own weight is 1, so the total is never 0, and the 8-bit result is that value): nothing
// else is read there.
// Claude DEBRUIT1, 29 nov 2026 (hdSunDebruit, bit 4 de pc.flags.z dans les passes de flou) : la penombre du PCSS tourne ses lectures
// d'un angle different a chaque pixel (bruit fixe, d'un pixel, de deux en demi-resolution). Le flou d'origine (5 pixels, sigma d'un
// pixel d'ecran) le laissait en grain, tres visible dans l'ombre douce d'un petit objet (le personnage). Le soleil (vert) est maintenant
// lisse sur 9 pixels (sigma 2 pixels), avec le meme test de profondeur, qui suit la pente de la surface (le sol vu de biais garde ses
// voisins, un bord d'objet reste un bord). Le rayon de contact (rouge) garde le flou d'origine (ses petites ombres restent fines).
// Une ligne de 9 valeurs egales reste telle quelle (ombre pleine ou soleil plein : rien ne change).
vec2 flou(ivec2 px,ivec2 axis,ivec2 last,float z,float la){
 vec2 s0=texelFetch(contactSource,clamp(px-2*axis,ivec2(0),last),0).rg,s1=texelFetch(contactSource,clamp(px-axis,ivec2(0),last),0).rg,
  s2=texelFetch(contactSource,px,0).rg,s3=texelFetch(contactSource,clamp(px+axis,ivec2(0),last),0).rg,s4=texelFetch(contactSource,clamp(px+2*axis,ivec2(0),last),0).rg;
 if((pc.flags.z&4u)!=0u){
  vec2 sm4=texelFetch(contactSource,clamp(px-4*axis,ivec2(0),last),0).rg,sm3=texelFetch(contactSource,clamp(px-3*axis,ivec2(0),last),0).rg,
   sp3=texelFetch(contactSource,clamp(px+3*axis,ivec2(0),last),0).rg,sp4=texelFetch(contactSource,clamp(px+4*axis,ivec2(0),last),0).rg;
  if(s0==s2&&s1==s2&&s3==s2&&s4==s2&&sm4==s2&&sm3==s2&&sp3==s2&&sp4==s2)return s2;
  float sigma=c.extra.y>.5?max(c.extra.x*c.extra.x,.0625):1.0,range=max(.015,z*.002);
  float zl=linearDepth(clamp(px-axis,ivec2(0),last)),zr=linearDepth(clamp(px+axis,ivec2(0),last));
  float slope=min(min(abs(zr-z),abs(z-zl)),z*.08);
  float tr=0,tg=0;vec2 value=vec2(0);
#define DEBRUIT(i,s) {ivec2 tap=clamp(px+axis*(i),ivec2(0),last);float d=linearDepth(tap);bool ok=!((z==0)!=(d==0)||la*texelFetch(lowEndpoint,tap,0).a<0); \
  float wg=ok?exp(-float((i)*(i))*.125)*exp(-max(abs(z-d)-abs(float(i))*slope,0.0)/range):0.0; \
  float wr=ok&&abs(i)<=2?exp(-float((i)*(i))*.5/sigma)*exp(-abs(z-d)/range):0.0; \
  value+=vec2((s).x*wr,(s).y*wg);tr+=wr;tg+=wg;}
  DEBRUIT(-4,sm4) DEBRUIT(-3,sm3) DEBRUIT(-2,s0) DEBRUIT(-1,s1) DEBRUIT(0,s2) DEBRUIT(1,s3) DEBRUIT(2,s4) DEBRUIT(3,sp3) DEBRUIT(4,sp4)
#undef DEBRUIT
  return vec2(tr>0?value.x/tr:1.0,tg>0?value.y/tg:1.0);
 }
 if(s0==s2&&s1==s2&&s3==s2&&s4==s2)return s2;
 float sigma=c.extra.y>.5?max(c.extra.x*c.extra.x,.0625):1.0,range=max(.015,z*.002),total=0;vec2 value=vec2(0);
#define FLOU(i,s) {ivec2 tap=clamp(px+axis*(i),ivec2(0),last);float d=linearDepth(tap);float w=exp(-float((i)*(i))*.5/sigma)*exp(-abs(z-d)/range);\
 if((z==0)!=(d==0)||la*texelFetch(lowEndpoint,tap,0).a<0)w=0;value+=s*w;total+=w;}
 FLOU(-2,s0) FLOU(-1,s1) FLOU(0,s2) FLOU(1,s3) FLOU(2,s4)
 return total>0?value/total:vec2(1);
}
