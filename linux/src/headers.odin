package main

import "core:encoding/endian"
import "core:strconv"
import "core:strings"

LARGEST_DECODE :: 64 << 20

picture_area :: proc(bytes: []u8) -> (area: f64, known: bool) {
	text := string(bytes)
	at :: proc(bytes: []u8, start, count: int, order: endian.Byte_Order) -> f64 {
		if start < 0 || start + count > len(bytes) {
			return max(f64)
		}
		switch count {
		case 2:
			value, _ := endian.get_u16(bytes[start:], order)
			return f64(value)
		case 3:
			return f64(int(bytes[start]) | int(bytes[start + 1]) << 8 | int(bytes[start + 2]) << 16)
		}
		value, _ := endian.get_u32(bytes[start:], order)
		return f64(value)
	}
	switch {
	case strings.has_prefix(text, "\x89PNG\r\n\x1a\n"):
		return at(bytes, 16, 4, .Big) * at(bytes, 20, 4, .Big), true
	case strings.has_prefix(text, "GIF8"):
		return at(bytes, 6, 2, .Little) * at(bytes, 8, 2, .Little), true
	case strings.has_prefix(text, "\xff\xd8"):
		return jpeg_area(bytes)
	case len(bytes) >= 30 && text[:4] == "RIFF" && text[8:12] == "WEBP":
		switch text[12:16] {
		case "VP8X":
			return (at(bytes, 24, 3, .Little) + 1) * (at(bytes, 27, 3, .Little) + 1), true
		case "VP8L":
			packed, _ := endian.get_u32(bytes[21:], .Little)
			return f64(packed & 0x3fff + 1) * f64(packed >> 14 & 0x3fff + 1), true
		case "VP8 ":
			width, _ := endian.get_u16(bytes[26:], .Little)
			height, _ := endian.get_u16(bytes[28:], .Little)
			return f64(width & 0x3fff) * f64(height & 0x3fff), true
		}
	case len(bytes) >= 12 && text[4:8] == "ftyp":
		for start := 0; start < len(text); {
			found := strings.index(text[start:], "ispe")
			if found < 0 {
				break
			}
			start += found + 4
			area = max(area, at(bytes, start + 4, 4, .Big) * at(bytes, start + 8, 4, .Big))
			known = true
		}
		return
	}
	return
}

svg_text :: proc(text: string) -> string {
	start := strings.trim_left_space(strings.trim_prefix(text, "\uFEFF"))
	return strings.has_prefix(start, "<") ? start : ""
}

@(private = "file")
jpeg_area :: proc(bytes: []u8) -> (area: f64, known: bool) {
	for i := 2; i + 9 < len(bytes); {
		if bytes[i] != 0xff {
			return
		}
		mark := bytes[i + 1]
		if mark == 0xff {
			i += 1
			continue
		}
		if mark >= 0xc0 && mark <= 0xcf && mark != 0xc4 && mark != 0xc8 && mark != 0xcc {
			height, _ := endian.get_u16(bytes[i + 5:], .Big)
			width, _ := endian.get_u16(bytes[i + 7:], .Big)
			return f64(width) * f64(height), true
		}
		length, _ := endian.get_u16(bytes[i + 2:], .Big)
		i += 2 + int(length)
	}
	return
}

svg_size :: proc(text: string) -> (size: [2]f64, ok: bool) {
	rest := text
	for !strings.has_prefix(rest, "<svg") {
		end := strings.has_prefix(rest, "<!--") ? "-->" : ">"
		found := strings.index(rest, end)
		if found < 0 {
			return
		}
		rest = strings.trim_left_space(rest[found + len(end):])
	}
	width, height: f64
	has_width, has_height: bool
	box, style: string
	tag := rest[len("<svg"):]
	for name, value in svg_attribute(&tag) {
		switch name {
		case "width":
			width, has_width = svg_length(value)
		case "height":
			height, has_height = svg_length(value)
		case "viewBox":
			box = value
		case "style":
			style = value
		}
	}
	for part in strings.split_iterator(&style, ";") {
		colon := strings.index_byte(part, ':')
		if colon < 0 {
			continue
		}
		value, ok := svg_length(strings.trim_space(part[colon + 1:]))
		switch strings.trim_space(part[:colon]) {
		case "width":
			width, has_width = value, ok
		case "height":
			height, has_height = value, ok
		}
	}
	if !has_width || !has_height {
		numbers: [4]f64
		for &number in numbers {
			box = strings.trim_left(box, " \t\r\n,")
			length: int
			number, length, _ = strconv.parse_f64_prefix(box)
			if length == 0 {
				return
			}
			box = box[length:]
		}
		if !(numbers[2] > 0) || !(numbers[3] > 0) {
			return
		}
		switch {
		case has_width:
			height = width * numbers[3] / numbers[2]
		case has_height:
			width = height * numbers[2] / numbers[3]
		case:
			width, height = numbers[2], numbers[3]
		}
	}
	return {width, height}, width >= 1 && height >= 1 && width <= 1e6 && height <= 1e6
}

@(private = "file")
svg_attribute :: proc(tag: ^string) -> (name, value: string, ok: bool) {
	rest := strings.trim_left_space(tag^)
	equals := strings.index_byte(rest, '=')
	if equals < 0 || strings.index_any(rest[:equals], "<>/") >= 0 {
		return
	}
	name = strings.trim_space(rest[:equals])
	rest = strings.trim_left_space(rest[equals + 1:])
	if rest == "" || (rest[0] != '"' && rest[0] != '\'') {
		return
	}
	end := strings.index_byte(rest[1:], rest[0])
	if end < 0 {
		return
	}
	value = strings.trim_space(rest[1:][:end])
	tag^ = rest[end + 2:]
	return name, value, true
}

@(private = "file")
svg_length :: proc(text: string) -> (points: f64, ok: bool) {
	Unit :: struct {
		name:   string,
		points: f64,
	}
	number, scale := text, 1.0
	for unit in ([]Unit{{"px", 1}, {"pt", 96.0 / 72}, {"mm", 96 / 25.4}, {"cm", 96 / 2.54}, {"in", 96}, {"em", 16}}) {
		if strings.has_suffix(text, unit.name) {
			number, scale = strings.trim_space(text[:len(text) - len(unit.name)]), unit.points
			break
		}
	}
	points = strconv.parse_f64(number) or_return
	return points * scale, true
}
