// The model of each input of diagrams/radar/testdata/model.json, compared with the one the
// upstream parses, or the error: the title, the accessibility values, the axes, the curves and
// the options. diagrams/radar/testdata/make_model.mjs writes the file, and says how to run it.
// No upstream file.
package diagram

import "core:mem/virtual"
import "core:strings"
import "core:testing"
import radar "diagrams/radar"
import shared "shared"

@(private = "file")
RADAR_MODEL_JSON :: #load("diagrams/radar/testdata/model.json", string)

// The `dumpModel` of the generator.
@(private = "file")
dump_model :: proc(model: ^radar.Radar_Model) -> string {
	b := strings.builder_make()
	strings.write_byte(&b, '{')
	maybe_string(&b, "title", model.title, true)
	maybe_string(&b, "accTitle", model.acc_title)
	maybe_string(&b, "accDescr", model.acc_descr)
	key(&b, "axes")
	strings.write_byte(&b, '[')
	for a, i in model.axes {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "name", a.name, true)
		maybe_string(&b, "label", a.label)
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "curves")
	strings.write_byte(&b, '[')
	for c, i in model.curves {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '{')
		maybe_string(&b, "name", c.name, true)
		maybe_string(&b, "label", c.label)
		key(&b, "entries")
		strings.write_byte(&b, '[')
		for v, k in c.entries {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_string(&b, shared.dump_value(v))
		}
		strings.write_byte(&b, ']')
		strings.write_byte(&b, '}')
	}
	strings.write_byte(&b, ']')
	key(&b, "options")
	o := model.options
	strings.write_byte(&b, '{')
	value(&b, "showLegend", o.show_legend, true)
	value(&b, "ticks", o.ticks)
	if m, ok := o.max.?; ok {
		value(&b, "max", m)
	} else {
		value(&b, "max", shared.Yaml_Null{})
	}
	value(&b, "min", o.min)
	maybe_string(&b, "graticule", o.graticule)
	strings.write_byte(&b, '}')
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

// The model of a radar chart, or the error, as the generator's `dump` writes it.
@(private = "file")
dump :: proc(source: string, _: shared.Config) -> string {
	parsed, err := parse_source(source)
	if err != nil {
		return dump_error(err)
	}
	return dump_model((^radar.Radar_Model)(parsed.model))
}

@(test)
radar_model_matches_upstream :: proc(t: ^testing.T) {
	models_match(t, RADAR_MODEL_JSON, dump)
}

// Many axes and many curves with names: the points have a limit, so a short text cannot fill
// the memory.
@(test)
radar_points_are_bounded :: proc(t: ^testing.T) {
	arena: virtual.Arena
	_ = virtual.arena_init_growing(&arena)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	register_all()
	source := strings.concatenate({"radar-beta\naxis ", strings.repeat("A,", 7999), "A\n", strings.repeat("curve c{A:1}\n", 2000)})
	_, err := render_into(source, {}, context.allocator)
	testing.expect(t, err != nil && err.code == .Limit)
	testing.expect(t, arena.total_used < 128 * 1024 * 1024)
	_, fine := render_into("radar-beta\naxis A,B,C\ncurve c{A:1,B:2,C:3}\n", {}, context.allocator)
	testing.expect(t, fine == nil)
}
