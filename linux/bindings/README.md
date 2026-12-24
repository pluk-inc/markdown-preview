# GTK bindings

The C API of GTK, libadwaita, and the libraries below them, for Odin. A
fixed copy of [odin-gtk](https://github.com/PucklaJ/odin-gtk) at commit
`f884066` (MIT, `LICENSE.md`), made there with a generator from the headers
of the commits that its submodules name.

Do not generate the files in a build: the generator
reports success when a header is missing, and writes wrong bindings. For a
new version, generate them in a copy of that repository, search the output
for `is unknown` (a good run has none), copy the files again, and make the
changes below again.

Changed here, because the copy was wrong: two leaks in
`glib/gio/wrapper.odin`, `SOURCE_REMOVE` and `SOURCE_CONTINUE`, the alignment
of `simd4f_t` in `graphene` (a call that passes a `simd4f_t` by value still
does not have the C calling convention), `ERROR` and `hb_feature_t` in
`pango`, and `SocketFamily.IPV6`, which had the value of Windows.

Left out: `glib/gmodule`, `glib/girepository`, `gtk/layer-shell`,
`pango/pangocairo`, `helper`, `glib/context.odin` and `graphene/inline.odin`
(nothing here uses them), the libraries for Windows, and the tests.

What the generator does not have: some functions with a variable number of
arguments, such as `g_object_set` (use `object_set_property`), and the value
of a macro that is an expression: it is a string with the C text
(`gtk.BUTTON_PRIMARY`), so write the value. The library
of GDK and GSK is in the package `gtk`, with the names `gdk_*` and `gsk_*`.
