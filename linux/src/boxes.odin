package main

import "core:c"

import mdcore "../../markdown-core/src"
import "gtk:graphene"
import "gtk:gtk"

Boxes :: [2]^gtk.Widget

boxes_init :: proc(page: ^Page) {
	for &box, i in page.boxes {
		box = gtk.check_button_new()
		gtk.check_button_set_active(cast(^gtk.CheckButton)box, i == 1)
		gtk.widget_set_can_target(box, false)
		gtk.widget_set_can_focus(box, false)
		gtk.widget_set_parent(box, page)
	}
}

boxes_end :: proc(page: ^Page) {
	for &box in page.boxes {
		gtk.widget_unparent(box)
		box = nil
	}
}

boxes_place :: proc(page: ^Page) {
	for box in page.boxes {
		width, height: i32
		gtk.widget_measure(box, .HORIZONTAL, -1, nil, &width, nil, nil)
		gtk.widget_measure(box, .VERTICAL, -1, nil, &height, nil, nil)
		gtk.widget_allocate(box, width, height, -1, nil)
	}
}

boxes_snapshot :: proc(page: ^Page, target: ^gtk.Snapshot, place: Place, tasks: []mdcore.Host_Task, top: f64) {
	if len(tasks) == 0 {
		return
	}
	marks: [2]graphene.rect_t
	for box, i in page.boxes {
		if !gtk.widget_compute_bounds(gtk.widget_get_first_child(box), page, &marks[i]) || marks[i].size.width <= 0 {
			return
		}
	}
	for task in tasks {
		mark := marks[int(task.checked)]
		scale := f32(task.size) / mark.size.width
		gtk.snapshot_save(target)
		gtk.snapshot_translate(target, &graphene.point_t{f32(task.x + place.left), f32(task.y - top + place.top)})
		gtk.snapshot_scale(target, scale, scale)
		gtk.snapshot_translate(target, &graphene.point_t{-mark.origin.x, -mark.origin.y})
		gtk.widget_snapshot_child(page, page.boxes[int(task.checked)], target)
		gtk.snapshot_restore(target)
	}
}

tasks_read :: proc(core: rawptr, top, bottom: f64, tasks: ^[dynamic]mdcore.Host_Task) {
	resize(tasks, max(cap(tasks), 32))
	count := int(mdcore.mdcore_tasks(core, top, bottom, raw_data(tasks^), c.long(len(tasks))))
	if count > len(tasks) {
		resize(tasks, count)
		count = min(count, int(mdcore.mdcore_tasks(core, top, bottom, raw_data(tasks^), c.long(count))))
	}
	resize(tasks, count)
}
