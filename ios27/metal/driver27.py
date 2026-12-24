"""our changes to upstream's native driver (mali-metal, native-metal) and to Mesa's Bifrost compiler, on the trees given; done once each"""
import sys
def change(p,pairs,mark):
    s=open(p).read()
    if mark in s: print('has it',p); return
    for a,b in pairs:
        assert s.count(a)==1,(p,s.count(a),a[:80]); s=s.replace(a,b)
    open(p,'w').write(s); print('changed',p)
for t in sys.argv[1:]:
    if 'mesa' in t.rsplit('/',1)[-1] or t.endswith('mesa-26.2.6'):
        change(t+'/src/panfrost/compiler/bifrost/bifrost_compile.c',[('''   unsigned offset = 0;

   assert(bitsize == 8 || bitsize == 16 || bitsize == 32 || bitsize == 64);
   for (unsigned i = 0; i < comps; ++i) {''','''   unsigned offset = 0;

   /* s24 (24 December 2026): a 16-bit pair whose halves lie in different words (.yz, .xw ...): no swizzle reads it, and
    * without assertions the last component's word was read for both. The pair is put together first. */
   if (bitsize == 16 && comps == 2 && (src.swizzle[0] / 2) != (src.swizzle[1] / 2)) {
      const bi_index whole = bi_src_index(&src.src);
      return bi_mkvec_v2i16(b, bi_half(bi_extract(b, whole, src.swizzle[0] / 2), src.swizzle[0] & 1),
                            bi_half(bi_extract(b, whole, src.swizzle[1] / 2), src.swizzle[1] & 1));
   }

   assert(bitsize == 8 || bitsize == 16 || bitsize == 32 || bitsize == 64);
   for (unsigned i = 0; i < comps; ++i) {''')],'s24 (24 December 2026)'); continue
    change(t+'/mali-metal/src/states.c',[('''   struct mmt_sampler_desc packed;
   if (!mmt_sampler_translate(s->min_filter, s->mag_filter,''','''   struct mmt_sampler_desc packed;
   /*
    * s24: Metal's bicubic (2), which this GPU has not, as linear. iconservicesagent only makes such a sampler, and its refusal had
    * sent that program to metal2vulkan, which cannot link the visible functions of iOS 27's icons. cameracaptured's refusals stay:
    * the camera's pipelines work with what is refused there.
    */
   const bool cubic = s->min_filter == 2 || s->mag_filter == 2;
#ifdef __APPLE__
   if (cubic && strcmp(getprogname(), "cameracaptured") == 0)
      return false;
#endif
   const uint32_t min_filter = cubic && s->min_filter == 2 ? 1 : s->min_filter;
   const uint32_t mag_filter = cubic && s->mag_filter == 2 ? 1 : s->mag_filter;
   if (!mmt_sampler_translate(min_filter, mag_filter,''')],'s24: Metal')
    change(t+'/native-metal/src/texture/sampler.c',[('desc->min_filter > 1 || desc->mag_filter > 1','desc->min_filter > 2 || desc->mag_filter > 2')],'desc->min_filter > 2')
    change(t+'/native-metal/src/pipeline/render_pipeline.c',[('''   if (!desc->vertex || !desc->fragment) {
      MO_REFUSE("render_pipeline_new", MM_DRIVER ": not supported: a render pipeline without a vertex and a fragment function");
      return NULL;
   }
''','''   if (!desc->vertex) {
      MO_REFUSE("render_pipeline_new", MM_DRIVER ": not supported: a render pipeline without a vertex function");
      return NULL;
   }
   /*
    * s24: no fragment function (RenderBox's path_edges: a path's windings counted in the stencil): depth and stencil are the fixed
    * unit's, and no colour is written. The driver's own solid function stands in, every colour attachment's mask 0.
    */
   const NmbFunction *const fragment = desc->fragment;
   const struct mm_air_function *const fragment_air = fragment ? fragment->air : NULL;
   if (!fragment && !desc->depth_format && !desc->stencil_format) {
      MO_REFUSE("render_pipeline_new", MM_DRIVER ": not supported: a render pipeline without a fragment function, depth and stencil");
      return NULL;
   }
'''),('.fs = desc->fragment->kind,','.fs = fragment ? fragment->kind : MM_FS_SOLID,'),('.fs_air = desc->fragment->air,','.fs_air = fragment_air,'),
  ('.conv = desc->fragment->conv,','.conv = fragment ? fragment->conv : NULL,'),('{desc->vertex->air, desc->fragment->air}','{desc->vertex->air, fragment_air}'),
  ('''      if (!mm_blend_pack(format, c, &pd.blend[i])) {''','''      struct NmbColorAttachment none = *c;
      if (!fragment) {
         none.blending = 0;
         none.write_mask = 0;
         c = &none;
      }
      if (!mm_blend_pack(format, c, &pd.blend[i])) {''')],'s24: no fragment function')
