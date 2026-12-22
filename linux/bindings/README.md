# GTK bindings

The C API of GTK, libadwaita, and the libraries below them, for Odin. A
fixed copy of [odin-gtk](https://github.com/PucklaJ/odin-gtk) at commit
`f884066` (MIT, `LICENSE.md`), made there with a generator from the headers
of the commits that its submodules name.

Do not edit the files, and do not generate them in a build: the generator
reports success when a header is missing, and writes wrong bindings. For a
new version, generate them in a copy of that repository, search the output
for `is unknown` (a good run has none), and copy the files again.

Left out: `glib/gmodule`, `glib/girepository`, `gtk/layer-shell`,
`pango/pangocairo`, `helper`, the libraries for Windows, and the tests.

What the generator does not have: functions with a variable number of
arguments, such as `g_object_set` (use `object_set_property`). The library
of GDK and GSK is in the package `gtk`, with the names `gdk_*` and `gsk_*`.
