# What the learning suite's apps share

Sources compiled into more than one of them, as `apps/exchange` is into the planning apps. Each app's `meson.build`
copies what it needs into its own build, and its `PKGBUILD` takes this folder along.

- `pages.vala`: words laid out on pages of any size, for the printer or a PDF. [Quizzes](../quizzes/README.md) prints its
  sheets with it and [Lessons](../lessons/README.md) its handouts. Their unit tests cover it.
