/*
 * glassblur — what shows through a pane of glass, softened (DESIGN.md, "Glass").
 *
 * A pane is a picture under a see-through surface: the part of the screen behind it, out of focus. The
 * surface's own tint goes over it, so a more solid pane shows less of it.
 */
#ifndef GLASSBLUR_H
#define GLASSBLUR_H

#include <stdbool.h>
#include <wlr/types/wlr_output_layout.h>
#include <wlr/types/wlr_scene.h>

struct glass_blur;
struct glass_pane;

/* All the panes of one scene. NULL when there's no memory for it; every call below takes NULL and does nothing. */
struct glass_blur *glass_blur_create(struct wlr_scene *scene, struct wlr_output_layout *layout,
	struct wlr_renderer *renderer, struct wlr_allocator *allocator);
/* Before the renderer and allocator go. Panes still in the scene are taken out of it. */
void glass_blur_destroy(struct glass_blur *b);

/* A pane at the bottom of `parent`, hidden until it's placed. It goes when its node does (with its parent);
 * *slot, where the caller keeps it, is then set to NULL. */
void glass_pane_create(struct glass_blur *b, struct wlr_scene_tree *parent, struct glass_pane **slot);
/* Shows it at `box` (in its parent), its top and foot corners rounded this much. */
void glass_pane_place(struct glass_pane *p, const struct wlr_box *box, int top_radius, int foot_radius);
void glass_pane_hide(struct glass_pane *p);
struct wlr_scene_node *glass_pane_node(struct glass_pane *p);

/* How soft it is, 0 (clear glass: no panes are drawn) to 100. */
#define GLASS_BLUR_DEFAULT 50
void glass_blur_set_strength(struct glass_blur *b, int percent);

/* Draws the panes again whose background changed. Called before a screen is drawn; costs next to nothing when
 * nothing behind a pane has changed. */
void glass_blur_update(struct glass_blur *b);
/* How many times a pane has been drawn (for the tests). */
unsigned glass_blur_draws(struct glass_blur *b);

#endif
