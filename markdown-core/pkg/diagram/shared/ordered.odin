// A JavaScript `Map` (or an object used as one). No upstream file.
package diagram_shared

// A `Map`: its values by key, and its keys in the order they were added. Setting a key that is
// there keeps its place; deleting one takes it out of the order. The zero value is an empty map.
Ordered :: struct($K, $V: typeid) {
	keys:   [dynamic]K,
	values: map[K]V,
}

ordered_make :: proc($K, $V: typeid) -> ^Ordered(K, V) {
	return new(Ordered(K, V))
}

ordered_get :: proc(m: ^Ordered($K, $V), key: K) -> (V, bool) {
	v, ok := m.values[key]
	return v, ok
}

ordered_has :: proc(m: ^Ordered($K, $V), key: K) -> bool {
	return key in m.values
}

ordered_set :: proc(m: ^Ordered($K, $V), key: K, value: V) {
	if key not_in m.values {
		append(&m.keys, key)
	}
	m.values[key] = value
}

ordered_delete :: proc(m: ^Ordered($K, $V), key: K) {
	if key not_in m.values {
		return
	}
	delete_key(&m.values, key)
	for k, i in m.keys {
		if k == key {
			ordered_remove(&m.keys, i)
			break
		}
	}
}

ordered_clear :: proc(m: ^Ordered($K, $V)) {
	clear(&m.keys)
	clear(&m.values)
}

ordered_len :: proc(m: ^Ordered($K, $V)) -> int {
	return len(m.keys)
}
