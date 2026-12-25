/*
 * glassblur — what shows through a pane of glass, softened (see glassblur.h).
 *
 * wlroots' scene has no blur, and its renderers take no shaders of ours, so this uses only what each of them has
 * (GLES, Vulkan and pixman alike): drawing a texture larger or smaller. What's under a pane is drawn at half size,
 * halved twice more, then brought back up with each step averaged over its neighbours. That is a smooth, small blur,
 * and as everything but the last step is at a quarter of the pixels or fewer, a cheap one.
 *
 * A pane is drawn again only when something under it changed: each has a signature of the nodes behind it.
 *
 * Licence: GPL-3.0-or-later.
 */
#include <drm_fourcc.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>

#include <wlr/interfaces/wlr_buffer.h>
#include <wlr/render/allocator.h>
#include <wlr/render/drm_format_set.h>
#include <wlr/render/pass.h>
#include <wlr/render/swapchain.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/render/wlr_texture.h>
#include <wlr/types/wlr_buffer.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_output.h>
#include <wlr/util/log.h>
#include <wlr/util/transform.h>

#include "glassblur.h"

#define REACH 32            /* how far outside a pane its blur looks (layout pixels) */
#define GRID 16             /* the blur's grid is fixed to the screen, so it doesn't crawl as a window is dragged */
#define GRAIN_SIZE 256      /* the grain's tile */
#define GRAIN 0.05          /* its strongest speck; the tint over the pane leaves 12–40% of it, and more at 30% opacity */
#define ROUND_UP(v, to) (((v) + (to) - 1) / (to) * (to))

enum { HALF, QUARTER, EIGHTH, SOFT, N_SCRATCH };      /* SOFT: a quarter too, on the way back up */

struct glass_pane {
	struct wl_list link;
	struct glass_blur *blur;
	struct glass_pane **slot;
	struct wlr_scene_buffer *node;
	struct wl_listener destroy;
	int w, h, top_radius, foot_radius;
	struct wlr_swapchain *chain;
	struct wlr_buffer *shown;           /* locked: the panes above this one draw it too */
	uint64_t signature;
	unsigned drawn;
};

/* a visible node of the scene, bottom first */
struct item {
	struct wlr_scene_node *node;
	struct wlr_box box;                 /* layout coordinates */
	struct glass_pane *pane;
};

struct glass_blur {
	struct wlr_scene *scene;
	struct wlr_output_layout *layout;
	struct wlr_renderer *renderer;
	struct wlr_allocator *allocator;
	struct wl_list panes;
	struct wlr_buffer *scratch[N_SCRATCH];
	struct wlr_texture *grain;
	struct wl_array items;
	bool off;                           /* it can't be drawn here: the glass stays clear */
	unsigned draws;
};

/* ───────────── the grain ───────────── */

struct grain_buffer {
	struct wlr_buffer base;
	uint32_t px[GRAIN_SIZE * GRAIN_SIZE];
};

static void grain_destroy(struct wlr_buffer *b)
{
	struct grain_buffer *g = wl_container_of(b, g, base);
	free(g);
}

static bool grain_begin(struct wlr_buffer *b, uint32_t flags, void **data, uint32_t *format, size_t *stride)
{
	struct grain_buffer *g = wl_container_of(b, g, base);
	if (flags & WLR_BUFFER_DATA_PTR_ACCESS_WRITE) return false;
	*data = g->px;
	*format = DRM_FORMAT_ARGB8888;
	*stride = GRAIN_SIZE * 4;
	return true;
}

static void grain_end(struct wlr_buffer *b) { (void)b; }

static const struct wlr_buffer_impl grain_impl = {
	.destroy = grain_destroy,
	.begin_data_ptr_access = grain_begin,
	.end_data_ptr_access = grain_end,
};

/* Light and dark specks, the same every time, joining at the tile's edges. */
static struct wlr_texture *grain_create(struct wlr_renderer *renderer)
{
	enum { N = GRAIN_SIZE };
	struct grain_buffer *g = calloc(1, sizeof *g);
	float *noise = malloc(N * N * sizeof *noise);
	if (!g || !noise) { free(g); free(noise); return NULL; }
	uint32_t seed = 0x9E3779B9;
	for (int i = 0; i < N * N; i++) {
		seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5;
		noise[i] = (float)(seed >> 8) / (float)(1 << 23) - 1.0f;             /* -1 … 1 */
	}
	for (int y = 0; y < N; y++) for (int x = 0; x < N; x++) {
		/* a speck and a little of its neighbours: ground glass rather than a television's snow */
		#define AT(dx, dy) noise[((y + (dy) + N) % N) * N + (x + (dx) + N) % N]
		float v = 0.6f * AT(0, 0) + 0.2f * (AT(1, 0) + AT(-1, 0) + AT(0, 1) + AT(0, -1));
		#undef AT
		uint32_t a = (uint32_t)(fminf(fabsf(v), 1.0f) * GRAIN * 255.0 + 0.5);
		g->px[y * N + x] = v > 0 ? a << 24 | a << 16 | a << 8 | a : a << 24;  /* premultiplied white, or black */
	}
	free(noise);
	wlr_buffer_init(&g->base, &grain_impl, N, N);
	struct wlr_texture *t = wlr_texture_from_buffer(renderer, &g->base);
	wlr_buffer_drop(&g->base);
	return t;
}

/* ───────────── panes ───────────── */

static bool no_input(struct wlr_scene_buffer *b, double *sx, double *sy)
{
	(void)b; (void)sx; (void)sy;
	return false;
}

static void pane_destroyed(struct wl_listener *l, void *data)
{
	(void)data;
	struct glass_pane *p = wl_container_of(l, p, destroy);
	wl_list_remove(&p->destroy.link);
	wl_list_remove(&p->link);
	if (p->shown) wlr_buffer_unlock(p->shown);
	wlr_swapchain_destroy(p->chain);
	*p->slot = NULL;
	free(p);
}

void glass_pane_create(struct glass_blur *b, struct wlr_scene_tree *parent, struct glass_pane **slot)
{
	*slot = NULL;
	if (!b || b->off) return;
	struct glass_pane *p = calloc(1, sizeof *p);
	if (!p) return;
	p->node = wlr_scene_buffer_create(parent, NULL);
	if (!p->node) { free(p); return; }
	p->blur = b;
	p->slot = slot;
	p->node->point_accepts_input = no_input;     /* clicks are the surface's over it */
	wlr_scene_node_set_enabled(&p->node->node, false);
	wlr_scene_node_lower_to_bottom(&p->node->node);
	p->destroy.notify = pane_destroyed;
	wl_signal_add(&p->node->node.events.destroy, &p->destroy);
	wl_list_insert(&b->panes, &p->link);
	*slot = p;
}

void glass_pane_place(struct glass_pane *p, const struct wlr_box *box, int top_radius, int foot_radius)
{
	if (!p) return;
	if (box->width < 1 || box->height < 1) { glass_pane_hide(p); return; }
	p->w = box->width;
	p->h = box->height;
	p->top_radius = top_radius;
	p->foot_radius = foot_radius;
	wlr_scene_buffer_set_dest_size(p->node, p->w, p->h);
	wlr_scene_node_set_position(&p->node->node, box->x, box->y);
	wlr_scene_node_set_enabled(&p->node->node, true);
}

void glass_pane_hide(struct glass_pane *p)
{
	if (p) wlr_scene_node_set_enabled(&p->node->node, false);
}

struct wlr_scene_node *glass_pane_node(struct glass_pane *p) { return p ? &p->node->node : NULL; }

/* ───────────── what's on the screen ───────────── */

static struct glass_pane *pane_of(struct glass_blur *b, struct wlr_scene_node *node)
{
	struct glass_pane *p;
	wl_list_for_each(p, &b->panes, link) if (&p->node->node == node) return p;
	return NULL;
}

static void collect(struct glass_blur *b, struct wlr_scene_node *node, int x, int y)
{
	if (!node->enabled) return;
	x += node->x;
	y += node->y;
	if (node->type == WLR_SCENE_NODE_TREE) {
		struct wlr_scene_node *child;
		wl_list_for_each(child, &wlr_scene_tree_from_node(node)->children, link) collect(b, child, x, y);
		return;
	}
	struct item it = { .node = node, .box = { x, y, 0, 0 } };
	if (node->type == WLR_SCENE_NODE_RECT) {
		struct wlr_scene_rect *r = wlr_scene_rect_from_node(node);
		it.box.width = r->width;
		it.box.height = r->height;
	} else {
		struct wlr_scene_buffer *sb = wlr_scene_buffer_from_node(node);
		it.pane = pane_of(b, node);
		if (!it.pane && !sb->buffer) return;
		it.box.width = sb->dst_width;
		it.box.height = sb->dst_height;
		if (sb->dst_width <= 0 || sb->dst_height <= 0) {
			bool turned = sb->transform & WL_OUTPUT_TRANSFORM_90;
			it.box.width = turned ? sb->buffer->height : sb->buffer->width;
			it.box.height = turned ? sb->buffer->width : sb->buffer->height;
		}
	}
	if (wlr_box_empty(&it.box)) return;
	struct item *slot = wl_array_add(&b->items, sizeof it);
	if (slot) *slot = it;
}

/* whether nothing under this item shows inside `box` */
static bool covers(const struct item *it, const struct wlr_box *box)
{
	if (it->pane || !wlr_box_contains_box(&it->box, box)) return false;
	if (it->node->type == WLR_SCENE_NODE_RECT) return wlr_scene_rect_from_node(it->node)->color[3] >= 1;
	struct wlr_scene_buffer *sb = wlr_scene_buffer_from_node(it->node);
	int x = box->x - it->box.x, y = box->y - it->box.y;
	return sb->opacity >= 1 && pixman_region32_contains_rectangle(&sb->opaque_region,
		&(pixman_box32_t){ x, y, x + box->width, y + box->height }) == PIXMAN_REGION_IN;
}

static uint64_t mix(uint64_t h, uint64_t v) { return (h ^ v) * 0x100000001B3ULL; }

static uint64_t mix_float(uint64_t h, float f) { return mix(h, (uint64_t)llrintf(f * 65535)); }

static uint64_t item_signature(uint64_t h, const struct item *it)
{
	h = mix(h, (uintptr_t)it->node);
	h = mix(h, (uint64_t)(uint32_t)it->box.x << 32 | (uint32_t)it->box.y);
	h = mix(h, (uint64_t)(uint32_t)it->box.width << 32 | (uint32_t)it->box.height);
	if (it->node->type == WLR_SCENE_NODE_RECT) {
		for (int i = 0; i < 4; i++) h = mix_float(h, wlr_scene_rect_from_node(it->node)->color[i]);
		return h;
	}
	struct wlr_scene_buffer *sb = wlr_scene_buffer_from_node(it->node);
	h = mix_float(h, sb->opacity);
	if (it->pane) return mix(h, it->pane->drawn);
	h = mix(h, (uintptr_t)sb->buffer);
	h = mix_float(mix_float(h, (float)sb->src_box.x), (float)sb->src_box.y);
	/* a program can draw again into the same buffer: its surface counts its commits */
	struct wlr_scene_surface *ss = wlr_scene_surface_try_from_buffer(sb);
	return ss ? mix(h, ss->surface->current.seq) : h;
}

/* ───────────── drawing ───────────── */

/* A see-through picture's format, laid out in a way the screens' own buffers show the renderer can draw into. */
static bool pane_format(struct wlr_output *o, struct wlr_drm_format *f)
{
	if (!o->swapchain) return false;            /* before the screen's first frame */
	*f = o->swapchain->format;                  /* borrowed: only copied from */
	f->format = DRM_FORMAT_ARGB8888;
	return true;
}

static struct wlr_buffer *scratch(struct glass_blur *b, int which, int w, int h, const struct wlr_drm_format *f)
{
	struct wlr_buffer *s = b->scratch[which];
	w++;                                        /* the edge resample repeats */
	h++;
	if (s && s->width >= w && s->height >= h) return s;
	w = ROUND_UP(s && s->width > w ? s->width : w, 64);
	h = ROUND_UP(s && s->height > h ? s->height : h, 64);
	if (s) wlr_buffer_drop(s);
	return b->scratch[which] = wlr_allocator_create_buffer(b->allocator, w, h, f);
}

/* `from`'s top left fw × fh drawn over `to`'s tw × th; `soft` averages it with itself a pixel off each way.
 * Its right and bottom edges are repeated a pixel further: enlarging it looks that far, where an earlier pane's
 * picture would be otherwise. */
static bool resample(struct glass_blur *b, struct wlr_buffer *from, int fw, int fh, struct wlr_buffer *to, int tw, int th,
	bool soft)
{
	struct wlr_texture *t = wlr_texture_from_buffer(b->renderer, from);
	struct wlr_render_pass *pass = t ? wlr_renderer_begin_buffer_pass(b->renderer, to, NULL) : NULL;
	if (!pass) { if (t) wlr_texture_destroy(t); return false; }
	for (int i = 3; i > 0; i--)
		wlr_render_pass_add_texture(pass, &(struct wlr_render_texture_options){
			.texture = t, .src_box = { 0, 0, fw, fh }, .dst_box = { i & 1, i >> 1, tw, th },
			.blend_mode = WLR_RENDER_BLEND_MODE_NONE,
		});
	static const int off[5][2] = { { 0, 0 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } };
	for (int i = 0; i < (soft ? 5 : 1); i++) {
		float a = 1.0f / (float)(i + 1);
		wlr_render_pass_add_texture(pass, &(struct wlr_render_texture_options){
			.texture = t, .src_box = { 0, 0, fw, fh }, .dst_box = { off[i][0], off[i][1], tw, th },
			.alpha = i ? &a : NULL,
			.blend_mode = i ? WLR_RENDER_BLEND_MODE_PREMULTIPLIED : WLR_RENDER_BLEND_MODE_NONE,
		});
	}
	bool ok = wlr_render_pass_submit(pass);
	wlr_texture_destroy(t);
	return ok;
}

/* The scene's items under the pane, at half size: `area` of the screen into `to`. */
static bool draw_behind(struct glass_blur *b, const struct item *items, size_t from, size_t n, const struct wlr_box *area,
	struct wlr_buffer *to, int w, int h)
{
	struct wl_array own;                        /* textures made here; they outlive the pass */
	wl_array_init(&own);
	struct wlr_render_pass *pass = wlr_renderer_begin_buffer_pass(b->renderer, to, NULL);
	if (!pass) return false;
	wlr_render_pass_add_rect(pass, &(struct wlr_render_rect_options){
		.box = { 0, 0, w, h }, .color = { 0, 0, 0, 1 }, .blend_mode = WLR_RENDER_BLEND_MODE_NONE });
	for (size_t i = from; i < n; i++) {
		const struct item *it = &items[i];
		struct wlr_box hit;
		if (!wlr_box_intersection(&hit, &it->box, area)) continue;
		int x0 = (int)lround((it->box.x - area->x) / 2.0), y0 = (int)lround((it->box.y - area->y) / 2.0);
		int x1 = (int)lround((it->box.x + it->box.width - area->x) / 2.0);
		int y1 = (int)lround((it->box.y + it->box.height - area->y) / 2.0);
		struct wlr_box dst = { x0, y0, x1 > x0 ? x1 - x0 : 1, y1 > y0 ? y1 - y0 : 1 };
		if (it->node->type == WLR_SCENE_NODE_RECT) {
			const float *c = wlr_scene_rect_from_node(it->node)->color;      /* premultiplied, as the scene has it */
			wlr_render_pass_add_rect(pass, &(struct wlr_render_rect_options){
				.box = dst, .color = { c[0], c[1], c[2], c[3] } });
			continue;
		}
		struct wlr_scene_buffer *sb = wlr_scene_buffer_from_node(it->node);
		if (!sb->buffer) continue;                                           /* a pane that hasn't been drawn */
		struct wlr_client_buffer *cb = wlr_client_buffer_get(sb->buffer);
		struct wlr_texture *t = cb ? cb->texture : NULL;
		if (!t && !cb && (t = wlr_texture_from_buffer(b->renderer, sb->buffer))) {
			struct wlr_texture **keep = wl_array_add(&own, sizeof *keep);
			if (!keep) { wlr_texture_destroy(t); continue; }
			*keep = t;
		}
		if (!t) continue;
		wlr_render_pass_add_texture(pass, &(struct wlr_render_texture_options){
			.texture = t, .src_box = sb->src_box, .dst_box = dst, .alpha = &sb->opacity,
			.transform = wlr_output_transform_invert(sb->transform), .transfer_function = sb->transfer_function,
			.color_encoding = sb->color_encoding, .color_range = sb->color_range,
		});
	}
	bool ok = wlr_render_pass_submit(pass);
	struct wlr_texture **t;
	wl_array_for_each(t, &own) wlr_texture_destroy(*t);
	wl_array_release(&own);
	return ok;
}

/* The pane's outline, w × h with rounded corners. The edge isn't smoothed: the glass's dark outline lies over it. */
static void outline(pixman_region32_t *r, int w, int h, int top, int foot)
{
	int most = (w < h ? w : h) / 2;
	top = top > most ? most : top;
	foot = foot > most ? most : foot;
	pixman_region32_init_rect(r, 0, top, (unsigned)w, (unsigned)(h - top - foot));
	for (int side = 0; side < 2; side++) {
		int rad = side ? foot : top;
		for (int i = 0; i < rad; i++) {
			double dy = rad - i - 0.5;
			int in = (int)ceil(rad - sqrt((double)rad * rad - dy * dy));
			if (w - 2 * in > 0)
				pixman_region32_union_rect(r, r, in, side ? h - 1 - i : i, (unsigned)(w - 2 * in), 1);
		}
	}
}

/* The softened picture back at full size, with the grain, in the pane's shape. */
static bool draw_pane(struct glass_blur *b, struct glass_pane *p, const struct wlr_box *box, const struct wlr_box *area,
	double scale, struct wlr_buffer *soft, int sw, int sh, struct wlr_buffer *to, int w, int h)
{
	struct wlr_texture *t = wlr_texture_from_buffer(b->renderer, soft);
	struct wlr_render_pass *pass = t ? wlr_renderer_begin_buffer_pass(b->renderer, to, NULL) : NULL;
	if (!pass) { if (t) wlr_texture_destroy(t); return false; }
	wlr_render_pass_add_rect(pass, &(struct wlr_render_rect_options){
		.box = { 0, 0, to->width, to->height }, .blend_mode = WLR_RENDER_BLEND_MODE_NONE });
	pixman_region32_t shape;
	outline(&shape, w, h, (int)lround(p->top_radius * scale), (int)lround(p->foot_radius * scale));
	wlr_render_pass_add_texture(pass, &(struct wlr_render_texture_options){
		.texture = t, .src_box = { 0, 0, sw, sh },
		.dst_box = { (int)lround((area->x - box->x) * scale), (int)lround((area->y - box->y) * scale),
			(int)lround(area->width * scale), (int)lround(area->height * scale) },
		.clip = &shape, .blend_mode = WLR_RENDER_BLEND_MODE_NONE,
	});
	/* the grain belongs to the glass: it moves with the pane, not with what's behind it */
	int speck = scale >= 1.5 ? (int)lround(scale) : 1, tile = GRAIN_SIZE * speck;
	for (int y = 0; y < h; y += tile) for (int x = 0; x < w; x += tile)
		wlr_render_pass_add_texture(pass, &(struct wlr_render_texture_options){
			.texture = b->grain, .dst_box = { x, y, tile, tile }, .clip = &shape,
			.filter_mode = WLR_SCALE_FILTER_NEAREST,
		});
	bool ok = wlr_render_pass_submit(pass);
	pixman_region32_fini(&shape);
	wlr_texture_destroy(t);
	return ok;
}

/* The part of the screens the blur of `box` looks at, on the grid. Past a screen's edge there's nothing to see. */
static bool area_for(struct glass_blur *b, const struct wlr_box *box, struct wlr_box *area)
{
	int x0 = 0, y0 = 0, x1 = 0, y1 = 0;
	struct wlr_output_layout_output *lo;
	wl_list_for_each(lo, &b->layout->outputs, link) {
		struct wlr_box o, hit;
		wlr_output_layout_get_box(b->layout, lo->output, &o);
		if (!wlr_box_intersection(&hit, &o, box)) continue;
		bool first = x1 == x0;
		if (first || o.x < x0) x0 = o.x;
		if (first || o.y < y0) y0 = o.y;
		if (first || o.x + o.width > x1) x1 = o.x + o.width;
		if (first || o.y + o.height > y1) y1 = o.y + o.height;
	}
	struct wlr_box screens = { x0, y0, x1 - x0, y1 - y0 };
	int ax = box->x - REACH - x0, ay = box->y - REACH - y0;
	ax = ax > 0 ? ax / GRID * GRID : 0;
	ay = ay > 0 ? ay / GRID * GRID : 0;
	int bx = ROUND_UP(box->x + box->width + REACH - x0, GRID), by = ROUND_UP(box->y + box->height + REACH - y0, GRID);
	return wlr_box_intersection(area, &screens, &(struct wlr_box){ x0 + ax, y0 + ay, bx - ax, by - ay });
}

static bool update_pane(struct glass_blur *b, const struct item *items, size_t at, size_t n)
{
	struct glass_pane *p = items[at].pane;
	const struct wlr_box *box = &items[at].box;
	struct wlr_box area;
	if (!area_for(b, box, &area)) return true;                                   /* off every screen */
	for (size_t i = at + 1; i < n; i++) if (covers(&items[i], box)) return true;     /* under something solid */

	struct wlr_output *o = wlr_output_layout_output_at(b->layout, box->x + box->width / 2.0, box->y + box->height / 2.0);
	if (!o) o = wlr_output_layout_get_center_output(b->layout);
	struct wlr_drm_format format;
	if (!o) return true;
	if (!pane_format(o, &format)) { wlr_output_schedule_frame(o); return true; }

	size_t from = 0;
	uint64_t sig = 0xCBF29CE484222325ULL;
	for (size_t i = at; i-- > 0;) if (covers(&items[i], &area)) { from = i; break; }
	struct wlr_box hit;
	for (size_t i = from; i < at; i++)
		if (wlr_box_intersection(&hit, &items[i].box, &area)) sig = item_signature(sig, &items[i]);
	sig = mix(sig, (uint64_t)(uint32_t)box->x << 32 | (uint32_t)box->y);
	sig = mix(sig, (uint64_t)(uint32_t)p->w << 32 | (uint32_t)p->h);
	sig = mix(sig, (uint64_t)(uint32_t)area.width << 32 | (uint32_t)area.height);
	sig = mix(mix(mix_float(sig, o->scale), (uint64_t)p->top_radius), (uint64_t)p->foot_radius);
	if (p->shown && sig == p->signature) return true;

	int w0 = (area.width + 1) / 2, h0 = (area.height + 1) / 2;
	int w1 = (w0 + 1) / 2, h1 = (h0 + 1) / 2, w2 = (w1 + 1) / 2, h2 = (h1 + 1) / 2;
	struct wlr_buffer *half = scratch(b, HALF, w0, h0, &format), *quarter = scratch(b, QUARTER, w1, h1, &format),
		*eighth = scratch(b, EIGHTH, w2, h2, &format), *soft = scratch(b, SOFT, w1, h1, &format);
	if (!half || !quarter || !eighth || !soft) return false;
	if (!draw_behind(b, items, from, at, &area, half, w0, h0) || !resample(b, half, w0, h0, quarter, w1, h1, false) ||
		!resample(b, quarter, w1, h1, eighth, w2, h2, false) || !resample(b, eighth, w2, h2, soft, w1, h1, true))
		return false;

	/* a little larger than the pane, so a window being resized doesn't need new ones at every step */
	int w = (int)ceil(p->w * o->scale), h = (int)ceil(p->h * o->scale);
	int cw = ROUND_UP(w, 64), ch = ROUND_UP(h, 64);
	if (!p->chain || p->chain->width != cw || p->chain->height != ch) {
		wlr_swapchain_destroy(p->chain);
		p->chain = wlr_swapchain_create(b->allocator, cw, ch, &format);
	}
	struct wlr_buffer *to = p->chain ? wlr_swapchain_acquire(p->chain) : NULL;
	if (!to) return false;
	if (!draw_pane(b, p, box, &area, o->scale, soft, w1, h1, to, w, h)) { wlr_buffer_unlock(to); return false; }
	wlr_scene_buffer_set_buffer(p->node, to);
	wlr_scene_buffer_set_source_box(p->node, &(struct wlr_fbox){ 0, 0, w, h });
	if (p->shown) wlr_buffer_unlock(p->shown);
	p->shown = to;
	p->signature = sig;
	p->drawn++;
	b->draws++;
	return true;
}

void glass_blur_update(struct glass_blur *b)
{
	if (!b || b->off || wl_list_empty(&b->panes)) return;
	b->items.size = 0;
	collect(b, &b->scene->tree.node, 0, 0);
	const struct item *items = b->items.data;
	size_t n = b->items.size / sizeof *items;
	/* bottom first: a pane shows the ones under it */
	for (size_t i = 0; i < n && !b->off; i++) {
		if (!items[i].pane || update_pane(b, items, i, n)) continue;
		wlr_log(WLR_ERROR, "the blur behind glass can't be drawn here: the glass stays clear");
		b->off = true;
	}
	if (b->off) {
		struct glass_pane *p, *next;
		wl_list_for_each_safe(p, next, &b->panes, link) wlr_scene_node_destroy(&p->node->node);
	}
}

unsigned glass_blur_draws(struct glass_blur *b) { return b ? b->draws : 0; }

struct glass_blur *glass_blur_create(struct wlr_scene *scene, struct wlr_output_layout *layout,
	struct wlr_renderer *renderer, struct wlr_allocator *allocator)
{
	struct glass_blur *b = calloc(1, sizeof *b);
	if (!b) return NULL;
	b->scene = scene;
	b->layout = layout;
	b->renderer = renderer;
	b->allocator = allocator;
	wl_list_init(&b->panes);
	wl_array_init(&b->items);
	b->grain = grain_create(renderer);
	if (!b->grain) { free(b); return NULL; }
	return b;
}

void glass_blur_destroy(struct glass_blur *b)
{
	if (!b) return;
	struct glass_pane *p, *next;
	wl_list_for_each_safe(p, next, &b->panes, link) wlr_scene_node_destroy(&p->node->node);
	for (int i = 0; i < N_SCRATCH; i++) if (b->scratch[i]) wlr_buffer_drop(b->scratch[i]);
	wlr_texture_destroy(b->grain);
	wl_array_release(&b->items);
	free(b);
}
