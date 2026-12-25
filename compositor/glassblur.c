/*
 * glassblur — what shows through a pane of glass, softened (see glassblur.h).
 *
 * wlroots' scene has no blur, and its renderers take no shaders of ours, so this uses only what each of them has
 * (GLES, Vulkan and pixman alike): drawing a texture larger or smaller. What's under a pane is drawn at half size,
 * halved a few times more, then brought back up with each step averaged over its neighbours. That is a smooth blur, and
 * as everything but the last step is at a quarter of the pixels or fewer, a cheap one. How often it's halved is the
 * blur's depth; a strength between two depths lays the deeper one over the shallower in part.
 *
 * A pane is drawn again only when something under it changed: each has a signature of the nodes behind it.
 *
 * Licence: GPL-3.0-or-later.
 */
#include <drm_fourcc.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>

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

#define GRID 32             /* the blur's grid is fixed to the screen, so it doesn't crawl as a window is dragged */
#define DEPTHS 5            /* halved this often at most: the grid's step becomes a single pixel */
#define ROUND_UP(v, to) (((v) + (to) - 1) / (to) * (to))

struct glass_pane {
	struct wl_list link;
	struct glass_blur *blur;
	struct glass_pane **slot;
	struct wlr_scene_buffer *node;
	struct wl_listener destroy;
	int w, h, top_radius, foot_radius;
	bool placed;                        /* shown, unless the blur is set to none */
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
	int strength;                       /* 0–100 */
	struct wlr_buffer *down[DEPTHS + 1];        /* halved 1 … DEPTHS times */
	struct wlr_buffer *up[2][DEPTHS];           /* on the way back up, for the two depths a strength lies between */
	struct wl_array items;
	bool off;                           /* it can't be drawn here: the glass stays clear */
	unsigned draws;
};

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
	p->placed = true;
	wlr_scene_node_set_enabled(&p->node->node, p->blur->strength > 0);
}

void glass_pane_hide(struct glass_pane *p)
{
	if (!p) return;
	p->placed = false;
	wlr_scene_node_set_enabled(&p->node->node, false);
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

/* a buffer to work in, at least w × h, kept in *slot for the next pane */
static struct wlr_buffer *scratch(struct wlr_buffer **slot, struct glass_blur *b, int w, int h,
	const struct wlr_drm_format *f)
{
	struct wlr_buffer *s = *slot;
	w++;                                        /* the edge resample repeats */
	h++;
	if (s && s->width >= w && s->height >= h) return s;
	w = ROUND_UP(s && s->width > w ? s->width : w, 64);
	h = ROUND_UP(s && s->height > h ? s->height : h, 64);
	if (s) wlr_buffer_drop(s);
	return *slot = wlr_allocator_create_buffer(b->allocator, w, h, f);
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

/* How often the picture is halved for a strength of 1–100: 50 is three times, 100 five. */
static double depth_for(int strength) { return 1 + (DEPTHS - 1) * strength / 100.0; }

struct soft_picture { struct wlr_buffer *buffer; int w, h; float alpha; };

/* The picture halved `depth` times, brought back up to a quarter of the size (half, for the shallowest two). */
static bool soften(struct glass_blur *b, int which, int depth, const int *w, const int *h,
	const struct wlr_drm_format *f, struct soft_picture *out)
{
	struct wlr_buffer *from = b->down[depth];
	int at = depth, stop = depth > 2 ? 2 : 1;
	do {
		int to = at > stop ? at - 1 : at;           /* halved once: only copied, for the repeated edge */
		struct wlr_buffer *up = scratch(&b->up[which][to], b, w[to], h[to], f);
		if (!up || !resample(b, from, w[at], h[at], up, w[to], h[to], to < at)) return false;
		from = up;
		at = to;
	} while (at > stop);
	*out = (struct soft_picture){ from, w[at], h[at], 1 };
	return true;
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

/* The softened picture back at full size, in the pane's shape. */
static bool draw_pane(struct glass_blur *b, struct glass_pane *p, const struct wlr_box *box, const struct wlr_box *area,
	double scale, const struct soft_picture soft[2], struct wlr_buffer *to, int w, int h)
{
	struct wlr_texture *t[2] = { wlr_texture_from_buffer(b->renderer, soft[0].buffer),
		soft[1].buffer ? wlr_texture_from_buffer(b->renderer, soft[1].buffer) : NULL };
	bool have = t[0] && (t[1] || !soft[1].buffer);
	struct wlr_render_pass *pass = have ? wlr_renderer_begin_buffer_pass(b->renderer, to, NULL) : NULL;
	if (!pass) {
		for (int i = 0; i < 2; i++) if (t[i]) wlr_texture_destroy(t[i]);
		return false;
	}
	wlr_render_pass_add_rect(pass, &(struct wlr_render_rect_options){
		.box = { 0, 0, to->width, to->height }, .blend_mode = WLR_RENDER_BLEND_MODE_NONE });
	pixman_region32_t shape;
	outline(&shape, w, h, (int)lround(p->top_radius * scale), (int)lround(p->foot_radius * scale));
	for (int i = 0; i < 2 && t[i]; i++)
		wlr_render_pass_add_texture(pass, &(struct wlr_render_texture_options){
			.texture = t[i], .src_box = { 0, 0, soft[i].w, soft[i].h },
			.dst_box = { (int)lround((area->x - box->x) * scale), (int)lround((area->y - box->y) * scale),
				(int)lround(area->width * scale), (int)lround(area->height * scale) },
			.alpha = i ? &soft[i].alpha : NULL, .clip = &shape,
			.blend_mode = i ? WLR_RENDER_BLEND_MODE_PREMULTIPLIED : WLR_RENDER_BLEND_MODE_NONE,
		});
	bool ok = wlr_render_pass_submit(pass);
	pixman_region32_fini(&shape);
	for (int i = 0; i < 2; i++) if (t[i]) wlr_texture_destroy(t[i]);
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
	int reach = 4 << (int)ceil(depth_for(b->strength));     /* how far outside the pane the blur sees */
	struct wlr_box screens = { x0, y0, x1 - x0, y1 - y0 };
	int ax = box->x - reach - x0, ay = box->y - reach - y0;
	ax = ax > 0 ? ax / GRID * GRID : 0;
	ay = ay > 0 ? ay / GRID * GRID : 0;
	int bx = ROUND_UP(box->x + box->width + reach - x0, GRID), by = ROUND_UP(box->y + box->height + reach - y0, GRID);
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
	sig = mix(sig, (uint64_t)b->strength);
	if (p->shown && sig == p->signature) return true;

	/* the picture halved as often as the deepest of the two depths asks */
	double depth = depth_for(b->strength);
	int shallow = (int)depth, deep = (int)ceil(depth);
	int w[DEPTHS + 1], h[DEPTHS + 1];
	w[0] = area.width;
	h[0] = area.height;
	for (int i = 1; i <= deep; i++) {
		w[i] = (w[i - 1] + 1) / 2;
		h[i] = (h[i - 1] + 1) / 2;
		struct wlr_buffer *to = scratch(&b->down[i], b, w[i], h[i], &format);
		if (!to) return false;
		if (i == 1 ? !draw_behind(b, items, from, at, &area, to, w[1], h[1])
			: !resample(b, b->down[i - 1], w[i - 1], h[i - 1], to, w[i], h[i], false)) return false;
	}
	struct soft_picture soft[2] = {0};
	if (!soften(b, 0, shallow, w, h, &format, &soft[0])) return false;
	if (deep > shallow && !soften(b, 1, deep, w, h, &format, &soft[1])) return false;
	soft[1].alpha = (float)(depth - shallow);

	/* a little larger than the pane, so a window being resized doesn't need new ones at every step */
	int pw = (int)ceil(p->w * o->scale), ph = (int)ceil(p->h * o->scale);
	int cw = ROUND_UP(pw, 64), ch = ROUND_UP(ph, 64);
	if (!p->chain || p->chain->width != cw || p->chain->height != ch) {
		wlr_swapchain_destroy(p->chain);
		p->chain = wlr_swapchain_create(b->allocator, cw, ch, &format);
	}
	struct wlr_buffer *to = p->chain ? wlr_swapchain_acquire(p->chain) : NULL;
	if (!to) return false;
	if (!draw_pane(b, p, box, &area, o->scale, soft, to, pw, ph)) { wlr_buffer_unlock(to); return false; }
	wlr_scene_buffer_set_buffer(p->node, to);
	wlr_scene_buffer_set_source_box(p->node, &(struct wlr_fbox){ 0, 0, pw, ph });
	if (p->shown) wlr_buffer_unlock(p->shown);
	p->shown = to;
	p->signature = sig;
	p->drawn++;
	b->draws++;
	return true;
}

void glass_blur_update(struct glass_blur *b)
{
	if (!b || b->off || b->strength == 0 || wl_list_empty(&b->panes)) return;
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

void glass_blur_set_strength(struct glass_blur *b, int percent)
{
	if (!b) return;
	percent = percent < 0 ? 0 : percent > 100 ? 100 : percent;
	if (percent == b->strength) return;
	b->strength = percent;
	struct glass_pane *p;
	wl_list_for_each(p, &b->panes, link) wlr_scene_node_set_enabled(&p->node->node, p->placed && percent > 0);
	struct wlr_output_layout_output *lo;
	wl_list_for_each(lo, &b->layout->outputs, link) wlr_output_schedule_frame(lo->output);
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
	b->strength = GLASS_BLUR_DEFAULT;
	wl_list_init(&b->panes);
	wl_array_init(&b->items);
	return b;
}

void glass_blur_destroy(struct glass_blur *b)
{
	if (!b) return;
	struct glass_pane *p, *next;
	wl_list_for_each_safe(p, next, &b->panes, link) wlr_scene_node_destroy(&p->node->node);
	for (int i = 0; i <= DEPTHS; i++) if (b->down[i]) wlr_buffer_drop(b->down[i]);
	for (int i = 0; i < 2 * DEPTHS; i++) if (b->up[i / DEPTHS][i % DEPTHS]) wlr_buffer_drop(b->up[i / DEPTHS][i % DEPTHS]);
	wl_array_release(&b->items);
	free(b);
}
