// Port of src/diagrams/agentflow/colorSlots.ts.
package diagram_agentflow

import shared "../../shared"

// Two rules, as in Mermaid: a node takes the color of its kind, from a fixed slot, so editing the
// diagram around it never recolors it; containers count through the slots above the kinds, in the
// order they were declared, so a frame does not take the color of a node inside it.

KIND_SLOT := [?]struct {
	kind: string,
	slot: int,
}{{"tool", 0}, {"task", 1}, {"decision", 2}, {"input", 3}, {"refdoc", 4}, {"connector", 5}, {"action", 6}}

KIND_COUNT :: len(KIND_SLOT)

// The slot of a kind, or false for none.
kind_slot :: proc(kind: string) -> (int, bool) {
	for k in KIND_SLOT {
		if k.kind == kind {
			return k.slot, true
		}
	}
	return 0, false
}

// At least one, so that a palette shorter than the kinds still gives containers a slot.
container_slot_count :: proc(palette_length: int) -> int {
	return max(1, palette_length - KIND_COUNT)
}

container_slot :: proc(n: int, palette_length: int) -> int {
	slot := KIND_COUNT + (n % container_slot_count(palette_length))
	return palette_length > 0 ? slot % palette_length : slot
}

// The upstream's `kindOf` callback is `vertex_kind_of`, of the model.
assign_color_slots :: proc(nodes: []Graph_Node, db: ^Agentflow_Db, container_order: ^Container_Order, palette_length: int) {
	fallback := shared.ordered_len(container_order)
	for &node in nodes {
		// A collapsed container is drawn as a node but keeps its slot, so collapsing one does not
		// recolor the containers after it.
		if node.is_group || node.shape == "collapsedGroup" {
			n, ok := shared.ordered_get(container_order, node.id)
			if !ok {
				n = fallback
				fallback += 1
			}
			node.color_index = container_slot(n, palette_length)
			continue
		}
		if kind, ok := vertex_kind_of(db, node.id).?; ok {
			if _, has := kind_slot(kind); has {
				node.kind = kind
			}
		}
	}
}
