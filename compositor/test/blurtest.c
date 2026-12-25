/*
 * blurtest — the softened background behind glass (glassblur.c), on wlroots' virtual screen: an edge under a pane
 * comes out soft, its corners stay clear, and it's drawn again only when something under it changes.
 * It draws with whichever renderer WLR_RENDERER names (the tests use pixman).
 *   blurtest
 */
#include <drm_fourcc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wlr/backend/headless.h>
#include <wlr/render/allocator.h>
#include <wlr/render/wlr_renderer.h>
#include <wlr/render/wlr_texture.h>
#include <wlr/types/wlr_output.h>
#include <wlr/types/wlr_output_layout.h>
#include <wlr/types/wlr_scene.h>
#include <wlr/util/log.h>

#include "../glassblur.h"

enum { W = 1920, H = 1080, PW = 400, PH = 200, PX = 300, PY = 300 };

static int failed;
static uint8_t px[PW * PH * 4];

static void check(bool ok, const char *what)
{
	printf("%s %s\n", ok ? "ok  " : "FAIL", what);
	if (!ok) failed = 1;
}

static struct wlr_scene_buffer *pane_buffer(struct glass_pane *p)
{
	return wlr_scene_buffer_from_node(glass_pane_node(p));
}

static bool read_pane(struct wlr_renderer *r, struct glass_pane *p)
{
	struct wlr_scene_buffer *sb = pane_buffer(p);
	struct wlr_texture *t = sb->buffer ? wlr_texture_from_buffer(r, sb->buffer) : NULL;
	bool ok = t && wlr_texture_read_pixels(t, &(struct wlr_texture_read_pixels_options){
		.data = px, .format = DRM_FORMAT_ARGB8888, .stride = PW * 4, .src_box = { 0, 0, PW, PH } });
	if (t) wlr_texture_destroy(t);
	return ok;
}

/* the average green of a column, clear of the corners */
static double column(int x)
{
	double sum = 0;
	for (int y = 20; y < PH - 20; y++) sum += px[(y * PW + x) * 4 + 1];
	return sum / (PH - 40);
}

int main(void)
{
	wlr_log_init(WLR_ERROR, NULL);
	struct wl_display *display = wl_display_create();
	struct wlr_backend *backend = wlr_headless_backend_create(wl_display_get_event_loop(display));
	struct wlr_renderer *renderer = backend ? wlr_renderer_autocreate(backend) : NULL;
	struct wlr_allocator *allocator = renderer ? wlr_allocator_autocreate(backend, renderer) : NULL;
	if (!allocator) { fprintf(stderr, "blurtest: no virtual screen\n"); return 1; }
	struct wlr_output_layout *layout = wlr_output_layout_create(display);
	struct wlr_scene *scene = wlr_scene_create();
	struct wlr_scene_output *out[2];
	wlr_backend_start(backend);
	for (int i = 0; i < 2; i++) {
		struct wlr_output *o = wlr_headless_add_output(backend, W, H);
		wlr_output_init_render(o, allocator, renderer);
		struct wlr_output_state st;
		wlr_output_state_init(&st);
		wlr_output_state_set_enabled(&st, true);
		wlr_output_state_set_custom_mode(&st, W, H, 60000);
		wlr_output_commit_state(o, &st);
		wlr_output_state_finish(&st);
		wlr_output_layout_add(layout, o, i * W, 0);
		out[i] = wlr_scene_output_create(scene, o);
		wlr_scene_output_set_position(out[i], i * W, 0);
	}

	/* black to the left of the pane's middle, white to the right, over both screens */
	float black[4] = { 0, 0, 0, 1 }, white[4] = { 1, 1, 1, 1 }, grey[4] = { 0.5f, 0.5f, 0.5f, 1 };
	wlr_scene_rect_create(&scene->tree, 2 * W, H, black);
	struct wlr_scene_rect *light = wlr_scene_rect_create(&scene->tree, 2 * W, H, white);
	wlr_scene_node_set_position(&light->node, PX + PW / 2, 0);
	struct wlr_scene_rect *far = wlr_scene_rect_create(&scene->tree, 50, 50, black);
	wlr_scene_node_set_position(&far->node, 1500, 900);
	struct wlr_scene_tree *window = wlr_scene_tree_create(&scene->tree);

	struct glass_blur *b = glass_blur_create(scene, layout, renderer, allocator);
	struct glass_pane *p = NULL;
	glass_pane_create(b, window, &p);
	if (!p) { check(false, "a pane is made"); return 1; }
	#define FRAME() do { glass_blur_update(b); for (int i = 0; i < 2; i++) wlr_scene_output_commit(out[i], NULL); } while (0)
	FRAME();
	check(glass_blur_draws(b) == 0, "a pane that hasn't been placed isn't drawn");
	glass_pane_place(p, &(struct wlr_box){ PX, PY, PW, PH }, 14, 0);
	FRAME();
	check(glass_blur_draws(b) == 1 && read_pane(renderer, p), "a pane is drawn");

	double left = column(20), before = column(PW / 2 - 6), after = column(PW / 2 + 6), right = column(PW - 20);
	check(left < 24 && right > 231, "far from an edge the background keeps its colour");
	check(before > left + 20 && after < right - 20 && after > before + 10, "an edge behind it is soft");
	bool rises = true;
	for (int x = PW / 2 - 28; x < PW / 2 + 28; x += 4) if (column(x + 4) < column(x) - 4) rises = false;
	check(rises, "and turns evenly from one side to the other");
	int lo = 255, hi = 0;
	for (int y = 20; y < PH - 20; y++) { int v = px[(y * PW + 20) * 4 + 1]; if (v < lo) lo = v; if (v > hi) hi = v; }
	check(hi - lo <= 1, "a plain background stays plain");
	check(px[3] == 0 && px[(PW - 1) * 4 + 3] == 0 && px[14 * 4 + 3] == 255, "its round corners are left clear");
	check(px[((PH - 1) * PW) * 4 + 3] == 255, "and its square ones are filled");

	for (int i = 0; i < 5; i++) FRAME();
	check(glass_blur_draws(b) == 1, "it isn't drawn again while nothing changes");
	wlr_scene_node_set_position(&far->node, 1510, 900);
	FRAME();
	check(glass_blur_draws(b) == 1, "nor when something away from it moves");
	struct wlr_scene_rect *over = wlr_scene_rect_create(&scene->tree, W, H, grey);
	wlr_scene_node_set_position(&light->node, PX + 100, 0);
	FRAME();
	check(glass_blur_draws(b) == 1, "nor under something solid");
	wlr_scene_node_destroy(&over->node);
	FRAME();
	check(glass_blur_draws(b) == 2 && read_pane(renderer, p) && column(PW / 2) > 220, "it is when what's behind it has moved");

	/* a second pane over the first, and one across two screens: each settles after one drawing */
	struct glass_pane *q = NULL, *r = NULL;
	struct wlr_scene_tree *upper = wlr_scene_tree_create(&scene->tree);
	glass_pane_create(b, upper, &q);
	glass_pane_place(q, &(struct wlr_box){ PX + 50, PY + 50, PW, PH }, 0, 0);
	glass_pane_create(b, upper, &r);
	glass_pane_place(r, &(struct wlr_box){ W - 200, 100, PW, PH }, 0, 0);
	for (int i = 0; i < 4; i++) FRAME();
	check(glass_blur_draws(b) == 4, "panes over panes and across screens settle");
	wlr_scene_node_set_position(&light->node, PX + 120, 0);
	FRAME();
	check(glass_blur_draws(b) == 7, "a pane follows the one under it");
	glass_pane_place(r, &(struct wlr_box){ -PW - 100, 0, PW, PH }, 0, 0);
	glass_pane_place(q, &(struct wlr_box){ -100, H - 50, PW, PH }, 14, 14);
	for (int i = 0; i < 3; i++) FRAME();
	check(q && r, "off the screen, in part or whole, is no trouble");

	unsigned drawn;
	/* what was blurred before, over a larger area, leaves nothing at the screens' far corner */
	glass_pane_hide(q);
	glass_pane_hide(r);
	wlr_scene_node_set_position(&light->node, 0, 0);
	glass_pane_place(p, &(struct wlr_box){ W, 0, W, H }, 0, 0);
	FRAME();
	wlr_scene_node_set_enabled(&light->node, false);
	glass_pane_place(p, &(struct wlr_box){ 2 * W - PW, H - PH, PW, PH }, 0, 0);
	FRAME();
	double edge = 0, inside = 0;
	bool got = read_pane(renderer, p);
	for (int x = PW - 4; x < PW; x++) { edge += column(x) / 4; inside += column(x - 60) / 4; }
	double foot = 0;
	for (int x = 20; x < PW - 20; x++) foot += px[((PH - 1) * PW + x) * 4 + 1] / (double)(PW - 40);
	check(got && edge < inside + 3 && foot < inside + 3, "nothing blurred earlier shows at a screen's edge");
	wlr_scene_node_set_enabled(&light->node, true);

	/* the strength: none, then softer and softer without a jump the wrong way */
	drawn = glass_blur_draws(b);
	wlr_scene_node_set_position(&light->node, PX + PW / 2, 0);
	glass_pane_place(p, &(struct wlr_box){ PX, PY, PW, PH }, 0, 0);
	glass_blur_set_strength(b, 0);
	FRAME();
	check(glass_blur_draws(b) == drawn && !glass_pane_node(p)->enabled, "at 0 the glass is clear and nothing is drawn");
	double last = 0;
	bool softer = true, even = true;
	for (int strength = 5; strength <= 100; strength += 5) {
		glass_blur_set_strength(b, strength);
		FRAME();
		if (!read_pane(renderer, p)) { softer = false; break; }
		/* the light that reaches into the dark half */
		double spill = 0;
		for (int x = 0; x < PW / 2; x++) spill += column(x) / 255;
		if (spill < last) softer = false;
		last = spill;
		for (int x = 0; x < PW - 4; x += 4) if (column(x + 4) < column(x) - 2) even = false;
	}
	check(softer && last > 8, "each step up is softer than the one before");
	check(even, "and stays even");
	check(glass_blur_draws(b) == drawn + 20, "each is drawn once");
	glass_blur_set_strength(b, GLASS_BLUR_DEFAULT);

	/* what a full-screen pane costs */
	struct timespec t0, t1;
	drawn = glass_blur_draws(b);
	glass_pane_place(p, &(struct wlr_box){ 0, 0, W, H }, 0, 0);
	glass_blur_update(b);
	clock_gettime(CLOCK_MONOTONIC, &t0);
	for (int i = 0; i < 20; i++) { wlr_scene_node_set_position(&light->node, i * 10, 0); FRAME(); }
	clock_gettime(CLOCK_MONOTONIC, &t1);
	printf("     %u full-screen panes, frames included: %.1f ms each\n", glass_blur_draws(b) - drawn - 1,
		((t1.tv_sec - t0.tv_sec) * 1e3 + (t1.tv_nsec - t0.tv_nsec) / 1e6) / 20);

	wlr_scene_node_destroy(&window->node);
	check(p == NULL, "a pane goes with its window");
	glass_blur_destroy(b);
	check(q == NULL && r == NULL, "and with the rest");
	wlr_scene_node_destroy(&scene->tree.node);
	wlr_allocator_destroy(allocator);
	wlr_renderer_destroy(renderer);
	wlr_backend_destroy(backend);
	wl_display_destroy(display);
	return failed;
}
