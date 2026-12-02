// Port of src/diagrams/treeview/icons.ts.
package diagram_treeview

import "core:strings"
import shared "../../shared"

// Mermaid's name for its built-in pack. Only `file` and `folder` are built in; every other icon
// name is offered to the host's icon resolver.
BUILTIN_PACK :: "mermaid-treeview"

// Outlines on a 24 by 24 grid.
GLYPH_FOLDER :: "M3 6.5A1.5 1.5 0 0 1 4.5 5h4.6l2.4 2.5h8A1.5 1.5 0 0 1 21 9v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 18z"
GLYPH_FILE :: "M6.5 3h7L19 8.5v11a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 5 19.5v-15A1.5 1.5 0 0 1 6.5 3zM13.5 3v5.5H19"

// `GLYPHS.get(name)`.
glyph :: proc(name: string) -> (string, bool) {
	switch name {
	case "folder":
		return GLYPH_FOLDER, true
	case "file":
		return GLYPH_FILE, true
	}
	return "", false
}

// The upstream's `IconMap` is a configuration object.

Icon_Config :: struct {
	show_icons:        bool,
	default_icon_pack: string,
	filename_icons:    ^shared.Yaml_Object,
	extension_icons:   ^shared.Yaml_Object,
}

@(private = "file")
own :: proc(m: ^shared.Yaml_Object, key: string) -> Maybe(string) {
	if m == nil {
		return nil
	}
	value, ok := shared.yaml_get(m, key)
	if !ok {
		return nil
	}
	if s, is_string := value.(string); is_string {
		return s
	}
	return nil
}

// A file's icon from the configured maps. A file name wins over an extension, and extensions
// match in lower case with or without the leading dot.
detect_icon :: proc(name: string, config: Icon_Config) -> Maybe(string) {
	if by_name, ok := own(config.filename_icons, name).?; ok && by_name != "" {
		return by_name
	}
	dot := strings.last_index_byte(name, '.')
	if dot > 0 {
		ext := shared.js_lower(name[dot:])
		if found, ok := own(config.extension_icons, ext).?; ok {
			return found
		}
		return own(config.extension_icons, ext[1:])
	}
	return nil
}

@(private = "file")
qualify_icon :: proc(icon: string, default_icon_pack: string) -> string {
	if strings.index_byte(icon, ':') >= 0 {
		return icon
	}
	if _, ok := glyph(icon); ok || default_icon_pack == "" {
		return strings.concatenate({BUILTIN_PACK, ":", icon})
	}
	return strings.concatenate({default_icon_pack, ":", icon})
}

// The qualified icon name for a node, or nil when it shows none. An `icon()` annotation
// always wins; otherwise icons appear only with `showIcons`.
get_node_icon :: proc(node: ^Tree_Node, config: Icon_Config) -> Maybe(string) {
	icon, has_icon := node.icon.?
	if has_icon && icon == "none" {
		return nil
	}
	if has_icon && icon != "" {
		return qualify_icon(icon, config.default_icon_pack)
	}
	if !config.show_icons {
		return nil
	}
	if node.node_type == .File {
		detected, found := detect_icon(node.name, config).?
		if found && detected == "none" {
			return nil
		}
		if found && detected != "" {
			return qualify_icon(detected, config.default_icon_pack)
		}
	}
	return strings.concatenate({BUILTIN_PACK, ":", node.node_type == .Directory ? "folder" : "file"})
}

icon_config :: proc(config: shared.Config) -> Icon_Config {
	section, _ := shared.yaml_get(config, "treeView")
	c, _ := shared.yaml_record(section)
	show, _ := shared.yaml_get(c, "showIcons")
	pack, _ := shared.yaml_get(c, "defaultIconPack")
	pack_name, _ := pack.(string)
	filename, _ := shared.yaml_get(c, "filenameIcons")
	extension, _ := shared.yaml_get(c, "extensionIcons")
	filename_icons, _ := shared.yaml_record(filename)
	extension_icons, _ := shared.yaml_record(extension)
	return {show_icons = shared.yaml_truthy(show), default_icon_pack = pack_name, filename_icons = filename_icons, extension_icons = extension_icons}
}
